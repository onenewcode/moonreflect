///|
async test "child report counts require matching positive totals and successful test logs" {
  let directory = @fs.tmpdir(prefix="moonreflect-child-counts ")
  defer @fs.remove(directory, recursive=true)
  let log = "Total tests: 2, passed: 2, failed: 0.\n"
  @fs.write_text(directory + "/tests.log", log)
  fn fixture(total, count, digest) {
    @host.json_object([
      ("status", @host.json_string("PASS")),
      ("executed_tests", @host.json_int(total)),
      (
        "results",
        @json.Json::array([
          @host.json_object([
            ("scenario_id", @host.json_string("unit-tests")),
            ("command", @host.strings_json(["moon", "test"])),
            (
              "working_directory",
              @host.json_string(@env.current_dir().unwrap_or(".")),
            ),
            ("backend", @host.json_string("native")),
            ("mode", @host.json_string("test-debug")),
            ("exit_code", @host.json_int(0)),
            ("expected_exit_code", @host.json_int(0)),
            ("executed_tests", @host.json_int(count)),
            ("status", @host.json_string("PASS")),
            ("artifact", @host.json_string("tests.log")),
            ("artifact_sha256", @host.json_string(digest)),
          ]),
        ]),
      ),
    ])
  }
  let data = fixture(2, 2, @host.sha256(log))
  assert_eq(@evidence.verified_test_total(data, directory), Some(2))
  assert_eq(
    @evidence.verified_test_total(fixture(0, 2, @host.sha256(log)), directory),
    None,
  )
  assert_eq(
    @evidence.verified_test_total(fixture(3, 2, @host.sha256(log)), directory),
    None,
  )
  assert_eq(
    @evidence.verified_test_total(fixture(3, 3, @host.sha256(log)), directory),
    None,
  )
  assert_eq(
    @evidence.verified_test_total(fixture(0, 0, @host.sha256(log)), directory),
    None,
  )
  @fs.write_text(directory + "/tests.log", "tampered\n")
  assert_eq(@evidence.verified_test_total(data, directory), None)
  let failed = "Total tests: 2, passed: 1, failed: 1.\n"
  @fs.write_text(directory + "/tests.log", failed)
  assert_eq(
    @evidence.verified_test_total(
      fixture(2, 2, @host.sha256(failed)),
      directory,
    ),
    None,
  )
  @fs.remove(directory + "/tests.log")
  assert_eq(@evidence.verified_test_total(data, directory), None)
}
