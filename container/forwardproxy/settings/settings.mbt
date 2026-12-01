///|
/// Everything `forwardproxy run` needs, resolved from the parent URL and the
/// environment.
///
/// No `Show` or `Debug` is derived because `password` is a secret.
pub(all) struct Settings {
  /// `user@REALM`, used for the keytab and for squid's `login=NEGOTIATE:`.
  principal : String
  /// Upper-case Kerberos realm, which is the upper-cased AD domain.
  realm : String
  password : String
  parent_host : String
  parent_port : Int32
  /// `host[:port]` of a KDC, or `None` to discover KDCs through DNS SRV.
  kdc : String?
}

///|
/// Errors of `resolve`. None of them carries the password.
pub(all) suberror SettingsError {
  MissingRealm
  RealmMismatch(from_user~ : String, from_env~ : String)
  InvalidRealm
  InvalidUser
  InvalidPassword
  InvalidKdc
}

///|
pub impl Show for SettingsError with fn output(self, logger) {
  let msg = match self {
    MissingRealm =>
      "no Kerberos realm: set FORWARDPROXY_REALM or use user%40REALM in the parent URL"
    RealmMismatch(from_user~, from_env~) =>
      "realm \{from_user} in the parent URL user differs from FORWARDPROXY_REALM=\{from_env}"
    InvalidRealm => "realm must consist of letters, digits, '.' and '-'"
    InvalidUser =>
      "user must not be empty or contain whitespace, control characters, '\"', '\\', '#', '/' or '@'"
    InvalidPassword =>
      "password must not contain CR, LF or NUL because ktutil reads it as one line"
    InvalidKdc => "FORWARDPROXY_KDC must be host or host:port"
  }
  logger.write_string(msg)
}

///|
/// Combine the parent URL with `FORWARDPROXY_REALM` and `FORWARDPROXY_KDC`.
///
/// A realm suffix on the URL user (`user@REALM`) and `realm` may both be
/// given only when they agree. Realms are compared and stored upper-cased
/// because AD realms are the upper-cased domain and MIT Kerberos compares
/// realms case-sensitively.
pub fn resolve(
  parent : @parent.Parent,
  realm? : String,
  kdc? : String,
) -> Settings raise SettingsError {
  let (name, user_realm) = match parent.user.rev_split_once("@") {
    Some((name, r)) => (name.to_owned(), Some(normalize_realm(r)))
    None => (parent.user, None)
  }
  if !is_user_name(name) {
    raise InvalidUser
  }
  let env_realm = realm.map(r => normalize_realm(r))
  let realm = match (user_realm, env_realm) {
    (Some(u), Some(e)) if u != e => raise RealmMismatch(from_user=u, from_env=e)
    (Some(r), _) | (None, Some(r)) => r
    (None, None) => raise MissingRealm
  }
  if parent.password.contains_any(chars="\r\n\u{0}") {
    raise InvalidPassword
  }
  if kdc is Some(k) && !is_host_port(k) {
    raise InvalidKdc
  }
  {
    principal: "\{name}@\{realm}",
    realm,
    password: parent.password,
    parent_host: parent.host,
    parent_port: parent.port,
    kdc,
  }
}

///|
fn normalize_realm(realm : StringView) -> String raise SettingsError {
  let realm = realm.to_upper()
  if !@parent.is_hostname(realm) ||
    realm.has_prefix(".") ||
    realm.has_suffix(".") {
    raise InvalidRealm
  }
  realm.to_owned()
}

///|
/// The user ends up in squid.conf, krb5 principal syntax and a ktutil command
/// line, so characters that are separators or escapes in any of them are
/// rejected.
fn is_user_name(name : StringView) -> Bool {
  !name.is_empty() &&
  name.all(c => {
    !(c.to_int() <= 0x20 ||
    c.to_int() == 0x7f ||
    c is ('"' | '\\' | '#' | '/' | '@'))
  })
}

///|
/// Whether `s` is `host` or `host:port`.
fn is_host_port(s : StringView) -> Bool {
  match s.rev_split_once(":") {
    Some((host, port)) =>
      @parent.is_hostname(host) && @parent.parse_port(port) is Some(_)
    None => @parent.is_hostname(s)
  }
}
