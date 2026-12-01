///|
extern "C" fn exit_ffi(code : Int32) = "exit"

///|
extern "C" fn forward_signals_ffi() -> Int32 = "forwardproxy_forward_signals"

///|
extern "C" fn set_child_ffi(pid : Int32) = "forwardproxy_set_child"

///|
extern "C" fn kill_ffi(pid : Int32, sig : Int32) -> Int32 = "forwardproxy_kill"

///|
extern "C" fn sighup_ffi() -> Int32 = "forwardproxy_sighup"

///|
extern "C" fn sigterm_ffi() -> Int32 = "forwardproxy_sigterm"

///|
#borrow(name)
extern "C" fn scrub_env_ffi(name : Bytes) = "forwardproxy_scrub_env"

///|
/// Terminate the process with `code`.
pub fn exit(code : Int32) -> Unit {
  exit_ffi(code)
}

///|
/// Forward SIGTERM, SIGINT and SIGHUP to the child set with `set_child`, or
/// exit with 128 + signal while there is none.
///
/// moonbitlang/async would otherwise cancel the whole program on these
/// signals, which loses squid's exit status and turns a SIGHUP into a stop.
fn forward_signals() -> Unit raise RunError {
  @signal.set_global_cancellation_signals([])
  let err = forward_signals_ffi()
  if err != 0 {
    raise RunError("cannot install the signal handlers: errno \{err}")
  }
}

///|
fn set_child(pid : Int32) -> Unit {
  set_child_ffi(pid)
}

///|
/// Ask squid to reread its configuration.
fn reconfigure(pid : Int32) -> Unit raise RunError {
  let err = kill_ffi(pid, sighup_ffi())
  if err != 0 {
    raise RunError("cannot send SIGHUP to squid: errno \{err}")
  }
}

///|
fn terminate(pid : Int32) -> Unit {
  ignore(kill_ffi(pid, sigterm_ffi()))
}

///|
/// Remove `name` from the environment and wipe its value from the bytes that
/// /proc/self/environ serves.
fn scrub_env(name : String) -> Unit {
  let c_name = @buffer.Buffer()
  c_name.write_bytesview(@utf8.encode(name))
  c_name.write_byte(b'\x00')
  scrub_env_ffi(c_name.to_bytes())
  @env.unset_env_var(name)
}
