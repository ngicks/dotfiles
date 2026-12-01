///|
let usage : String =
  #|usage: forwardproxy run
  #|
  #|  run    prepare Kerberos, TLS and nftables state, then run and supervise
  #|         squid, switching between the parent proxy and direct connections

///|
async fn main {
  let code = match @env.args() {
    [_, "run"] => run()
    [_, "help" | "-h" | "--help"] => {
      println(usage)
      0
    }
    _ => {
      @app.log(usage)
      2
    }
  }
  @app.exit(code)
}

///|
async fn run() -> Int32 {
  @app.run() catch {
    @app.CredentialsRejected(_) as err => {
      @app.log("error: \{err}")
      @app.CREDENTIALS_REJECTED_EXIT
    }
    @app.InvalidConfig(_) as err => {
      @app.log("error: \{err}")
      invalid_config_exit
    }
    err => {
      @app.log("error: \{@app.error_message(err)}")
      1
    }
  }
}

///|
/// Exit code of `run` when the secret or the domain drop-in is unusable. The
/// unit lists it in RestartPreventExitStatus= as well.
let invalid_config_exit : Int32 = 4
