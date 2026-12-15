///|
fn generator_command(
  report : @evidence.Report,
  args : Array[String],
) -> Array[String] {
  let binary = @host.get_string(
    @host.json_object([
      ("generator_executable", report.extra("generator_executable")),
    ]),
    "generator_executable",
  )
  [binary] + args
}

///|
fn generator_artifact(output : String) -> String? {
  let mut artifact : String? = None
  for line in output.split("\n") {
    let value = @json.parse(line.to_owned()) catch { _ => @json.null }
    if @host.get_string(value, "$message_type") == "artifact" &&
      @host.get_string(value, "package") ==
      "onenewcode/moonreflect_gen/cmd/main" &&
      @host.get_string(value, "target_backend") == "native" {
      let path = @host.get_string(value, "path")
      if artifact is Some(_) || !@path.Path(path).is_absolute() {
        return None
      }
      artifact = Some(path)
    }
  }
  artifact
}

///|
async fn ensure_generator(report : @evidence.Report) -> Unit {
  let built = report.run(
    "build-native-generator",
    [
      "moon", "-C", "tools/gen", "build", "src/cmd/main", "--target", "native", "--release",
      "--deny-warn", "--output-json",
    ],
    cwd=report.root(),
  )
  let artifact = generator_artifact(built.output)
  let mut valid = built.code == 0
  match artifact {
    Some(path) => {
      valid = valid && (@fs.can_execute(path) catch { _ => false })
      let digest = @host.sha256_hex(@fs.read_binary(path)) catch { _ => "" }
      valid = valid && @host.hex_digest(digest, 64)
      report.set_extra("generator_executable", @host.json_string(path))
      report.set_extra("generator_artifact_sha256", @host.json_string(digest))
    }
    None => valid = false
  }
  report.compare(
    "generator-artifact-bound", valid, "unique native compiler artifact and exact bytes bound to this source candidate",
  )
}

///|
async fn run_generator(
  report : @evidence.Report,
  id : String,
  args : Array[String],
  expected~ : Int32 = 0,
  contains~ : String = "",
) -> Unit {
  ignore(report.run(id, generator_command(report, args), expected~, contains~))
}

///|
async fn schema_suite(report : @evidence.Report) -> Unit {
  ensure_generator(report)
  let packages = member_packages(report.root(), "tools/gen")
  ignore(
    report.run(
      "unit-tests",
      ["moon", "-C", "tools/gen", "test"] +
      packages +
      ["--target", "native", "--deny-warn"],
      tests=true,
    ),
  )
  let fixtures = fixture_root(report.root())
  for name in ["minimal", "recursive", "enum", "generic-enum", "builtin"] {
    run_generator(
      report,
      "validate-" + name,
      ["--schema", fixtures + "/schema/" + name + ".json", "--validate"],
      contains="schema: PASS",
    )
  }
  for
    item in [
      ("invalid-unresolved", "UnresolvedType"),
      ("invalid-duplicate-key", "duplicate"),
      ("infinite", "LimitExceeded"),
    ] {
    run_generator(
      report,
      "reject-" + item.0,
      ["--schema", fixtures + "/schema/" + item.0 + ".json", "--validate"],
      expected=2,
      contains=item.1,
    )
  }
  let temporary = @fs.tmpdir(prefix="moonreflect-schema ")
  let first = temporary + "/first.json"
  let second = temporary + "/second.json"
  for item in [("emit-ir-first", first), ("emit-ir-second", second)] {
    run_generator(report, item.0, [
      "--schema",
      fixtures + "/schema/minimal.json",
      "--emit-ir",
      item.1,
    ])
  }
  let equal = @fs.exists(first) &&
    @fs.exists(second) &&
    @fs.read_binary(first) == @fs.read_binary(second)
  report.compare(
    "deterministic-ir", equal, "two canonical IR files have identical complete bytes",
  )
  @fs.remove(temporary, recursive=true)
}

///|
async fn generated_workspace(
  report : @evidence.Report,
  temporary : String,
) -> Unit {
  isolated_runtime(report.root(), temporary, ["core", "registry", "access"])
  let fixtures = fixture_root(report.root())
  for
    item in [
      ("minimal", "generated_minimal"),
      ("enum", "generated_enum"),
      ("generic-enum", "generated_generic"),
      ("recursive", "generated_recursive"),
      ("builtin", "generated_builtin"),
    ] {
    run_generator(report, "generate-" + item.0, [
      "--schema",
      fixtures + "/schema/" + item.0 + ".json",
      "--out",
      temporary + "/" + item.1,
    ])
  }
  for
    item in [
      ("minimal", "generated_minimal", "minimal_test"),
      ("enum", "generated_enum", "enum_test"),
      ("generic-enum", "generated_generic", "generic_enum_test"),
      ("recursive", "generated_recursive", "recursive_test"),
      ("builtin", "generated_builtin", "builtin_test"),
    ] {
    let fixture = item.0
    let generated_pkg = item.1
    let test_file = item.2
    let directory = temporary + "/consumer_" + fixture
    @fs.mkdir(directory, recursive=true, allow_existing=true)
    @host.copy_tree(fixtures + "/generator/consumer", directory, templates=true)
    @fs.write_text(
      directory + "/moon.pkg",
      "import {\n  \"onenewcode/moonreflect/core\",\n  \"onenewcode/moonreflect/registry\",\n  \"onenewcode/moonreflect/access\",\n  \"onenewcode/moonreflect/" +
      generated_pkg +
      "\",\n} for \"test\"\n",
    )
    // Keep only this fixture's behavior test plus the shared helper.
    for name in @fs.readdir(directory) {
      if name.has_suffix("_test.mbt") &&
        name != test_file + ".mbt" &&
        name != "support_test.mbt" {
        @fs.remove(directory + "/" + name)
      }
      if name.has_suffix(".json") || name == "moon.pkg.txt" {
        @fs.remove(directory + "/" + name)
      }
    }
  }
}

