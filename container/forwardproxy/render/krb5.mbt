///|
/// krb5.conf for ktutil, kinit and squid.
///
/// Without `kdc`, MIT Kerberos finds the KDCs through the DNS SRV records
/// that every AD domain publishes.
pub fn krb5_conf(realm~ : String, kdc? : String) -> String {
  let sb = StringBuilder()
  sb <+
    $|# Rendered by `forwardproxy run`.
    $|[libdefaults]
    $|    default_realm = \{realm}
    $|    dns_lookup_kdc = true
    $|    dns_lookup_realm = false
    $|    # Reverse DNS often maps the parent proxy's address to a name that is
    $|    # not part of its HTTP/ service principal.
    $|    rdns = false
    $|    # The parent host from the URL is usually the name in the HTTP/ service
    $|    # principal, while forward canonicalization follows CNAMEs (and the
    $|    # first name of a hosts line) to a different one. fallback tries the
    $|    # name as given first and the canonical name only when that fails.
    $|    dns_canonicalize_hostname = fallback
    $|
  if kdc is Some(kdc) {
    sb <+
      $|
      $|[realms]
      $|    \{realm} = {
      $|        kdc = \{kdc}
      $|    }
      $|
  }
  sb.to_string()
}
