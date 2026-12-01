///|
/// Interval between two probes of the parent proxy.
///
/// Every probe opens and closes one TCP connection to the parent, which the
/// parent may log as a connection without a request.
const CHECK_INTERVAL_MS : Int32 = 10_000

///|
/// Timeout of one probe, including name resolution.
const PROBE_TIMEOUT_MS : Int32 = 3_000

///|
/// Probe results in a row that must disagree with the current reachability
/// before the route switches. With the interval above a switch takes 20 to
/// 30 seconds, and one lost connection attempt changes nothing.
const SWITCH_AFTER : Int32 = 2

///|
/// Delay before the next keytab attempt when the KDC could not be reached.
const KERBEROS_RETRY_MS : Int64 = 60_000

///|
/// The supervisor's view of the route and of the keytab.
priv struct Supervisor {
  settings : @settings.Settings
  peer : @render.Peer
  mut reach : @route.Reachability
  mut kerberos : @route.Kerberos
  mut route : @route.Route
  /// The KDC rejected the credentials while squid ran.
  mut rejected : Bool
}

///|
fn Supervisor::new(
  settings : @settings.Settings,
  peer : @render.Peer,
) -> Supervisor {
  {
    settings,
    peer,
    reach: @route.Reachability::new(false, threshold=SWITCH_AFTER),
    kerberos: Missing(retry_at=0),
    route: Direct,
    rejected: false,
  }
}

///|
/// Pick the route squid starts with. The first probe needs no confirmation,
/// so an office machine starts in upstream mode right away.
///
/// Raises `CredentialsRejected` before squid starts when the KDC refuses the
/// password, which ends the start with exit code 3.
async fn Supervisor::start(self : Supervisor) -> Unit {
  let up = reachable(
    self.peer.host,
    self.peer.port,
    timeout_ms=PROBE_TIMEOUT_MS,
  )
  self.reach = @route.Reachability::new(up, threshold=SWITCH_AFTER)
  self.update_kerberos()
  self.route = @route.decide(self.reach.up(), self.kerberos)
  log("route: \{self.route} (\{self.reason()})")
}

///|
/// Build and verify the keytab when the parent is reachable and no attempt is
/// pending. A KDC that cannot be reached only postpones the next attempt; no
/// logon reached the KDC, so retrying cannot lock the account.
async fn Supervisor::update_kerberos(self : Supervisor) -> Unit {
  let now = @env.now().reinterpret_as_int64()
  guard @route.kerberos_due(self.reach.up(), self.kerberos, now) else { return }
  self.kerberos = Missing(retry_at=now + KERBEROS_RETRY_MS)
  try {
    create_keytab(self.settings)
    verify_keytab(self.settings.principal)
    run_quiet("chown", ["\{squid_user}:\{squid_user}", keytab_path])
    self.kerberos = Ready
  } catch {
    CredentialsRejected(_) as err => raise err
    err =>
      log(
        "kerberos: \{error_message(err)}; staying direct, next attempt in \{KERBEROS_RETRY_MS / 1000} s",
      )
  }
}

///|
fn Supervisor::reason(self : Supervisor) -> String {
  let parent = "parent \{self.peer.host}:\{self.peer.port}"
  match (self.reach.up(), self.kerberos) {
    (false, _) => "\{parent} unreachable"
    (true, Ready) => "\{parent} reachable, keytab ready"
    (true, Missing(_)) => "\{parent} reachable, no keytab yet"
  }
}

///|
/// Start squid as a child, switch its route while it runs, and return its
/// exit status.
async fn Supervisor::supervise(self : Supervisor) -> Int32 {
  log("starting squid")
  let code = @async.with_task_group(group => {
    let squid = @process.spawn(group, squid_path, ["-N", "-f", squid_conf_path])
    set_child(squid.pid)
    group.spawn_bg(no_wait=true, () => self.watch(squid.pid))
    squid.wait()
  })
  set_child(0)
  if self.rejected {
    return CREDENTIALS_REJECTED_EXIT
  }
  if code < 0 {
    log("squid was killed by signal \{-code}")
    return 128 - code
  }
  log("squid exited with code \{code}")
  code
}

///|
/// Probe the parent every `CHECK_INTERVAL_MS` and reconfigure squid when the
/// route changes. Errors of one round are logged and the next round runs.
async fn Supervisor::watch(self : Supervisor, squid_pid : Int32) -> Unit {
  while true {
    @async.sleep(CHECK_INTERVAL_MS)
    self.check(squid_pid) catch {
      CredentialsRejected(_) as err => {
        log("error: \{err}")
        log("stopping squid; the unit will not retry this logon")
        self.rejected = true
        terminate(squid_pid)
        return
      }
      err => log("route check failed: \{error_message(err)}")
    }
  }
}

///|
async fn Supervisor::check(self : Supervisor, squid_pid : Int32) -> Unit {
  let up = reachable(
    self.peer.host,
    self.peer.port,
    timeout_ms=PROBE_TIMEOUT_MS,
  )
  if self.reach.observe(up) {
    log(
      "parent \{self.peer.host}:\{self.peer.port} is \{if up { "reachable" } else { "unreachable" }} again",
    )
  }
  self.update_kerberos()
  let next = @route.decide(self.reach.up(), self.kerberos)
  if next == self.route {
    return
  }
  write_private(squid_conf_path, render_squid_conf(next, self.peer))
  run_quiet("chown", ["\{squid_user}:\{squid_user}", squid_conf_path])
  reconfigure(squid_pid)
  log("route: \{self.route} -> \{next} (\{self.reason()})")
  self.route = next
}

///|
fn render_squid_conf(route : @route.Route, peer : @render.Peer) -> String {
  let parent = match route {
    Upstream => Some(peer)
    Direct => None
  }
  @render.squid_conf(
    parent?,
    tls_cert=tls_cert_path,
    tls_key=tls_key_path,
    effective_user=squid_user,
  )
}

///|
/// Whether a TCP connection to `host`:`port` succeeds within `timeout_ms`,
/// including name resolution. A name that does not resolve is unreachable.
async fn reachable(host : String, port : Int32, timeout_ms~ : Int32) -> Bool {
  let connected = @async.with_timeout_opt(timeout_ms, () => {
    let conn = @socket.Tcp::connect_to_host(host, port~)
    conn.close()
  }) catch {
    _ => None
  }
  connected is Some(_)
}

///|
/// Exit code of `run` when the KDC rejects the credentials. The unit lists it
/// in RestartPreventExitStatus= so that systemd does not retry the logon.
pub const CREDENTIALS_REJECTED_EXIT : Int32 = 3
