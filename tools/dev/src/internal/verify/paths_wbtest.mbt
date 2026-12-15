///|
test "native generator selection uses the compiler artifact rather than a guessed filename" {
  let directory = @path.Path(@env.current_dir().unwrap_or("."))
    .resolve()
    .to_string()
  for name in ["dev", "dev.exe", "renamed native tool"] {
    let binary = (@path.Path(directory) / @path.Path(name)).to_string()
    let message = @host.json_object([
      ("$message_type", @host.json_string("artifact")),
      ("package", @host.json_string("onenewcode/moonreflect_gen/cmd/main")),
      ("target_backend", @host.json_string("native")),
      ("path", @host.json_string(binary)),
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
      "{\"$message_type\":\"artifact\",\"package\":\"onenewcode/moonreflect_gen/cmd/main\",\"target_backend\":\"native\",\"path\":\"relative\"}",
    ),
    None,
  )
}

///|
async test "toolchain lookup resolves the actual executable without a shell locator" {
  let executable = @host.executable_path("moon").unwrap()
  assert_true(@path.Path(executable).is_absolute())
  assert_true(@fs.can_execute(executable))
  assert_eq(@host.executable_path(executable), Some(executable))
  assert_eq(@host.executable_path("moonreflect-absent-command-dir-gate"), None)
}

///|
async test "domain manifests preserve templates rejection points support and consumers" {
  let root = repository_root(@env.current_dir().unwrap_or("."))
  assert_true(@fs.exists(runtime_root(root) + "/moon.mod"))
  assert_true(@fs.exists(root + "/tests/moon.mod"))
  let entries = negative_entries(root, "snapshot")
  assert_eq(entries.length(), 23 + 7 + 9)
  assert_eq(negative_diagnostics(root, "snapshot").length(), 84 + 21 + 27)
  let mut points = 0
  let mut writes = 0
  let mut calls = 0
  for entry in entries {
    let requirements = @host.get_array(entry, "requirement_ids")
    match @host.get_string(entry, "legacy_group") {
      "m6-w" => {
        writes += 1
        assert_true(requirements.contains(@host.json_string("RF-MUT-01")))
      }
      "m6-c" => {
        calls += 1
        assert_true(requirements.contains(@host.json_string("RF-CALL-01")))
      }
      _ => ()
    }
    for point in @host.get_array(entry, "points") {
      points = points + 1
      for field in ["source", "positive_control"] {
        assert_true(@fs.exists(root + "/" + @host.get_string(point, field)))
      }
    }
    for support in @host.get_array(entry, "support") {
      match support {
        String(path) => assert_true(@fs.exists(root + "/" + path))
        _ => fail("support must be a string")
      }
    }
  }
  assert_eq(writes, 7)
  assert_eq(calls, 9)
  assert_eq(points - writes - calls, 28)
}

///|
async test "required checks find nested packages only within selected member source" {
  let temporary = @fs.tmpdir(prefix="moonreflect-package-selection ")
  for
    relative in [
      "runtime/src/core", "runtime/src/registry", "runtime/src/registry/internal/transition",
      "runtime/src/without-manifest/nested", "runtime/_build/fake", "runtime/src/_build/fake",
      "runtime/.agents/worktrees/fake", "tests/src/foreign", "runtime/src/.hidden/fake",
    ] {
    @fs.mkdir(temporary + "/" + relative, recursive=true, allow_existing=true)
    if !relative.contains("without-manifest") {
      @fs.write_text(temporary + "/" + relative + "/moon.pkg", "")
    }
  }
  @fs.write_text(
    temporary + "/runtime/src/without-manifest/nested/moon.pkg",
    "",
  )
  assert_eq(member_packages(temporary, "runtime"), [
    "src/core", "src/registry", "src/registry/internal/transition", "src/without-manifest/nested",
  ])
  @fs.symlink(
    target=temporary + "/tests/src/foreign",
    temporary + "/runtime/src/linked-package",
  )
  let rejected = try {
    ignore(member_packages(temporary, "runtime"))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
  @fs.remove(temporary, recursive=true)
  let root = repository_root(@env.current_dir().unwrap_or("."))
  let runtime = member_packages(root, "runtime")
  assert_true(runtime.contains("src/core/internal/summary"))
  assert_true(runtime.contains("src/registry/internal/transition"))
  assert_true(runtime.contains("src/access/internal/budget"))
  let generator = member_packages(root, "tools/gen")
  assert_true(generator.contains("src/internal/proof"))
  assert_true(generator.contains("src/cmd/main"))
}

///|
test "relocated candidate evidence rejects stale reports and altered manifests" {
  let paths = [
    "runtime/src/core/moon.pkg", "tests/fixtures/schema/minimal.json", "tools/dev/src/cmd/main/main.mbt",
  ]
  paths.sort()
  let manifest = @json.Json::array(
    paths.map(fn(path) {
      @host.json_object([
        ("path", @host.json_string(path)),
        ("sha256", @host.json_string(@host.sha256(path))),
      ])
    }),
  )
  let digest = @evidence.manifest_digest(manifest).unwrap()
  fn report(revision, candidate, files, state) {
    @host.json_object([
      ("source_revision", @host.json_string(revision)),
      ("contract_revision", @host.json_string("d".repeat(64))),
      ("candidate_sha256", @host.json_string(candidate)),
      ("candidate_manifest", files),
      ("candidate_state", @host.json_string(state)),
    ])
  }
  let reference = report("1".repeat(40), digest, manifest, "committed")
  assert_true(@evidence.report_binding_valid(reference, reference))
  assert_false(
    @evidence.report_binding_valid(
      report("2".repeat(40), digest, manifest, "committed"),
      reference,
    ),
  )
  assert_false(
    @evidence.report_binding_valid(
      report("1".repeat(40), "e".repeat(64), manifest, "committed"),
      reference,
    ),
  )
  assert_false(
    @evidence.report_binding_valid(
      report("1".repeat(40), digest, @json.Json::array([]), "committed"),
      reference,
    ),
  )
  assert_false(
    @evidence.report_binding_valid(
      report("1".repeat(40), digest, manifest, "draft-worktree"),
      reference,
    ),
  )
  for
    path in [
      "moon.work", "runtime/moon.mod", "runtime/src/access/moon.pkg", "tests/fixtures/compile-fail/manifest.json",
      "tools/dev/src/cmd/main/main.mbt",
    ] {
    assert_true(@evidence.bound_path(path))
  }
  assert_false(@evidence.bound_path("docs/delivery/dir-gate.md"))
}
