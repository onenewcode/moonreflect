///|
test "execution metadata requires both pinned core source digests" {
  let versions : Array[(String, @json.Json)] = []
  for
    (name, output) in [
      ("moon", "moon 0.1.20261207 (454d7df 2026-12-07)"),
      ("moonc", "v1.0.0-rc2+ca74ebe6d (2026-12-04)"),
      ("moonrun", "moonrun 0.1.20261207 (454d7df 2026-12-07)"),
      ("node", "recorded node version"),
      ("cc", "recorded native compiler version"),
    ] {
    versions.push(
      (
        name,
        @host.json_object([
          ("command", @host.strings_json([name])),
          ("exit_code", @host.json_int(0)),
          ("output", @host.json_string(output)),
        ]),
      ),
    )
  }
  let digests = [
    (
      "moon.mod", "530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd",
    ),
    (
      "builtin/pkg.generated.mbti", "2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc",
    ),
  ]
  let stdlib : Map[String, @json.Json] = Map([])
  for (name, expected) in digests {
    stdlib.set(name, @host.json_string(expected))
  }
  let metadata = @host.json_object([
    ("toolchain", @host.json_object(versions)),
    ("stdlib", @json.Json::object(stdlib)),
    ("platform", @host.json_string("Linux")),
    ("started_unix_ms", @host.json_string("1797060000000")),
  ])
  let original = metadata.stringify()
  assert_true(@evidence.execution_metadata_valid(metadata))
  assert_eq(metadata.stringify(), original)
  let incorrect = "0000000000000000000000000000000000000000000000000000000000000000"
  assert_true(@host.hex_digest(incorrect, 64))
  for (name, expected) in digests {
    stdlib.set(name, @host.json_string(incorrect))
    let invalid = metadata.stringify()
    assert_false(@evidence.execution_metadata_valid(metadata))
    assert_eq(metadata.stringify(), invalid)
    stdlib.set(name, @host.json_string(expected))
    assert_true(@evidence.execution_metadata_valid(metadata))
    assert_eq(metadata.stringify(), original)
  }
}

///|
async test "candidate report public workflow records logs and fails closed" {
  let mut path = @path.Path(@env.current_dir().unwrap_or(".")).resolve()
  while !(@fs.exists(path.to_string() + "/moon.work") &&
        @fs.exists(path.to_string() + "/runtime/moon.mod")) {
    path = path.dirname()
  }
  let root = path.to_string()
  let directory = @fs.tmpdir(prefix="moonreflect-evidence-test ")
  defer @fs.remove(directory, recursive=true)
  let report = @evidence.make_report(root, directory, "self-test")
  assert_eq(report.root(), @fs.realpath(root))
  assert_eq(report.directory(), @fs.realpath(directory))
  assert_true(@host.hex_digest(report.revision(), 40))
  assert_true(report.succeeded())
  report.set_extra("note", @host.json_string("retained"))
  assert_eq(report.extra("note"), @host.json_string("retained"))
  assert_eq(report.extra("missing"), @json.null)
  assert_eq(@host.get_string(report.data(), "note"), "retained")
  let (digest, manifest) = @evidence.candidate_binding(root)
  assert_eq(@evidence.manifest_digest(manifest), Some(digest))
  assert_eq(@host.get_string(report.data(), "candidate_sha256"), digest)
  assert_true(@evidence.bound_path("tests/src/conformance/public_api_test.mbt"))
  assert_false(@evidence.bound_path("docs/example.md"))
  assert_true(
    @host.hex_digest(@evidence.committed_binding(root, report.revision()), 64),
  )
  assert_true(
    @evidence.report_binding_valid(
      report.data(),
      report.data(),
      committed=false,
    ),
  )
  let metadata = @evidence.execution_metadata(root)
  assert_true(@evidence.execution_metadata_valid(metadata))
  assert_false(@evidence.execution_metadata_valid(@json.null))
  let ran = report.run("version", ["moon", "version"])
  assert_eq(ran.code, 0)
  assert_eq(@fs.read_binary(directory + "/version.log"), ran.bytes)
  report.compare("comparison", true, "assertion passed")
  assert_true(report.succeeded())
  report.save()
  let data = @evidence.load_report(directory + "/report.json")
  assert_eq(@host.get_string(data, "scope"), "self-test")
  let rows = @evidence.indexed_rows(
    data,
    Map([("version", 0), ("comparison", 0)]),
  ).unwrap()
  assert_eq(rows.length(), 2)
  assert_true(@evidence.row_metadata_valid(rows.get("version").unwrap()))
  assert_true(@evidence.indexed_rows(data, Map([])) is None)
  assert_false(@evidence.matrix_valid(rows))
  assert_true(@evidence.logs_valid(data, directory))
  assert_true(@evidence.safe_artifact(directory, "version.log"))
  assert_false(@evidence.safe_artifact(directory, "../version.log"))
  assert_true(@evidence.verified_test_total(data, directory) is None)
  @fs.write_text(directory + "/version.log", "altered")
  assert_false(@evidence.logs_valid(data, directory))
  assert_eq(@evidence.load_report(directory + "/missing.json"), @json.null)
  report.require(false)
  report.require(true)
  assert_false(report.succeeded())
  report.compare("failed", false, "intended rejection")
  report.save()
  assert_eq(
    @host.get_string(
      @evidence.load_report(directory + "/report.json"),
      "status",
    ),
    "FAIL",
  )
}
