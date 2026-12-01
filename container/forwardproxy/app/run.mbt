///|
/// Prepare Kerberos, TLS and nftables state from the secret, then replace this
/// process with squid in the foreground.
///
/// Returns only by raising.
pub async fn run() -> Unit {
  // podman's Secret= copies the value under its graphroot, which is
  // persistent disk. The unit bind-mounts a tmpfs file instead, and this
  // check keeps a Secret= or a baked-in file from being used.
  ensure_memory_backed(
    secret_path, "refusing to read the parent URL from persistent storage (bind-mount it from a tmpfs such as $XDG_RUNTIME_DIR)",
  )
  let settings = load_settings()
  log(
    "parent \{settings.parent_host}:\{settings.parent_port} as \{settings.principal}",
  )
  ensure_memory_backed(
    state_dir,
    "refusing to write the keytab to a persistent layer (mount it with --tmpfs \{state_dir}:rw,mode=0700)",
  )
  // Children (ktutil, kinit, squid) inherit these.
  @env.set_env_var("KRB5_CONFIG", krb5_conf_path)
  @env.set_env_var("KRB5_KTNAME", "FILE:" + keytab_path)
  write_private(
    krb5_conf_path,
    @render.krb5_conf(realm=settings.realm, kdc?=settings.kdc),
  )
  create_keytab(settings)
  verify_keytab(settings.principal)
  create_dummy_cert()
  write_private(
    squid_conf_path,
    @render.squid_conf(
      parent_host=settings.parent_host,
      parent_port=settings.parent_port,
      principal=settings.principal,
      tls_cert=tls_cert_path,
      tls_key=tls_key_path,
      effective_user=squid_user,
    ),
  )
  load_nft_rules()
  hand_over_to_squid_user()
  run_quiet(squid_path, ["-k", "parse", "-f", squid_conf_path])
  log("starting squid")
  exec(squid_path, ["-N", "-f", squid_conf_path])
}

///|
async fn load_settings() -> @settings.Settings {
  let url = @fs.read_file(secret_path).text() catch {
    err =>
      raise RunError(
        "cannot read the parent URL secret at \{secret_path}: \{error_message(err)}",
      )
  }
  // Both error types describe the secret or the drop-in, never the network,
  // so a retry cannot succeed.
  let parent = @parent.parse(url) catch { err => raise InvalidConfig("\{err}") }
  @settings.resolve(
    parent,
    realm?=env_opt("FORWARDPROXY_REALM"),
    kdc?=env_opt("FORWARDPROXY_KDC"),
  ) catch {
    err => raise InvalidConfig("\{err}")
  }
}

///|
/// Fail with `consequence` unless `path` is itself a tmpfs or ramfs mount.
async fn ensure_memory_backed(path : String, consequence : String) -> Unit {
  let mountinfo = @fs.read_file("/proc/self/mountinfo").text()
  if !@procfs.is_memory_mount(mountinfo, path) {
    raise RunError("\{path} is not a tmpfs mount; \{consequence}")
  }
}

///|
async fn write_private(path : String, content : String) -> Unit {
  @fs.write_file(path, content, permission=0o600)
}

///|
/// Build the keytab with MIT ktutil, feeding the password on stdin.
///
/// ktutil reads commands through buffered stdio but the password through a
/// separate unbuffered descriptor. Writing everything at once lets the command
/// reader swallow the password line, so the password is written only after
/// ktutil has prompted for it.
async fn create_keytab(settings : @settings.Settings) -> Unit {
  if @fs.exists(keytab_path) {
    // wkt appends to an existing keytab.
    @fs.remove(keytab_path)
  }
  let (ktutil_stdin, to_ktutil) = @process.write_to_process()
  let (from_ktutil, ktutil_stdout) = @process.read_from_process()
  let exit_code = @async.with_timeout(30_000, () => {
    @async.with_task_group(group => {
      defer to_ktutil.close()
      defer from_ktutil.close()
      let ktutil = @process.spawn(
        group,
        "ktutil",
        [],
        stdin=ktutil_stdin,
        stdout=ktutil_stdout,
      )
      to_ktutil.write(@render.ktutil_addent(settings.principal))
      guard from_ktutil.read_until("Password for ") is Some(_) &&
        from_ktutil.read_until(": ") is Some(_) else {
        raise RunError("ktutil exited before prompting for the password")
      }
      to_ktutil.write(settings.password + "\n")
      to_ktutil.write(@render.ktutil_write(keytab_path))
      // Drain stdout so ktutil never blocks on a full pipe before it quits.
      ignore(from_ktutil.read_all())
      ktutil.wait()
    })
  }) catch {
    err =>
      raise RunError(
        "ktutil did not finish building the keytab: \{error_message(err)}",
      )
  }
  if exit_code != 0 {
    raise RunError("ktutil exited with code \{exit_code}")
  }
}

