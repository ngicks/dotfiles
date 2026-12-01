///|
fn describe(url : String) -> String {
  try @parent.parse(url) catch {
    err => "error: \{err}"
  } noraise {
    p => "user=\{p.user} password=\{p.password} host=\{p.host} port=\{p.port}"
  }
}

///|
test "percent-encoded password keeps @ : / %" {
  inspect(
    describe("http://alice:p%40ss%3Aw%2Frd%25x@proxy.corp.example:8080"),
    content="user=alice password=p@ss:w/rd%x host=proxy.corp.example port=8080",
  )
}

///|
test "user may carry the realm, encoded or raw" {
  inspect(
    describe("http://alice%40CORP.EXAMPLE:secret@proxy.corp.example:3128"),
    content="user=alice@CORP.EXAMPLE password=secret host=proxy.corp.example port=3128",
  )
  inspect(
    describe("http://alice@CORP.EXAMPLE:secret@proxy.corp.example:3128"),
    content="user=alice@CORP.EXAMPLE password=secret host=proxy.corp.example port=3128",
  )
}

///|
test "raw @ : / ? # in the password still parse" {
  inspect(
    describe("http://alice:a:b@c@10.0.0.1:8080"),
    content="user=alice password=a:b@c host=10.0.0.1 port=8080",
  )
  inspect(
    describe("http://alice:a/b?c#d@10.0.0.1:8080"),
    content="user=alice password=a/b?c#d host=10.0.0.1 port=8080",
  )
}

///|
test "tolerated surroundings" {
  inspect(
    describe("  HTTP://alice:pw@proxy:8080/\n"),
    content="user=alice password=pw host=proxy port=8080",
  )
  inspect(
    describe("http://alice:a+b%20c@proxy:8080"),
    content="user=alice password=a+b c host=proxy port=8080",
  )
  inspect(
    describe("http://alice:%E3%81%82@proxy:8080"),
    content="user=alice password=あ host=proxy port=8080",
  )
}

///|
test "missing parts" {
  inspect(
    describe("http://alice:pw@proxy.corp.example"),
    content="error: parent URL has no port",
  )
  inspect(
    describe("http://alice:pw@proxy.corp.example:"),
    content="error: parent URL has no port",
  )
  inspect(
    describe("http://alice@proxy.corp.example:8080"),
    content="error: parent URL has no password",
  )
  inspect(
    describe("http://alice:@proxy.corp.example:8080"),
    content="error: parent URL has no password",
  )
  inspect(
    describe("http://:pw@proxy.corp.example:8080"),
    content="error: parent URL has an empty user",
  )
  inspect(
    describe("http://proxy.corp.example:8080"),
    content="error: parent URL has no user:password@ part",
  )
  inspect(describe("http://alice:pw@"), content="error: parent URL has no host")
  inspect(
    describe("http://alice:pw@:8080"),
    content="error: parent URL has no host",
  )
}

///|
test "garbage input" {
  inspect(describe(""), content="error: parent URL must start with http://")
  inspect(
    describe("not a url"),
    content="error: parent URL must start with http://",
  )
  inspect(
    describe("https://alice:pw@proxy:8080"),
    content="error: parent URL must start with http://",
  )
  inspect(
    describe("http://alice:pw@proxy:8080/path"),
    content="error: parent URL must not have a path, query or fragment",
  )
  inspect(
    describe("http://alice:pw@proxy:8080?x=1"),
    content="error: parent URL must not have a path, query or fragment",
  )
  inspect(
    describe("http://alice:pw@prox y:8080"),
    content="error: parent URL host must consist of letters, digits, '.' and '-'",
  )
  inspect(
    describe("http://alice:pw@proxy:80a"),
    content="error: parent URL port must be a number in 1..65535",
  )
  inspect(
    describe("http://alice:pw@proxy:65536"),
    content="error: parent URL port must be a number in 1..65535",
  )
  inspect(
    describe("http://alice:pw@proxy:0"),
    content="error: parent URL port must be a number in 1..65535",
  )
  inspect(
    describe("http://alice:p%4@proxy:8080"),
    content="error: parent URL password has a '%' not followed by two hex digits",
  )
  inspect(
    describe("http://al%zzice:pw@proxy:8080"),
    content="error: parent URL user has a '%' not followed by two hex digits",
  )
  inspect(
    describe("http://alice:%FF@proxy:8080"),
    content="error: parent URL password does not decode to valid UTF-8",
  )
}

///|
test "redacted hides the password" {
  let p = @parent.parse("http://alice:hunter2@proxy:8080")
  inspect(p.redacted(), content="http://alice:***@proxy:8080")
}

///|
test "parse_port and is_hostname" {
  debug_inspect(@parent.parse_port("88"), content="Some(88)")
  debug_inspect(@parent.parse_port("+88"), content="None")
  debug_inspect(@parent.parse_port("123456"), content="None")
  inspect(@parent.is_hostname("dc1.corp-example.com"), content="true")
  inspect(@parent.is_hostname("dc1_corp"), content="false")
}
