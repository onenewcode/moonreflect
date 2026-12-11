///|
async test "internal packages accept descendants and reject three external consumers" {
  let root = repository_root(@env.current_dir().unwrap_or("."))
  let temporary = @fs.tmpdir(prefix="moonreflect-internal ")
  defer @fs.remove(temporary, recursive=true)
  @fs.mkdir(
    root + "/_build/evidence/v2-qa",
    recursive=true,
    allow_existing=true,
  )
  @host.copy_tree(root + "/tools/dev", temporary + "/dev")
  let legal = temporary + "/dev/src/cmd/legal"
  @fs.mkdir(legal, recursive=true)
  @fs.write_text(
    legal + "/moon.pkg",
    "import {\n  \"moonreflect/dev/internal/host\",\n  \"moonreflect/dev/internal/evidence\",\n  \"moonreflect/dev/internal/verify\",\n  \"moonbitlang/core/async\",\n} for \"test\"\n",
  )
  @fs.write_text(
    legal + "/legal_test.mbt",
    "async test {\n  assert_eq(@host.parse_decimal(\"3\"), Some(3))\n  assert_true(@evidence.bound_path(\"tests/moon.mod\"))\n  assert_eq(@verify.run([\"dev\", \"unknown\"]), 2)\n}\n",
  )
  let result = @host.command(temporary + "/dev", [
    "moon", "test", "src/cmd/legal", "--target", "native", "--deny-warn",
  ])
  @fs.write_binary(
    root + "/_build/evidence/v2-qa/internal-legal.log",
    result.bytes,
  )
  assert_eq(result.code, 0, msg=result.output)
  assert_eq(@host.test_counts(result.output), (1, true))
  let outside = temporary + "/outside"
  @fs.mkdir(outside + "/src", recursive=true)
  @fs.write_text(
    outside + "/moon.mod",
    "name = \"moonreflect/outsider\"\nsource = \"src\"\nimport {\n  \"moonreflect/dev@0.1.0\",\n}\n",
  )
  @fs.write_text(outside + "/src/check.mbt", "fn allowed() -> Int { 1 }\n")
  @fs.write_text(
    temporary + "/moon.work",
    "members = [\"./dev\", \"./outside\"]\n",
  )
  for pkg_name in ["host", "evidence", "verify"] {
    @fs.write_text(
      outside + "/src/moon.pkg",
      "import {\n  \"moonreflect/dev/internal/" + pkg_name + "\",\n}\n",
    )
    let rejected = @host.command(outside, [
      "moon", "check", "src", "--target", "native",
    ])
    @fs.write_binary(
      root + "/_build/evidence/v2-qa/internal-reject-" + pkg_name + ".log",
      rejected.bytes,
    )
    assert_true(rejected.code != 0)
    assert_true(
      rejected.output.contains("due to internal visibility rules"),
      msg=rejected.output,
    )
    assert_true(
      rejected.output.contains("moonreflect/dev/internal/" + pkg_name),
      msg=rejected.output,
    )
  }
}
