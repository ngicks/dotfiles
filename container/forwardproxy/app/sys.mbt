///|
#borrow(path, args)
extern "C" fn execv_ffi(path : Bytes, args : Bytes, argc : Int32) -> Int32 = "forwardproxy_execv"

///|
extern "C" fn exit_ffi(code : Int32) = "exit"

///|
/// Replace this process with `path`, passing `args` as argv[1..].
///
/// Returns only on failure. The environment is inherited, so set variables
/// with `@env.set_env_var` beforehand.
pub fn exec(path : String, args : Array[String]) -> Unit raise RunError {
  let argv = @buffer.Buffer()
  for arg in [path, ..args] {
    argv.write_bytesview(@utf8.encode(arg))
    argv.write_byte(b'\x00')
  }
  let c_path = @buffer.Buffer()
  c_path.write_bytesview(@utf8.encode(path))
  c_path.write_byte(b'\x00')
  let errno = execv_ffi(c_path.to_bytes(), argv.to_bytes(), args.length() + 1)
  raise RunError("exec \{path} failed with errno \{errno}")
}

///|
/// Terminate the process with `code`.
pub fn exit(code : Int32) -> Unit {
  exit_ffi(code)
}
