///|
/// Parent proxy and the Kerberos principal squid authenticates as.
pub(all) struct Peer {
  host : String
  port : Int32
  principal : String
}

///|
/// squid.conf for one route. With `parent`, squid sends every request to the
/// parent proxy and authenticates with Kerberos (upstream mode). Without it,
/// squid connects to the origin servers itself (direct mode).
///
/// Squid itself turns the keytab named by `KRB5_KTNAME` into tickets and
/// renews them, so no ticket cache has to be maintained outside squid.
pub fn squid_conf(
  parent? : Peer,
  tls_cert~ : String,
  tls_key~ : String,
  effective_user~ : String,
) -> String {
  let route = match parent {
    Some(p) =>
      (
        $|# Upstream mode: every request goes to the parent proxy.
        $|cache_peer \{p.host} parent \{p.port} 0 no-query no-digest no-netdb-exchange default name=parent login=NEGOTIATE:\{p.principal}
        $|never_direct allow all
      )
    None =>
      (
        $|# Direct mode: the parent proxy is unreachable, so squid connects to the
        $|# origin servers itself. Intercepted connections go to the address the
        $|# consumer connected to.
        $|always_direct allow all
      )
  }
  let conf =
    $|# Rendered by `forwardproxy run`.
    $|visible_hostname forwardproxy
    $|
    $|# Explicit proxy for clients that set HTTP_PROXY / HTTPS_PROXY.
    $|http_port 0.0.0.0:\{EXPLICIT_PORT}
    $|
    $|# Interception ports. nftables in this network namespace redirects consumer
    $|# tcp/80 and tcp/443 here and drops direct connections to them.
    $|http_port 0.0.0.0:\{HTTP_INTERCEPT_PORT} intercept
    $|# Squid peeks at the TLS ClientHello for the SNI and then splices the
    $|# connection, into a CONNECT tunnel through the parent in upstream mode.
    $|# Staring or bumping would make squid terminate TLS, which needs a CA that
    $|# consumers trust and an own TLS connection to the origin. The certificate
    $|# below only satisfies the https_port syntax and is never presented.
    $|# generate-host-certificates=off keeps squid from starting the certgen
    $|# helper, which would fail on its uninitialised database.
    $|https_port 0.0.0.0:\{HTTPS_INTERCEPT_PORT} intercept ssl-bump tls-cert=\{tls_cert} tls-key=\{tls_key} generate-host-certificates=off
    $|acl step1 at_step SslBump1
    $|ssl_bump peek step1
    $|ssl_bump splice all
    $|# Non-TLS traffic on tcp/443 is tunnelled to its original destination.
    $|on_unsupported_protocol tunnel all
    $|
    $|\{route}
    $|
    $|# Consumers on podman networks and port forwarding from the host.
    $|acl localnet src 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 127.0.0.0/8 ::1
    $|http_access allow localnet
    $|http_access deny all
    $|
    $|# dns_nameservers is deliberately unset. For intercepted traffic squid
    $|# resolves the Host header or the SNI itself and refuses to forward when
    $|# none of the answers equals the address the consumer connected to.
    $|# Consumers resolve through aardvark-dns on the forwardproxy network, and
    $|# /etc/resolv.conf of this container points at the same aardvark-dns, so
    $|# both sides ask the same upstream resolvers.
    $|# negative_dns_ttl is also the minimum time squid keeps a positive answer.
    $|# The default of one minute outlives the TTL of CDN names that rotate
    $|# their addresses, so squid would verify against an answer the consumers
    $|# no longer get. One second lets squid follow the record TTL.
    $|negative_dns_ttl 1 second
    $|
    $|cache deny all
    $|# The ICMP pinger needs raw sockets, which the container lacks.
    $|pinger_enable off
    $|
    $|# Debian's squid drops root after startup. The supervisor hands the state
    $|# directory and its stdout/stderr to this user so the worker can read the
    $|# keytab and squid.conf and reopen the log targets.
    $|cache_effective_user \{effective_user}
    $|pid_filename none
    $|logfile_rotate 0
    $|access_log stdio:/dev/stdout
    $|cache_log /dev/stderr
    $|# The default of 30 seconds outlasts podman's 10 second stop timeout.
    $|shutdown_lifetime 3 seconds
    $|
  conf
}
