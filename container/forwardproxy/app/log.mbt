///|
/// Write one diagnostic line to stderr, which ends up in the container log.
///
/// The write is unbuffered, unlike `println`, whose buffer `exec` would drop.
pub async fn log(msg : String) -> Unit {
  @io.Writer::write(@stdio.stderr, "forwardproxy: \{msg}\n")
}

///|
/// Failure of a step of `run`. Its text is shown as-is.
pub(all) suberror RunError {
  RunError(String)
}

///|
pub impl Show for RunError with fn output(self, logger) {
  let RunError(msg) = self
  logger.write_string(msg)
}

///|
/// The KDC rejected the credentials from the secret. Retrying with the same
/// secret only adds failed logons, which can lock the domain account.
pub(all) suberror CredentialsRejected {
  CredentialsRejected(String)
}

///|
pub impl Show for CredentialsRejected with fn output(self, logger) {
  let CredentialsRejected(msg) = self
  logger.write_string(msg)
}

///|
/// The parent URL in the secret or the settings of the domain drop-in are
/// unusable. Retrying with the same configuration cannot succeed.
pub(all) suberror InvalidConfig {
  InvalidConfig(String)
}

///|
pub impl Show for InvalidConfig with fn output(self, logger) {
  let InvalidConfig(msg) = self
  logger.write_string(msg)
}

///|
/// Human-readable text of an error, without the `Failure(...)` wrapper.
pub fn error_message(err : Error) -> String {
  match err {
    Failure(msg) => msg
    _ => err.to_string()
  }
}

///|
/// Value of an environment variable, treating empty as unset.
fn env_opt(name : String) -> String? {
  match @env.get_env_var(name) {
    Some("") | None => None
    Some(v) => Some(v)
  }
}
