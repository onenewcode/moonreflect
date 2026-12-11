///|
async test "child report counts require matching positive totals and successful test logs" {
  let directory = @fs.tmpdir(prefix="moonreflect-child-counts ")
  defer @fs.remove(directory, recursive=true)
  let log = "Total tests: 2, passed: 2, failed: 0.\n"
  @fs.write_text(directory + "/tests.log", log)
  fn fixture(total, count, digest) {
    json_object([
      ("status", json_string("PASS")),
      ("executed_tests", json_int(total)),
      (
        "results",
        @json.Json::array([
          json_object([
            ("scenario_id", json_string("unit-tests")),
            ("command", strings_json(["moon", "test"])),
            (
              "working_directory",
              json_string(@env.current_dir().unwrap_or(".")),
            ),
            ("backend", json_string("native")),
            ("mode", json_string("test-debug")),
            ("exit_code", json_int(0)),
            ("expected_exit_code", json_int(0)),
            ("executed_tests", json_int(count)),
            ("status", json_string("PASS")),
            ("artifact", json_string("tests.log")),
            ("artifact_sha256", json_string(digest)),
          ]),
        ]),
      ),
    ])
  }
  let data = fixture(2, 2, sha256(log))
  assert_eq(child_report_tests(data, directory), Some(2))
  assert_eq(child_report_tests(fixture(0, 2, sha256(log)), directory), None)
  assert_eq(child_report_tests(fixture(3, 2, sha256(log)), directory), None)
  assert_eq(child_report_tests(fixture(3, 3, sha256(log)), directory), None)
  assert_eq(child_report_tests(fixture(0, 0, sha256(log)), directory), None)
  @fs.write_text(directory + "/tests.log", "tampered\n")
  assert_eq(child_report_tests(data, directory), None)
  let failed = "Total tests: 2, passed: 1, failed: 1.\n"
  @fs.write_text(directory + "/tests.log", failed)
  assert_eq(child_report_tests(fixture(2, 2, sha256(failed)), directory), None)
  @fs.remove(directory + "/tests.log")
  assert_eq(child_report_tests(data, directory), None)
}
