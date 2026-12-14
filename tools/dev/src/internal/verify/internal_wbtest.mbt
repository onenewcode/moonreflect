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

///|
async test "runtime internal packages accept family and reject siblings and outsiders" {
  let root = repository_root(@env.current_dir().unwrap_or("."))
  let evidence = root + "/_build/evidence/v2-boundary-checks/runtime-internal"
  @fs.mkdir(evidence, recursive=true, allow_existing=true)
  let directory = evidence +
    "/run-" +
    @fs.readdir(evidence).length().to_string()
  @fs.mkdir(directory, recursive=true)
  let workspace = directory + "/workspace"
  @fs.mkdir(workspace, recursive=true, allow_existing=true)
  @host.copy_tree(root + "/runtime", workspace + "/runtime")
  let outside = workspace + "/outside"
  @fs.mkdir(outside + "/src", recursive=true, allow_existing=true)
  @fs.write_text(
    outside + "/moon.mod",
    "name = \"moonreflect/boundary-outsider\"\nsource = \"src\"\nimport {\n  \"moonreflect/moonreflect@0.1.0\",\n}\n",
  )
  @fs.write_text(
    workspace + "/moon.work",
    "members = [\"./runtime\", \"./outside\"]\n",
  )
  let records : Array[@json.Json] = []
  for
    (family, name, sibling, expression, expected) in [
      ("core", "summary", "registry", "@summary.result_slot(true)", "1"),
      (
        "registry", "transition", "access", "@transition.reserve_node(0, 1)", "1",
      ),
      ("access", "budget", "core", "@budget.charge(0, 1, 1)", "1"),
    ] {
    let package_name = "moonreflect/moonreflect/" + family + "/internal/" + name
    let manifest = "import {\n  \"" + package_name + "\",\n}\n"
    let source = "///|\n/// Return the selected internal kernel result for the boundary control.\npub fn boundary_probe() -> Int { " +
      expression +
      " }\n\n///|\ntest { assert_eq(boundary_probe(), " +
      expected +
      ") }\n"
    let legal = "src/" + family + "/boundary_legal_" + name
    let illegal = "src/" + sibling + "/boundary_illegal_" + name
    for path in [workspace + "/runtime/" + legal] {
      @fs.mkdir(path, recursive=true, allow_existing=true)
      @fs.write_text(path + "/moon.pkg", manifest)
      @fs.write_text(path + "/probe.mbt", source)
    }
    for backend in ["wasm-gc", "js", "native"] {
      for kind in ["family", "public-outside", "sibling", "outside"] {
        if kind == "public-outside" {
          @fs.write_text(
            outside + "/src/moon.pkg",
            "import {\n  \"moonreflect/moonreflect/core\",\n}\n",
          )
          @fs.write_text(
            outside + "/src/probe.mbt",
            "test {\n  let key = @core.TypeKey::new(\"boundary\", \"Control\", 1).unwrap()\n  assert_eq(key.schema_version(), 1)\n}\n",
          )
        }
        if kind == "outside" {
          @fs.write_text(outside + "/src/moon.pkg", manifest)
          @fs.write_text(outside + "/src/probe.mbt", source)
        }
        if kind == "sibling" {
          @fs.mkdir(
            workspace + "/runtime/" + illegal,
            recursive=true,
            allow_existing=true,
          )
          @fs.write_text(
            workspace + "/runtime/" + illegal + "/moon.pkg",
            manifest,
          )
          @fs.write_text(
            workspace + "/runtime/" + illegal + "/probe.mbt",
            source,
          )
        }
        let positive = kind == "family" || kind == "public-outside"
        let cwd = if kind == "outside" || kind == "public-outside" {
          outside
        } else {
          workspace + "/runtime"
        }
        let path = if kind == "family" {
          legal
        } else if kind == "sibling" {
          illegal
        } else {
          "src"
        }
        let argv = [
          "moon",
          if positive {
            "test"
          } else {
            "check"
          },
          path,
          "--target",
          backend,
          "--deny-warn",
        ]
        let result = @host.command(cwd, argv)
        let log = name + "-" + backend + "-" + kind + ".log"
        @fs.write_binary(directory + "/" + log, result.bytes)
        let accepted = if positive {
          result.code == 0 && @host.test_counts(result.output) == (1, true)
        } else {
          result.code != 0 &&
          result.output.contains("due to internal visibility rules") &&
          result.output.contains(package_name)
        }
        records.push(
          @host.json_object([
            ("package", @host.json_string(package_name)),
            ("backend", @host.json_string(backend)),
            ("kind", @host.json_string(kind)),
            ("cwd", @host.json_string(cwd)),
            ("argv", @host.strings_json(argv)),
            ("exit_code", @host.json_int(result.code)),
            ("tests", @host.json_int(@host.test_counts(result.output).0)),
            ("log", @host.json_string(log)),
            ("accepted", @json.Json::boolean(accepted)),
          ]),
        )
        @fs.write_text(
          directory + "/commands.json",
          @json.Json::array(records).stringify() + "\n",
        )
        assert_true(accepted, msg=result.output)
        if kind == "sibling" {
          @fs.remove(workspace + "/runtime/" + illegal, recursive=true)
        }
        if kind == "outside" || kind == "public-outside" {
          @fs.remove(outside + "/src/moon.pkg")
          @fs.remove(outside + "/src/probe.mbt")
        }
      }
    }
  }
  assert_eq(records.length(), 36)
}
