///|
test "krb5.conf with DNS discovery" {
  inspect(
    @render.krb5_conf(realm="CORP.EXAMPLE"),
    content=(
      #|# Rendered by `forwardproxy run`.
      #|[libdefaults]
      #|    default_realm = CORP.EXAMPLE
      #|    dns_lookup_kdc = true
      #|    dns_lookup_realm = false
      #|    # Reverse DNS often maps the parent proxy's address to a name that is
      #|    # not part of its HTTP/ service principal.
      #|    rdns = false
      #|    # The parent host from the URL is usually the name in the HTTP/ service
      #|    # principal, while forward canonicalization follows CNAMEs (and the
      #|    # first name of a hosts line) to a different one. fallback tries the
      #|    # name as given first and the canonical name only when that fails.
      #|    dns_canonicalize_hostname = fallback
      #|
    ),
  )
}

///|
test "krb5.conf with an explicit KDC" {
  inspect(
    @render.krb5_conf(realm="CORP.EXAMPLE", kdc="dc1.corp.example:88"),
    content=(
      #|# Rendered by `forwardproxy run`.
      #|[libdefaults]
      #|    default_realm = CORP.EXAMPLE
      #|    dns_lookup_kdc = true
      #|    dns_lookup_realm = false
      #|    # Reverse DNS often maps the parent proxy's address to a name that is
      #|    # not part of its HTTP/ service principal.
      #|    rdns = false
      #|    # The parent host from the URL is usually the name in the HTTP/ service
      #|    # principal, while forward canonicalization follows CNAMEs (and the
      #|    # first name of a hosts line) to a different one. fallback tries the
      #|    # name as given first and the canonical name only when that fails.
      #|    dns_canonicalize_hostname = fallback
      #|
      #|[realms]
      #|    CORP.EXAMPLE = {
      #|        kdc = dc1.corp.example:88
      #|    }
      #|
    ),
  )
}

///|
test "squid.conf in upstream mode" {
  inspect(
    @render.squid_conf(
      parent={
        host: "proxy.corp.example",
        port: 8080,
        principal: "alice@CORP.EXAMPLE",
      },
      tls_cert="/run/forwardproxy/tls.crt",
      tls_key="/run/forwardproxy/tls.key",
      effective_user="proxy",
    ),
    content=(
      #|# Rendered by `forwardproxy run`.
      #|visible_hostname forwardproxy
      #|
      #|# Explicit proxy for clients that set HTTP_PROXY / HTTPS_PROXY.
      #|http_port 0.0.0.0:21328
      #|
      #|# Interception ports. nftables in this network namespace redirects consumer
      #|# tcp/80 and tcp/443 here and drops direct connections to them.
      #|http_port 0.0.0.0:21329 intercept
      #|# Squid peeks at the TLS ClientHello for the SNI and then splices the
      #|# connection, into a CONNECT tunnel through the parent in upstream mode.
      #|# Staring or bumping would make squid terminate TLS, which needs a CA that
      #|# consumers trust and an own TLS connection to the origin. The certificate
      #|# below only satisfies the https_port syntax and is never presented.
      #|# generate-host-certificates=off keeps squid from starting the certgen
      #|# helper, which would fail on its uninitialised database.
      #|https_port 0.0.0.0:21330 intercept ssl-bump tls-cert=/run/forwardproxy/tls.crt tls-key=/run/forwardproxy/tls.key generate-host-certificates=off
      #|acl step1 at_step SslBump1
      #|ssl_bump peek step1
      #|ssl_bump splice all
      #|# Non-TLS traffic on tcp/443 is tunnelled to its original destination.
      #|on_unsupported_protocol tunnel all
      #|
      #|# Upstream mode: every request goes to the parent proxy.
      #|cache_peer proxy.corp.example parent 8080 0 no-query no-digest no-netdb-exchange default name=parent login=NEGOTIATE:alice@CORP.EXAMPLE
      #|never_direct allow all
      #|
      #|# Consumers on podman networks and port forwarding from the host.
      #|acl localnet src 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 127.0.0.0/8 ::1
      #|http_access allow localnet
      #|http_access deny all
      #|
      #|# dns_nameservers is deliberately unset. For intercepted traffic squid
      #|# resolves the Host header or the SNI itself and refuses to forward when
      #|# none of the answers equals the address the consumer connected to.
      #|# Consumers resolve through aardvark-dns on the forwardproxy network, and
      #|# /etc/resolv.conf of this container points at the same aardvark-dns, so
      #|# both sides ask the same upstream resolvers.
      #|# negative_dns_ttl is also the minimum time squid keeps a positive answer.
      #|# The default of one minute outlives the TTL of CDN names that rotate
      #|# their addresses, so squid would verify against an answer the consumers
      #|# no longer get. One second lets squid follow the record TTL.
      #|negative_dns_ttl 1 second
      #|
      #|cache deny all
      #|# The ICMP pinger needs raw sockets, which the container lacks.
      #|pinger_enable off
      #|
      #|# Debian's squid drops root after startup. The supervisor hands the state
      #|# directory and its stdout/stderr to this user so the worker can read the
      #|# keytab and squid.conf and reopen the log targets.
      #|cache_effective_user proxy
      #|pid_filename none
      #|logfile_rotate 0
      #|access_log stdio:/dev/stdout
      #|cache_log /dev/stderr
      #|# The default of 30 seconds outlasts podman's 10 second stop timeout.
      #|shutdown_lifetime 3 seconds
      #|
    ),
  )
}

