///|
fn run_probes(start : Bool, threshold : Int32, results : Array[Bool]) -> String {
  let r = @route.Reachability::new(start, threshold~)
  let out = StringBuilder()
  for reachable in results {
    let flipped = r.observe(reachable)
    out.write_string(if r.up() { "U" } else { "D" })
    if flipped {
      out.write_string("!")
    }
    out.write_string(" ")
  }
  out.to_string().trim_end().to_owned()
}

///|
test "a single failed probe does not switch" {
  inspect(
    run_probes(true, 2, [true, false, true, false, true]),
    content="U U U U U",
  )
}

///|
test "two failed probes in a row switch to down, two successes back to up" {
  inspect(
    run_probes(true, 2, [false, false, false, true, false, true, true]),
    content="U D! D D D D U!",
  )
}

///|
test "threshold 1 follows every probe" {
  inspect(run_probes(false, 1, [true, false, true]), content="U! D! U!")
}

///|
test "threshold below 1 behaves like 1" {
  inspect(run_probes(false, 0, [true]), content="U!")
}

///|
test "decide" {
  inspect(@route.decide(true, Ready), content="upstream")
  inspect(@route.decide(false, Ready), content="direct")
  inspect(@route.decide(true, Missing(retry_at=0)), content="direct")
  inspect(@route.decide(false, Missing(retry_at=0)), content="direct")
}

///|
test "kerberos_due" {
  inspect(@route.kerberos_due(true, Missing(retry_at=100), 100), content="true")
  inspect(@route.kerberos_due(true, Missing(retry_at=100), 99), content="false")
  inspect(
    @route.kerberos_due(false, Missing(retry_at=100), 200),
    content="false",
  )
  inspect(@route.kerberos_due(true, Ready, 200), content="false")
}
