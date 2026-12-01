///|
let usage : String =
  #|usage: forwardproxy run
  #|
  #|  run    prepare Kerberos, TLS and nftables state, then exec squid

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
      return credentials_rejected_exit
    }
    @app.InvalidConfig(_) as err => {
      @app.log("error: \{err}")
      return invalid_config_exit
    }
    err => @app.log("error: \{@app.error_message(err)}")
  }
  1
}

///|
/// Exit code of `run` when the KDC rejects the credentials. The unit lists it
/// in RestartPreventExitStatus= so that systemd does not retry the logon.
let credentials_rejected_exit : Int32 = 3

///|
/// Exit code of `run` when the secret or the domain drop-in is unusable. The
/// unit lists it in RestartPreventExitStatus= as well.
let invalid_config_exit : Int32 = 4
