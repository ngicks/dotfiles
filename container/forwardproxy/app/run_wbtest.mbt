///|
test "kinit rejections that must not be retried" {
  for
    output in [
      "kinit: Preauthentication failed while getting initial credentials", "kinit: Client 'bob@CORP.TEST' not found in Kerberos database while getting initial credentials",
      "kinit: Password has expired while getting initial credentials", "kinit: Client's credentials have been revoked while getting initial credentials",
      "kinit: Decrypt integrity check failed while getting initial credentials",
    ] {
    assert_true(kinit_rejected(output), msg=output)
  }
}

///|
test "kinit failures that a retry may fix" {
  for
    output in [
      "kinit: Cannot contact any KDC for realm 'CORP.TEST' while getting initial credentials",
      "kinit: Cannot find KDC for realm \"CORP.TEST\" while getting initial credentials",
      "kinit: Keytab contains no suitable keys for alice@CORP.TEST while getting initial credentials",
    ] {
    assert_false(kinit_rejected(output), msg=output)
  }
}