///|
test "squid.conf in direct mode" {
  inspect(
    @render.squid_conf(
      tls_cert="/run/forwardproxy/tls.crt",
      tls_key="/run/forwardproxy/tls.key",
      effective_user="proxy",
    ),
    content=(
      #|# Rendered by `forwardproxy run`.
      #|visible_hostname forwardproxy
      #|
      #|# Explicit proxy for clients that set HTTP_PROXY / HTTPS_PROXY.
      #|http_port 0.0.0.0:21328
      #|
      #|# Interception ports. nftables in this network namespace redirects consumer
      #|# tcp/80 and tcp/443 here and drops direct connections to them.
      #|http_port 0.0.0.0:21329 intercept
      #|# Squid peeks at the TLS ClientHello for the SNI and then splices the
      #|# connection, into a CONNECT tunnel through the parent in upstream mode.
      #|# Staring or bumping would make squid terminate TLS, which needs a CA that
      #|# consumers trust and an own TLS connection to the origin. The certificate
      #|# below only satisfies the https_port syntax and is never presented.
      #|# generate-host-certificates=off keeps squid from starting the certgen
      #|# helper, which would fail on its uninitialised database.
      #|https_port 0.0.0.0:21330 intercept ssl-bump tls-cert=/run/forwardproxy/tls.crt tls-key=/run/forwardproxy/tls.key generate-host-certificates=off
      #|acl step1 at_step SslBump1
      #|ssl_bump peek step1
      #|ssl_bump splice all
      #|# Non-TLS traffic on tcp/443 is tunnelled to its original destination.
      #|on_unsupported_protocol tunnel all
      #|
      #|# Direct mode: the parent proxy is unreachable, so squid connects to the
      #|# origin servers itself. Intercepted connections go to the address the
      #|# consumer connected to.
      #|always_direct allow all
      #|
      #|# Consumers on podman networks and port forwarding from the host.
      #|acl localnet src 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 127.0.0.0/8 ::1
      #|http_access allow localnet
      #|http_access deny all
      #|
      #|# dns_nameservers is deliberately unset. For intercepted traffic squid
      #|# resolves the Host header or the SNI itself and refuses to forward when
      #|# none of the answers equals the address the consumer connected to.
      #|# Consumers resolve through aardvark-dns on the forwardproxy network, and
      #|# /etc/resolv.conf of this container points at the same aardvark-dns, so
      #|# both sides ask the same upstream resolvers.
      #|# negative_dns_ttl is also the minimum time squid keeps a positive answer.
      #|# The default of one minute outlives the TTL of CDN names that rotate
      #|# their addresses, so squid would verify against an answer the consumers
      #|# no longer get. One second lets squid follow the record TTL.
      #|negative_dns_ttl 1 second
      #|
      #|cache deny all
      #|# The ICMP pinger needs raw sockets, which the container lacks.
      #|pinger_enable off
      #|
      #|# Debian's squid drops root after startup. The supervisor hands the state
      #|# directory and its stdout/stderr to this user so the worker can read the
      #|# keytab and squid.conf and reopen the log targets.
      #|cache_effective_user proxy
      #|pid_filename none
      #|logfile_rotate 0
      #|access_log stdio:/dev/stdout
      #|cache_log /dev/stderr
      #|# The default of 30 seconds outlasts podman's 10 second stop timeout.
      #|shutdown_lifetime 3 seconds
      #|
    ),
  )
}

///|
test "nft ruleset" {
  inspect(
    @render.nft_ruleset(iface="eth0"),
    content=(
      #|# Rendered by `forwardproxy run`.
      #|table ip forwardproxy {}
      #|delete table ip forwardproxy
      #|table ip forwardproxy {
      #|	chain prerouting {
      #|		type nat hook prerouting priority dstnat; policy accept;
      #|		iifname "eth0" tcp dport 80 redirect to :21329
      #|		iifname "eth0" tcp dport 443 redirect to :21330
      #|	}
      #|
      #|	# Squid trusts the original destination of a connection on an
      #|	# interception port. A direct connection to those ports has none, so
      #|	# only redirected connections may reach them. The redirect has already
      #|	# rewritten the port when the input hook runs, so the port alone cannot
      #|	# tell the two apart; the dnat conntrack status can.
      #|	chain input {
      #|		type filter hook input priority filter; policy accept;
      #|		tcp dport { 21329, 21330 } ct status dnat accept
      #|		tcp dport { 21329, 21330 } drop
      #|	}
      #|
      #|	# Consumers send all their traffic here. Forwarding it would let
      #|	# anything besides tcp/80 and tcp/443 leave through the egress network.
      #|	chain forward {
      #|		type filter hook forward priority filter; policy drop;
      #|	}
      #|}
      #|
    ),
  )
}

///|
test "ktutil commands" {
  inspect(
    @render.ktutil_addent("alice@CORP.EXAMPLE") +
    @render.ktutil_write("/run/forwardproxy/krb5.keytab"),
    content=(
      #|addent -password -p alice@CORP.EXAMPLE -k 1 -f
      #|wkt /run/forwardproxy/krb5.keytab
      #|quit
      #|
    ),
  )
}