///|
async fn generated_matrix(
  report : @evidence.Report,
  directory : String,
  fixture : String,
  prefix~ : String = "",
  path~ : String = "",
) -> Unit {
  let target = if path == "" { "consumer_" + fixture } else { path }
  for backend in ["wasm-gc", "js", "native"] {
    for mode in ["check", "test-debug", "test-release", "build-release"] {
      let verb = if mode.has_prefix("test") {
        "test"
      } else if mode == "check" {
        "check"
      } else {
        "build"
      }
      let args = ["moon", verb, target]
      args.append(["--target", backend, "--deny-warn"])
      if mode.has_suffix("release") {
        args.push("--release")
      }
      ignore(
        report.run(
          prefix + backend + "-" + mode,
          args,
          cwd=directory,
          backend~,
          mode~,
          tests=verb == "test",
        ),
      )
    }
  }
}

///|
async fn generator_suite(report : @evidence.Report) -> Unit {
  toolchain_suite(report)
  ensure_generator(report)
  let packages = member_packages(report.root(), "tools/gen")
  ignore(
    report.run(
      "unit-tests",
      ["moon", "-C", "tools/gen", "test"] +
      packages +
      ["--target", "native", "--deny-warn"],
      tests=true,
    ),
  )
  let temporary = @fs.tmpdir(prefix="moonreflect-generator ")
  generated_workspace(report, temporary)
  ignore(
    report.run(
      "format-generated",
      [
        "moon", "fmt", "--check", "generated_minimal", "generated_enum", "generated_generic",
        "generated_recursive", "generated_builtin",
      ],
      cwd=temporary,
    ),
  )
  for fixture in ["minimal", "enum", "generic-enum", "recursive", "builtin"] {
    generated_matrix(report, temporary, fixture, prefix=fixture + "-")
  }
  let generated = temporary + "/generated_minimal"
  let fixtures = fixture_root(report.root())
  let schema = fixtures + "/schema/minimal.json"
  @fs.write_text(generated + "/notes.txt", "keep\n")
  @fs.write_text(generated + "/stale.generated.mbt", "stale\n")
  @fs.write_text(generated + "/business.generated.mbt", "business\n")
  @fs.write_text(
    generated + "/moonreflect-manifest.json",
    @host.json_object([
      (
        "files",
        @host.strings_json([
          "moon.pkg", "types.generated.mbt", "reflect.generated.mbt", "stale.generated.mbt",
        ]),
      ),
    ]).stringify(),
  )
  run_generator(report, "transaction-regenerate", [
    "--schema", schema, "--out", generated,
  ])
  report.compare(
    "transaction-preserve-user-file",
    @fs.read_text(generated + "/notes.txt") == "keep\n" &&
    @fs.read_text(generated + "/business.generated.mbt") == "business\n" &&
    !@fs.exists(generated + "/stale.generated.mbt"),
    "regeneration removes only legal stale owned file and preserves both unrelated files",
  )
  let check = ["--schema", schema, "--out", generated, "--check"]
  run_generator(report, "check-clean", check)
  let reflect = generated + "/reflect.generated.mbt"
  let contents = @fs.read_text(reflect)
  @fs.write_text(reflect, contents + "// drift\n")
  run_generator(report, "check-drift-content", check, expected=1)
  report.compare(
    "check-does-not-repair",
    @fs.read_text(reflect) == contents + "// drift\n",
    "check leaves drift bytes unchanged",
  )
  @fs.write_text(reflect, contents)
  let pkg = generated + "/moon.pkg"
  let pkg_contents = @fs.read_text(pkg)
  @fs.remove(pkg)
  run_generator(report, "check-drift-missing", check, expected=1)
  report.compare(
    "check-does-not-create",
    !@fs.exists(pkg),
    "check does not create missing owned file",
  )
  @fs.write_text(pkg, pkg_contents)
  @fs.write_text(generated + "/extra.generated.mbt", "// extra\n")
  run_generator(report, "check-unowned-extra", check)
  report.compare(
    "check-preserves-unowned-extra",
    @fs.exists(generated + "/extra.generated.mbt"),
    "unowned extra file preserved",
  )
  let first = temporary + "/deterministic-a"
  let second = temporary + "/deterministic-b"
  run_generator(report, "deterministic-first", [
    "--schema",
    fixtures + "/schema/enum.json",
    "--out",
    first,
  ])
  run_generator(report, "deterministic-second", [
    "--schema",
    fixtures + "/schema/enum.json",
    "--out",
    second,
  ])
  let mut deterministic = @fs.exists(first) && @fs.exists(second)
  if deterministic {
    let a = @fs.readdir(first, sort=true)
    let b = @fs.readdir(second, sort=true)
    deterministic = a == b
    for name in a {
      deterministic = deterministic &&
        @fs.read_binary(first + "/" + name) ==
        @fs.read_binary(second + "/" + name)
    }
  }
  report.compare(
    "deterministic-generation", deterministic, "all generated directory names and file bytes equal",
  )
  check_root_normalization(report, temporary)
  @fs.remove(temporary, recursive=true)
}
