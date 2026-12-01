///|
/// Parse a dotted-quad IPv4 address into its numeric value.
pub fn parse_ipv4(s : StringView) -> UInt32? {
  let parts = s.split(".").to_array()
  guard parts.length() == 4 else { return None }
  let mut addr = 0U
  for part in parts {
    guard part.length() is (1..<=3) && part.all(c => c is ('0'..<='9')) else {
      return None
    }
    let n = part.fold(init=0, (acc, c) => acc * 10 + (c.to_int() - '0'.to_int()))
    guard n <= 255 else { return None }
    addr = (addr << 8) | n.reinterpret_as_uint()
  }
  Some(addr)
}

///|
/// Name of the interface that carries the directly connected route for
/// `network`/`prefix` in the contents of `/proc/net/route`.
///
/// The image ships no iproute2, and this route exists exactly on the interface
/// that holds the container's address on that network.
pub fn route_iface(
  route_table : StringView,
  network~ : UInt32,
  prefix~ : Int32,
) -> String? {
  let mask = if prefix <= 0 { 0U } else { 0xFFFFFFFFU << (32 - prefix) }
  for line in route_table.split("\n") {
    let fields = line
      .split("\t")
      .map(f => f.trim())
      .filter(f => !f.is_empty())
      .to_array()
    guard fields is [iface, dest, gateway, _, _, _, _, route_mask, ..] else {
      continue
    }
    if proc_hex_ipv4(dest) == Some(network) &&
      proc_hex_ipv4(route_mask) == Some(mask) &&
      proc_hex_ipv4(gateway) == Some(0) {
      return Some(iface.to_owned())
    }
  }
  None
}

///|
/// `/proc/net/route` prints each address as the hex of its in-memory 32-bit
/// value. Network byte order read as a little-endian integer puts the first
/// octet in the lowest byte, so the bytes are reversed here. amd64 and arm64
/// are both little-endian.
fn proc_hex_ipv4(s : StringView) -> UInt32? {
  guard s.length() == 8 else { return None }
  let mut value = 0U
  for c in s {
    let digit = match c {
      '0'..<='9' => c.to_int() - '0'.to_int()
      'a'..<='f' => c.to_int() - 'a'.to_int() + 10
      'A'..<='F' => c.to_int() - 'A'.to_int() + 10
      _ => return None
    }
    value = (value << 4) | digit.reinterpret_as_uint()
  }
  Some(
    ((value & 0xFFU) << 24) |
    ((value & 0xFF00U) << 8) |
    ((value >> 8) & 0xFF00U) |
    (value >> 24),
  )
}
