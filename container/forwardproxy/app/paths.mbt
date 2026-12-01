///|
/// Variable that `Secret=forwardproxy-parent,type=env` fills with the parent
/// URL. A mounted secret would be copied to persistent disk even with
/// `--transient-store`, while the env value only reaches the OCI bundle under
/// the runroot.
let secret_env : String = "FORWARDPROXY_PARENT_URL"

///|
/// The unit's tmpfs for everything derived from the secret.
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
