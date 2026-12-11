///|
async test "process JSON digest and path helpers preserve observable results" {
  assert_eq(
    @host.sha256("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    @host.sha256_hex(b"\x00\xff"),
    "06eb7d6a69ee19e5fbdf749018d3d2abfa04bcbd1365db312eb86dc7169389b8",
  )
  for
    (text, result) in [
      ("0", Some(0)),
      ("2147483647", Some(2147483647)),
      ("2147483648", None),
      ("", None),
      ("-1", None),
      ("1.0", None),
    ] {
    assert_eq(@host.parse_decimal(text[:]), result)
  }
  assert_eq(
    @host.test_counts(
      "Total tests: 2, passed: 2, failed: 0.\nTotal tests: 3, passed: 3, failed: 0.\n",
    ),
    (5, true),
  )
  for
    output in [
      "", "Total tests: 0, passed: 0, failed: 0.", "Total tests: 2, passed: 1, failed: 1.",
      "Total tests: 2147483648, passed: 0, failed: 0.", "Total tests: 1, passed: 1.",
    ] {
    assert_false(@host.test_counts(output).1)
  }
  assert_true(
    @host.diagnostic_matches(
      "Error: \\[4091\\][\\s\\S]*has no field depth", "Error: [4091]\nSnapshotLimits has no field depth.",
    ),
  )
  assert_false(
    @host.diagnostic_matches(
      "Error: \\[4091\\][\\s\\S]*has no field depth", "unrelated import failure",
    ),
  )
  assert_false(@host.diagnostic_matches(".*", "anything"))
  let value = @host.json_object([
    ("s", @host.json_string("value")),
    ("n", @host.json_int(3)),
    ("a", @host.strings_json(["one"])),
  ])
  assert_eq(@host.get_string(value, "s"), "value")
  assert_eq(@host.get_string(value, "n"), "")
  assert_eq(@host.get_array(value, "a"), [@host.json_string("one")])
  assert_eq(@host.get_array(value, "missing"), [])
  assert_eq(@host.get_int(value, "n"), Some(3))
  assert_eq(@host.get_int(value, "s"), None)
  assert_eq(@host.get_value(value, "absent"), @json.null)
  assert_true(@host.hex_digest("a".repeat(64), 64))
  assert_false(@host.hex_digest("A".repeat(64), 64))
  assert_true(@host.decimal_text("123"))
  assert_false(@host.decimal_text(""))
  for path in ["a", "a/b"] {
    assert_true(@host.safe_relative(path))
  }
  for path in ["", "/a", "a/../b", "a//b", "a\\b", "./a"] {
    assert_false(@host.safe_relative(path))
  }
  let cwd = @env.current_dir().unwrap_or(".")
  let empty = @host.command(cwd, [])
  assert_eq(empty.code, 127)
  assert_eq(empty.bytes, b"empty command")
  let moon = @host.executable_path("moon").unwrap()
  assert_true(@path.Path(moon).is_absolute())
  assert_eq(@host.executable_path(moon), Some(moon))
  assert_eq(@host.executable_path("moonreflect-command-does-not-exist"), None)
  let result = @host.command(cwd, [moon, "version"])
  assert_eq(result.code, 0)
  assert_true(result.output.contains("moon 0.1.20261207"))
  assert_eq(@utf8.decode_lossy(result.bytes[:]), result.output)
  let compiler = @host.compiler_version_command()
  assert_eq(@host.command(cwd, compiler).code, 0)
  let source = @fs.tmpdir(prefix="moonreflect-copy-source ")
  let target = @fs.tmpdir(prefix="moonreflect-copy-target ")
  defer @fs.remove(source, recursive=true)
  defer @fs.remove(target, recursive=true)
  @fs.mkdir(source + "/nested")
  @fs.write_binary(source + "/nested/exact.txt", b"\x00\xff")
  @host.copy_tree(source, target, templates=true)
  assert_eq(@fs.read_binary(target + "/nested/exact"), b"\x00\xff")
}
