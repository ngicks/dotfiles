///|
/// nftables ruleset for the network namespace of the squid container.
///
/// `iface` is the interface on the forwardproxy network. Consumers route all
/// traffic to it; tcp/80 and tcp/443 are redirected to squid's interception
/// ports, and udp/443 is forwarded to the other interfaces. Forwarding needs
/// net.ipv4.ip_forward=1 in this namespace. The ruleset first deletes its own table so that loading it again
/// replaces the rules in one transaction.
pub fn nft_ruleset(iface~ : String) -> String {
  let ports = "{ \{HTTP_INTERCEPT_PORT}, \{HTTPS_INTERCEPT_PORT} }"
  let ruleset =
    $|# Rendered by `forwardproxy run`.
    $|table ip forwardproxy {}
    $|delete table ip forwardproxy
    $|table ip forwardproxy {
    $|	chain prerouting {
    $|		type nat hook prerouting priority dstnat; policy accept;
    $|		iifname "\{iface}" tcp dport 80 redirect to :\{HTTP_INTERCEPT_PORT}
    $|		iifname "\{iface}" tcp dport 443 redirect to :\{HTTPS_INTERCEPT_PORT}
    $|	}
    $|
    $|	# Squid trusts the original destination of a connection on an
    $|	# interception port. A direct connection to those ports has none, so
    $|	# only redirected connections may reach them. The redirect has already
    $|	# rewritten the port when the input hook runs, so the port alone cannot
    $|	# tell the two apart; the dnat conntrack status can.
    $|	chain input {
    $|		type filter hook input priority filter; policy accept;
    $|		tcp dport \{ports} ct status dnat accept
    $|		tcp dport \{ports} drop
    $|	}
    $|
    $|	# Consumers send all their traffic here, and this chain is the only
    $|	# place that decides what leaves besides tcp/80 and tcp/443. Squid
    $|	# does not speak HTTP/3, so QUIC is forwarded past it. Everything else
    $|	# is rejected instead of dropped: the ICMP error fails a client at
    $|	# once, where a drop would make it wait for a timeout.
    $|	chain forward {
    $|		type filter hook forward priority filter; policy drop;
    $|		ct state established,related accept
    $|		iifname "\{iface}" oifname != "\{iface}" udp dport 443 accept
    $|		iifname "\{iface}" reject with icmp type admin-prohibited
    $|	}
    $|
    $|	# Hosts beyond this container have no route back to the consumers.
    $|	chain postrouting {
    $|		type nat hook postrouting priority srcnat; policy accept;
    $|		iifname "\{iface}" oifname != "\{iface}" masquerade
    $|	}
    $|}
    $|
  ruleset
}