///|
/// Prove that the keytab yields a TGT before squid depends on it. The ticket
/// goes to a memory cache and is discarded with kinit.
async fn verify_keytab(principal : String) -> Unit {
  let (code, output) = @process.collect_output_merged(
    "kinit",
    ["-k", "-t", keytab_path, principal],
    extra_env={ "KRB5CCNAME": "MEMORY:verify" },
  )
  if code != 0 {
    let output = output.text().trim().to_owned()
    if kinit_rejected(output) {
      raise CredentialsRejected(
        "the KDC rejected the credentials of \{principal}; fix the secret before starting again: \{output}",
      )
    }
    raise RunError(
      "kinit with the new keytab failed (unreachable KDC or wrong realm?): \{output}",
    )
  }
}

///|
/// Whether kinit failed because the KDC refused the principal or its key, as
/// opposed to a network or configuration problem that a retry may fix.
///
/// kinit exits 1 for every failure, so the MIT error texts decide.
fn kinit_rejected(output : String) -> Bool {
  [
    "Preauthentication failed", "Decrypt integrity check failed", "not found in Kerberos database",
    "Password has expired", "credentials have been revoked",
  ]
  .iter()
  .any(marker => output.contains(marker))
}

///|
/// Self-signed certificate that only satisfies the https_port syntax. Squid
/// splices every intercepted TLS connection and never presents it.
async fn create_dummy_cert() -> Unit {
  run_quiet("openssl", [
    "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1",
    "-noenc", "-days", "3650", "-subj", "/CN=forwardproxy-intercept", "-keyout",
    tls_key_path, "-out", tls_cert_path,
  ])
}

///|
/// Redirect consumer tcp/80 and tcp/443 that arrive on the forwardproxy
/// network to squid. The rules live in this container's network namespace.
async fn load_nft_rules() -> Unit {
  let routes = @fs.read_file("/proc/net/route").text()
  let network = @procfs.parse_ipv4(forwardproxy_network).unwrap()
  guard @procfs.route_iface(routes, network~, prefix=forwardproxy_prefix)
    is Some(iface) else {
    raise RunError(
      "no interface on \{forwardproxy_network}/\{forwardproxy_prefix}; attach this container to the forwardproxy network",
    )
  }
  write_private(nft_path, @render.nft_ruleset(iface~))
  run_quiet("nft", ["-f", nft_path])
}

///|
/// Squid's worker runs as `squid_user` and must read the keytab, krb5.conf and
/// certificate, and reopen `/dev/stdout` and `/dev/stderr` for its logs.
///
/// Container stdio is a pipe owned by root with mode 0600, so it is handed
/// over too. That step is best effort because a terminal or `/dev/null` may
/// not be changeable.
async fn hand_over_to_squid_user() -> Unit {
  let owner = "\{squid_user}:\{squid_user}"
  run_quiet("chown", ["-R", owner, state_dir])
  // Inherited stdio, so /proc/self/fd/{1,2} of chown are this process's.
  let code = @process.run("chown", [
    "--dereference", owner, "/proc/self/fd/1", "/proc/self/fd/2",
  ])
  if code != 0 {
    log(
      "warning: cannot hand stdout/stderr to \{squid_user}; squid may fail to open its logs",
    )
  }
}

///|
/// Run a command and fail with its combined output when it exits non-zero.
async fn run_quiet(cmd : String, args : Array[String]) -> Unit {
  let (code, output) = @process.collect_output_merged(cmd, args)
  if code != 0 {
    raise RunError(
      "\{cmd} \{args.join(" ")} exited with code \{code}: \{output.text().trim()}",
    )
  }
}
