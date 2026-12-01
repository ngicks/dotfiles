///|
/// Decode `%XX` escapes into bytes and interpret the result as UTF-8.
///
/// Characters outside escapes are taken as-is, so a raw non-ASCII password
/// still works.
fn percent_decode(s : StringView, field~ : String) -> String raise ParseError {
  let buf = @buffer.Buffer()
  for rest = s {
    match rest {
      [] => break
      ['%', hi, lo, .. tail] => {
        guard hex_value(hi) is Some(h) && hex_value(lo) is Some(l) else {
          raise InvalidPercentEncoding(field~)
        }
        buf.write_byte((h * 16 + l).to_byte())
        continue tail
      }
      ['%', ..] => raise InvalidPercentEncoding(field~)
      [c, .. tail] => {
        buf.write_char_utf8(c)
        continue tail
      }
    }
  }
  @utf8.decode(buf.to_bytes()) catch {
    _ => raise InvalidUtf8(field~)
  }
}

///|
fn hex_value(c : Char) -> Int32? {
  match c {
    '0'..<='9' => Some(c.to_int() - '0'.to_int())
    'a'..<='f' => Some(c.to_int() - 'a'.to_int() + 10)
    'A'..<='F' => Some(c.to_int() - 'A'.to_int() + 10)
    _ => None
  }
}
