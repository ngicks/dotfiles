///|
/// Where the unit bind-mounts the decrypted `forwardproxy-parent` secret from
/// a tmpfs file.
let secret_path : String = "/run/secrets/forwardproxy-parent"

///|
/// tmpfs for everything derived from the secret. It must be memory-backed.
let state_dir : String = "/run/forwardproxy"

///|
let krb5_conf_path : String = state_dir + "/krb5.conf"

///|
let keytab_path : String = state_dir + "/krb5.keytab"

///|
let squid_conf_path : String = state_dir + "/squid.conf"

///|
let tls_cert_path : String = state_dir + "/tls.crt"

///|
let tls_key_path : String = state_dir + "/tls.key"

///|
let nft_path : String = state_dir + "/nft.conf"

///|
let squid_path : String = "/usr/sbin/squid"

///|
/// The user Debian's squid switches to after startup.
let squid_user : String = "proxy"

///|
/// Network address and prefix of the `forwardproxy` podman network.
let forwardproxy_network : String = "10.213.28.0"

///|
let forwardproxy_prefix : Int32 = 24
