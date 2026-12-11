///|
test "native generator selection uses the compiler artifact rather than a guessed filename" {
  let directory = @path.Path(@env.current_dir().unwrap_or("."))
    .resolve()
    .to_string()
  for name in ["dev", "dev.exe", "renamed native tool"] {
    let binary = (@path.Path(directory) / @path.Path(name)).to_string()
    let message = json_object([
      ("$message_type", json_string("artifact")),
      ("package", json_string("moonreflect/dev")),
      ("target_backend", json_string("native")),
      ("path", json_string(binary)),
    ]).stringify()
    assert_eq(
      generator_artifact("compiler diagnostic\n" + message),
      Some(binary),
    )
    assert_eq(generator_artifact(message + "\n" + message), None)
    assert_eq(
      generator_artifact(message.replace(old="native", new="wasm-gc")),
      None,
    )
  }
  assert_eq(generator_artifact("not JSON"), None)
  assert_eq(
    generator_artifact(
      "{\"$message_type\":\"artifact\",\"package\":\"moonreflect/dev\",\"target_backend\":\"native\",\"path\":\"relative\"}",
    ),
    None,
  )
}

///|
async test "toolchain lookup resolves the actual executable without a shell locator" {
  let executable = executable_path("moon").unwrap()
  assert_true(@path.Path(executable).is_absolute())
  assert_true(@fs.can_execute(executable))
  assert_eq(executable_path(executable), Some(executable))
  assert_eq(executable_path("moonreflect-absent-command-dir-gate"), None)
}

///|
async test "new layout paths and fixture manifests resolve from the repository" {
  let root = @path.Path(@env.current_dir().unwrap_or(".")).resolve().to_string()
  let root = if @fs.exists(root + "/tests/fixtures") {
    root
  } else {
    (@path.Path(root) / @path.Path("../..")).normalize().to_string()
  }
  assert_true(@fs.exists(runtime_root(root) + "/moon.mod"))
  assert_true(@fs.exists(runtime_source(root) + "/core/moon.pkg"))
  for
    folder in [
      "m1-identity", "m2-metadata", "m2-registry", "m3-value", "m3-value-composite",
      "m3-snapshot",
    ] {
    let rows = @json.parse(
      @fs.read_text(fixture_root(root) + "/" + folder + "/compile-fail.json"),
    )
    match rows {
      Array(entries) =>
        for entry in entries {
          let source = get_string(entry, "source")
          assert_true(source.has_prefix("tests/fixtures/"))
          assert_true(@fs.exists(root + "/" + source))
          for support in get_array(entry, "support") {
            match support {
              String(path) => assert_true(@fs.exists(root + "/" + path))
              _ => fail("support path must be a string")
            }
          }
        }
      _ => fail("fixture manifest must be an array")
    }
  }
}

///|
test "diagnostic paths retain relative provenance with native separators" {
  let cwd = @path.Path(@env.current_dir().unwrap_or(".")).resolve()
  assert_eq(
    diagnostic_source((cwd / @path.Path("first/schema.json")).to_string()),
    "first/schema.json",
  )
  assert_eq(
    diagnostic_source((cwd / @path.Path("second/schema.json")).to_string()),
    "second/schema.json",
  )
  assert_eq(
    diagnostic_source(
      (cwd / @path.Path("first/../second/schema.json")).to_string(),
    ),
    "second/schema.json",
  )
  assert_eq(diagnostic_source(cwd.to_string()), ".")
}

///|
test "output normalization removes nonroot trailing native separators" {
  let root = @path.Path(@env.current_dir().unwrap_or(".")).resolve().to_string()
  for path in ["generated", root + "/generated", root + "/first/../generated"] {
    let expected = normalize_output_path(path)
    assert_eq(normalize_output_path(path + "/"), expected)
    assert_eq(normalize_output_path(path + @path.sep.to_string()), expected)
    assert_eq(
      normalize_output_path(path + @path.sep.to_string().repeat(2)),
      expected,
    )
  }
  let mut path = @path.Path(root)
  while path != path.dirname() {
    path = path.dirname()
  }
  assert_eq(normalize_output_path(path.to_string()), path.to_string())
}

///|
test "relocated candidate evidence rejects stale reports and altered manifests" {
  let paths = [
    "runtime/src/core/moon.pkg", "tests/fixtures/m4-schema/minimal.json", "tools/moonreflect-dev/src/main.mbt",
  ]
  paths.sort()
  let manifest = @json.Json::array(
    paths.map(fn(path) {
      json_object([
        ("path", json_string(path)),
        ("sha256", json_string(sha256(path))),
      ])
    }),
  )
  let digest = manifest_digest(manifest).unwrap()
  fn report(revision, candidate, files, state) {
    json_object([
      ("source_revision", json_string(revision)),
      ("contract_revision", json_string("d".repeat(64))),
      ("candidate_sha256", json_string(candidate)),
      ("candidate_manifest", files),
      ("candidate_state", json_string(state)),
    ])
  }
  let reference = report("1".repeat(40), digest, manifest, "committed")
  assert_true(report_binding_valid(reference, reference))
  assert_false(
    report_binding_valid(
      report("2".repeat(40), digest, manifest, "committed"),
      reference,
    ),
  )
  assert_false(
    report_binding_valid(
      report("1".repeat(40), "e".repeat(64), manifest, "committed"),
      reference,
    ),
  )
  assert_false(
    report_binding_valid(
      report("1".repeat(40), digest, @json.Json::array([]), "committed"),
      reference,
    ),
  )
  assert_false(
    report_binding_valid(
      report("1".repeat(40), digest, manifest, "draft-worktree"),
      reference,
    ),
  )
  for
    path in [
      "moon.work", "runtime/moon.mod", "runtime/src/access/moon.pkg", "tests/fixtures/m1-identity/compile-fail.json",
      "tools/moonreflect-dev/src/main.mbt",
    ] {
    assert_true(bound_path(path))
  }
  assert_false(bound_path("docs/delivery/dir-gate.md"))
}
