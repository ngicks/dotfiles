///|
/// Explicit proxy port. Consumers set `HTTP(S)_PROXY` to it.
pub const EXPLICIT_PORT : Int32 = 21328

///|
/// Squid port that receives consumer tcp/80 through the nftables redirect.
pub const HTTP_INTERCEPT_PORT : Int32 = 21329

///|
/// Squid port that receives consumer tcp/443 through the nftables redirect.
pub const HTTPS_INTERCEPT_PORT : Int32 = 21330
