///|
fn describe(url : String, realm? : String, kdc? : String) -> String {
  try @settings.resolve(@parent.parse(url), realm?, kdc?) catch {
    err => "error: \{err}"
  } noraise {
    s =>
      "principal=\{s.principal} realm=\{s.realm} parent=\{s.parent_host}:\{s.parent_port} kdc=\{Repr(s.kdc)}"
  }
}

///|
test "realm from the environment" {
  inspect(
    describe("http://alice:pw@proxy.corp.example:8080", realm="corp.example"),
    content="principal=alice@CORP.EXAMPLE realm=CORP.EXAMPLE parent=proxy.corp.example:8080 kdc=None",
  )
}

///|
test "realm from the URL user" {
  inspect(
    describe("http://alice%40corp.example:pw@proxy.corp.example:8080"),
    content="principal=alice@CORP.EXAMPLE realm=CORP.EXAMPLE parent=proxy.corp.example:8080 kdc=None",
  )
  inspect(
    describe(
      "http://alice%40CORP.EXAMPLE:pw@proxy.corp.example:8080",
      realm="Corp.Example",
    ),
    content="principal=alice@CORP.EXAMPLE realm=CORP.EXAMPLE parent=proxy.corp.example:8080 kdc=None",
  )
  inspect(
    describe(
      "http://alice%40CORP.EXAMPLE:pw@proxy.corp.example:8080",
      realm="OTHER.EXAMPLE",
    ),
    content="error: realm CORP.EXAMPLE in the parent URL user differs from FORWARDPROXY_REALM=OTHER.EXAMPLE",
  )
}

///|
test "missing or invalid realm" {
  inspect(
    describe("http://alice:pw@proxy:8080"),
    content="error: no Kerberos realm: set FORWARDPROXY_REALM or use user%40REALM in the parent URL",
  )
  inspect(
    describe("http://alice%40:pw@proxy:8080"),
    content="error: realm must consist of letters, digits, '.' and '-'",
  )
  inspect(
    describe("http://alice:pw@proxy:8080", realm="CORP EXAMPLE"),
    content="error: realm must consist of letters, digits, '.' and '-'",
  )
  inspect(
    describe("http://alice:pw@proxy:8080", realm=".CORP"),
    content="error: realm must consist of letters, digits, '.' and '-'",
  )
}

///|
test "user characters that break squid.conf or ktutil are rejected" {
  let expected = "error: user must not be empty or contain whitespace, control characters, '\"', '\\', '#', '/' or '@'"
  inspect(
    describe("http://al%20ice:pw@proxy:8080", realm="CORP"),
    content=expected,
  )
  inspect(
    describe("http://al%22ice:pw@proxy:8080", realm="CORP"),
    content=expected,
  )
  inspect(describe("http://a%40b%40CORP:pw@proxy:8080"), content=expected)
  inspect(describe("http://%40CORP:pw@proxy:8080"), content=expected)
}

///|
test "passwords ktutil cannot read are rejected" {
  let expected = "error: password must not contain CR, LF or NUL because ktutil reads it as one line"
  inspect(
    describe("http://alice:pw%0Aaddent@proxy:8080", realm="CORP"),
    content=expected,
  )
  inspect(
    describe("http://alice:pw%0D@proxy:8080", realm="CORP"),
    content=expected,
  )
  inspect(
    describe("http://alice:pw%00@proxy:8080", realm="CORP"),
    content=expected,
  )
  inspect(
    describe("http://alice:%20pw%09x@proxy:8080", realm="CORP"),
    content="principal=alice@CORP realm=CORP parent=proxy:8080 kdc=None",
  )
}

///|
test "kdc" {
  inspect(
    describe("http://alice:pw@proxy:8080", realm="CORP", kdc="dc1.corp.example"),
    content=(
      #|principal=alice@CORP realm=CORP parent=proxy:8080 kdc=Some("dc1.corp.example")
    ),
  )
  inspect(
    describe("http://alice:pw@proxy:8080", realm="CORP", kdc="10.0.0.5:88"),
    content=(
      #|principal=alice@CORP realm=CORP parent=proxy:8080 kdc=Some("10.0.0.5:88")
    ),
  )
  inspect(
    describe("http://alice:pw@proxy:8080", realm="CORP", kdc="dc1 }"),
    content="error: FORWARDPROXY_KDC must be host or host:port",
  )
}
