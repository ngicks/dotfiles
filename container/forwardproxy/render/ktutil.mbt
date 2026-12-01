///|
/// ktutil command that adds `principal` from a password with salt and
/// enctypes fetched from the KDC. ktutil prompts for the password after it.
pub fn ktutil_addent(principal : String) -> String {
  "addent -password -p \{principal} -k 1 -f\n"
}

///|
/// ktutil commands that write the collected entries to `keytab` and exit.
pub fn ktutil_write(keytab : String) -> String {
  "wkt \{keytab}\nquit\n"
}
