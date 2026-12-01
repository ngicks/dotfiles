///|
/// Parent proxy endpoint and credentials decoded from the secret URL
/// `http://user:password@host:port`.
///
/// No `Show` or `Debug` is derived so that the password cannot leak into logs
/// by interpolation. Use `Parent::redacted` for diagnostics.
pub(all) struct Parent {
  user : String
  password : String
  host : String
  port : Int32
}

///|
/// Errors of `parse`. None of them carries the input, so printing one never
/// discloses the secret.
pub(all) suberror ParseError {
  UnsupportedScheme
  MissingCredentials
  MissingUser
  MissingPassword
  MissingHost
  InvalidHost
  MissingPort
  InvalidPort
  UnexpectedPath
  InvalidPercentEncoding(field~ : String)
  InvalidUtf8(field~ : String)
}

///|
pub impl Show for ParseError with fn output(self, logger) {
  let msg = match self {
    UnsupportedScheme => "parent URL must start with http://"
    MissingCredentials => "parent URL has no user:password@ part"
    MissingUser => "parent URL has an empty user"
    MissingPassword => "parent URL has no password"
    MissingHost => "parent URL has no host"
    InvalidHost =>
      "parent URL host must consist of letters, digits, '.' and '-'"
    MissingPort => "parent URL has no port"
    InvalidPort => "parent URL port must be a number in 1..65535"
    UnexpectedPath => "parent URL must not have a path, query or fragment"
    InvalidPercentEncoding(field~) =>
      "parent URL \{field} has a '%' not followed by two hex digits"
    InvalidUtf8(field~) => "parent URL \{field} does not decode to valid UTF-8"
  }
  logger.write_string(msg)
}

///|
/// Parse the parent proxy URL held in the podman secret.
///
/// Surrounding whitespace, a trailing newline and a single trailing `/` are
/// tolerated. The user and password are percent-decoded; `+` stays a literal
/// plus because userinfo is not form-encoded.
///
/// The userinfo ends at the last `@` and the user ends at the first `:`. A raw
/// `@`, `:`, `/`, `?` or `#` in the password therefore still parses. A raw `%`
/// does not, because it starts an escape.
pub fn parse(url : StringView) -> Parent raise ParseError {
  let url = url.trim()
  guard url.length() >= 7 &&
    url.clamped_view(end=7).equal_ignore_ascii_case("http://") else {
    raise UnsupportedScheme
  }
  let rest = url.clamped_view(start=7)
  guard rest.rev_split_once("@") is Some((userinfo, hostport)) else {
    raise MissingCredentials
  }
  let hostport = hostport.strip_suffix("/").unwrap_or(hostport)
  if hostport.contains_any(chars="/?#") {
    raise UnexpectedPath
  }
  guard userinfo.split_once(":") is Some((raw_user, raw_password)) else {
    raise MissingPassword
  }
  let user = percent_decode(raw_user, field="user")
  let password = percent_decode(raw_password, field="password")
  if user.is_empty() {
    raise MissingUser
  }
  if password.is_empty() {
    raise MissingPassword
  }
  let (host, port) = split_host_port(hostport)
  { user, password, host, port, }
}

///|
/// The URL with the password masked, for log lines.
pub fn Parent::redacted(self : Parent) -> String {
  "http://\{self.user}:***@\{self.host}:\{self.port}"
}

///|
fn split_host_port(hostport : StringView) -> (String, Int32) raise ParseError {
  guard hostport.rev_split_once(":") is Some((host, port)) else {
    if hostport.is_empty() {
      raise MissingHost
    }
    raise MissingPort
  }
  if host.is_empty() {
    raise MissingHost
  }
  if !is_hostname(host) {
    raise InvalidHost
  }
  if port.is_empty() {
    raise MissingPort
  }
  guard parse_port(port) is Some(port) else { raise InvalidPort }
  (host.to_owned(), port)
}

///|
/// Whether `s` is a DNS name or IPv4 literal: letters, digits, `.` and `-`.
pub fn is_hostname(s : StringView) -> Bool {
  !s.is_empty() &&
  s.length() <= 253 &&
  s.all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '.' | '-'))
}

///|
/// Parse a decimal TCP port in 1..65535. Signs, spaces and leading `+` are
/// rejected.
pub fn parse_port(s : StringView) -> Int32? {
  if s.is_empty() || s.length() > 5 {
    return None
  }
  let mut n = 0
  for c in s {
    guard c is ('0'..<='9') else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int())
  }
  if n >= 1 && n <= 65535 {
    Some(n)
  } else {
    None
  }
}
