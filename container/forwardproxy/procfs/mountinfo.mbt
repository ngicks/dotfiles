///|
/// Whether the mount at `mount_point` in the contents of
/// `/proc/self/mountinfo` is memory-backed (tmpfs or ramfs).
///
/// The last entry for a mount point is the one on top, so it decides.
pub fn is_memory_mount(
  mountinfo : StringView,
  mount_point : StringView,
) -> Bool {
  let mut found = false
  for line in mountinfo.split("\n") {
    // Fields: id parent major:minor root mount-point options [optional...] - fstype source super-options
    guard line.split_once(" - ") is Some((left, right)) else { continue }
    let left_fields = left.split(" ").to_array()
    guard left_fields is [_, _, _, _, point, ..] else { continue }
    if unescape_octal(point) != mount_point.to_owned() {
      continue
    }
    let fstype = right.split(" ").next().unwrap_or("")
    found = fstype is ("tmpfs" | "ramfs")
  }
  found
}

///|
/// Undo the `\ooo` escaping mountinfo applies to space, tab, newline and `\`.
fn unescape_octal(s : StringView) -> String {
  let sb = StringBuilder()
  for rest = s {
    match rest {
      [] => break
      ['\\', '0'..<='3' as a, '0'..<='7' as b, '0'..<='7' as c, .. tail] => {
        let code = (a.to_int() - '0'.to_int()) * 64 +
          (b.to_int() - '0'.to_int()) * 8 +
          (c.to_int() - '0'.to_int())
        sb.write_char(code.unsafe_to_char())
        continue tail
      }
      [c, .. tail] => {
        sb.write_char(c)
        continue tail
      }
    }
  }
  sb.to_string()
}
