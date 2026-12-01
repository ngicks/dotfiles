///|
let route_table : String =
  #|Iface	Destination	Gateway 	Flags	RefCnt	Use	Metric	Mask		MTU	Window	IRTT
  #|eth1	00000000	0159590A	0003	0	0	0	00000000	0	0	0
  #|eth0	001CD50A	00000000	0001	0	0	0	00FFFFFF	0	0	0
  #|eth1	0059590A	00000000	0001	0	0	0	00FFFFFF	0	0	0
  #|

///|
test "parse_ipv4" {
  debug_inspect(@procfs.parse_ipv4("10.213.28.0"), content="Some(181738496)")
  debug_inspect(@procfs.parse_ipv4("10.213.28"), content="None")
  debug_inspect(@procfs.parse_ipv4("10.213.28.256"), content="None")
  debug_inspect(@procfs.parse_ipv4("10.213.x.0"), content="None")
}

///|
test "route_iface finds the interface of a connected subnet" {
  let network = @procfs.parse_ipv4("10.213.28.0").unwrap()
  debug_inspect(
    @procfs.route_iface(route_table, network~, prefix=24),
    content=(
      #|Some("eth0")
    ),
  )
  debug_inspect(
    @procfs.route_iface(route_table, network~, prefix=16),
    content="None",
  )
  let other = @procfs.parse_ipv4("10.89.89.0").unwrap()
  debug_inspect(
    @procfs.route_iface(route_table, network=other, prefix=24),
    content=(
      #|Some("eth1")
    ),
  )
  debug_inspect(@procfs.route_iface("", network~, prefix=24), content="None")
}
