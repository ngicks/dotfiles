///|
/// Where squid sends requests.
#derive(Eq)
pub(all) enum Route {
  /// Through the parent proxy, authenticated with Kerberos.
  Upstream
  /// Straight to the origin servers.
  Direct
}

///|
pub impl Show for Route with fn output(self, logger) {
  logger.write_string(
    match self {
      Upstream => "upstream"
      Direct => "direct"
    },
  )
}

///|
/// State of the keytab that upstream mode needs.
#derive(Eq, Debug)
pub(all) enum Kerberos {
  /// No verified keytab yet; the next attempt is due at `retry_at`
  /// (milliseconds on the supervisor's clock).
  Missing(retry_at~ : Int64)
  /// The keytab yielded a ticket. It is kept for the rest of the run.
  Ready
}

///|
/// Debounced reachability of the parent proxy.
///
/// A probe result that disagrees with the current state counts toward a
/// streak. The state flips only after `threshold` disagreeing results in a
/// row, so a single lost connection attempt does not switch the route.
pub struct Reachability {
  priv mut up : Bool
  priv mut streak : Int32
  priv threshold : Int32
}

///|
/// Start from the result of the first probe, which needs no confirmation.
pub fn Reachability::new(up : Bool, threshold~ : Int32) -> Reachability {
  { up, streak: 0, threshold: if threshold < 1 { 1 } else { threshold }, }
}

///|
/// Whether the parent counts as reachable.
pub fn Reachability::up(self : Reachability) -> Bool {
  self.up
}

///|
/// Record one probe result. Returns `true` when the debounced state flipped.
pub fn Reachability::observe(self : Reachability, reachable : Bool) -> Bool {
  if reachable == self.up {
    self.streak = 0
    return false
  }
  self.streak += 1
  if self.streak < self.threshold {
    return false
  }
  self.up = reachable
  self.streak = 0
  true
}

///|
/// Upstream needs both a reachable parent and a verified keytab.
pub fn decide(parent_up : Bool, kerberos : Kerberos) -> Route {
  if parent_up && kerberos is Ready {
    Upstream
  } else {
    Direct
  }
}

///|
/// Whether to build and verify the keytab now: the parent is reachable, no
/// keytab is ready, and the last failed attempt is old enough.
pub fn kerberos_due(parent_up : Bool, kerberos : Kerberos, now : Int64) -> Bool {
  match kerberos {
    Ready => false
    Missing(retry_at~) => parent_up && now >= retry_at
  }
}
