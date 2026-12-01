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

///|
let mountinfo : String =
  #|1000 900 0:52 / / rw,relatime - overlay overlay rw,lowerdir=/a,upperdir=/b
  #|1001 1000 0:55 / /run/forwardproxy rw,nosuid,nodev shared:5 master:1 - tmpfs tmpfs rw,mode=700
  #|1002 1000 0:56 /forwardproxy-parent /run/secrets/forwardproxy-parent ro - tmpfs shm ro
  #|1003 1000 8:1 /data /srv/with\040space rw - ext4 /dev/sda1 rw
  #|1004 1000 0:57 / /srv/with\040space rw - tmpfs tmpfs rw
  #|1005 1000 8:1 /data /var/lib/stacked rw - tmpfs tmpfs rw
  #|1006 1005 8:1 /data /var/lib/stacked rw - ext4 /dev/sda1 rw
  #|1007 1000 253:1 /home/u/.local/share/containers/storage/overlay-containers/c/userdata/secrets/p /run/secrets/from-graphroot rw,relatime - ext4 /dev/vda1 rw
  #|

///|
test "is_memory_mount" {
  inspect(
    @procfs.is_memory_mount(mountinfo, "/run/forwardproxy"),
    content="true",
  )
  inspect(@procfs.is_memory_mount(mountinfo, "/"), content="false")
  inspect(@procfs.is_memory_mount(mountinfo, "/run"), content="false")
  inspect(@procfs.is_memory_mount(mountinfo, "/srv/with space"), content="true")
  inspect(
    @procfs.is_memory_mount(mountinfo, "/var/lib/stacked"),
    content="false",
  )
}

///|
test "is_memory_mount on file bind mounts" {
  inspect(
    @procfs.is_memory_mount(mountinfo, "/run/secrets/forwardproxy-parent"),
    content="true",
  )
  inspect(
    @procfs.is_memory_mount(mountinfo, "/run/secrets/from-graphroot"),
    content="false",
  )
  inspect(
    @procfs.is_memory_mount(mountinfo, "/run/secrets/not-mounted"),
    content="false",
  )
}
