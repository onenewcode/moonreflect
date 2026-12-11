///|
async fn test_fixture(name : String) -> String {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = if @fs.exists(cwd + "/tools/gen/moon.mod") {
    cwd + "/tools/gen"
  } else {
    cwd
  }
  let file = name.split("/").last().unwrap().to_owned()
  root + "/src/internal/output/testdata/" + file
}

///|
fn fixture_schema() -> String {
  "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
}

///|
fn resolved_fixture() -> @schema.ResolvedSchema {
  @schema.resolve_schema(
    @schema.merge_schemas([@schema.parse_schema(fixture_schema()).unwrap()]).unwrap(),
  ).unwrap()
}

///|
fn[T] require_code(
  result : Result[T, @schema.SchemaError],
  code : String,
) -> @schema.SchemaError raise {
  match result {
    Err(err) => {
      assert_eq(err.code, code)
      err
    }
    Ok(_) => fail("expected error " + code)
  }
}

///|
async test "8MiB streamed schema budget is inclusive over files and UTF8 bytes" {
  let dir = @fs.tmpdir(prefix="moonreflect-input-test-")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/exact.json"
  let base = fixture_schema()
  @fs.write_text(
    path,
    " ".repeat(@schema.MAX_INPUT_BYTES - base.length()) + base,
  )
  let exact = load_schemas([path]).unwrap()
  assert_eq(exact.roots.length(), 1)
  @fs.write_text(
    path,
    " " + " ".repeat(@schema.MAX_INPUT_BYTES - base.length()) + base,
  )
  let err = require_code(load_schemas([path]), "LimitExceeded")
  assert_eq(err.path, "")
  assert_eq(err.source, @host.diagnostic_source(path))
  let second = dir + "/second.json"
  @fs.write_text(
    path,
    " ".repeat(@schema.MAX_INPUT_BYTES - base.length() * 2) + base,
  )
  @fs.write_text(second, base)
  assert_eq(load_schemas([path, second]).unwrap().roots.length(), 2)
  @fs.write_text(second, base + " ")
  assert_eq(
    require_code(load_schemas([path, second]), "LimitExceeded").source,
    @host.diagnostic_source(second),
  )
  @fs.write_binary(path, b"\xff")
  assert_eq(
    require_code(load_schemas([path]), "InvalidSchema").source,
    @host.diagnostic_source(path),
  )
  let unicode = base +
    " ".repeat(@schema.MAX_INPUT_BYTES - base.length() - 2) +
    "你"
  @fs.write_text(path, unicode)
  assert_eq(require_code(load_schemas([path]), "LimitExceeded").path, "")
}

///|
async test "multiple inputs preserve local origins for root declaration expansion and duplicates" {
  let dir = @fs.tmpdir(prefix="moonreflect-origin-test-")
  defer @fs.remove(dir, recursive=true)
  let first = dir + "/first.json"
  let second = dir + "/second.json"
  @fs.write_text(first, fixture_schema())
  @fs.write_text(
    second,
    fixture_schema().replace(
      old="{\"builtin\":\"Int\"}",
      new="{\"named\":{\"namespace\":\"example.model\",\"name\":\"Missing\",\"schema_version\":1}}",
    ),
  )
  let err = require_code(load_schemas([first, second]), "UnresolvedType")
  assert_eq(err.source, @host.diagnostic_source(second))
  assert_eq(err.path, "roots[0]")
  let holder = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Holder\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"missing\",\"type\":{\"named\":{\"namespace\":\"example.model\",\"name\":\"Missing\",\"schema_version\":1}}}]}],\"roots\":[]}"
  @fs.write_text(second, holder)
  let err = require_code(load_schemas([first, second]), "UnresolvedType")
  assert_eq(err.source, @host.diagnostic_source(second))
  assert_eq(err.path, "declarations[0].fields[0].type")
  let infinite = @fs.read_text(test_fixture("m4-schema/infinite.json"))
  @fs.write_text(second, infinite)
  let err = require_code(load_schemas([first, second]), "LimitExceeded")
  assert_eq(err.source, @host.diagnostic_source(second))
  assert_true(err.path.has_prefix("declarations[0]."))
  assert_true(err.to_string().length() < 500)
  @fs.write_text(second, holder.replace(old="Missing", new="Holder"))
  let err = require_code(
    load_schemas([first, second, second]),
    "DescriptorConflict",
  )
  assert_eq(err.source, @host.diagnostic_source(second))
}

///|
async test "complete output check preserves bytes mtime and user files while detecting drift" {
  let dir = @fs.tmpdir(prefix="moonreflect-output-test-")
  defer @fs.remove(dir, recursive=true)
  let out = dir + "/generated"
  let schema = resolved_fixture()
  @output.write_output(out, schema).unwrap()
  assert_eq(@output.check_output(out, schema).unwrap(), [])
  let original = @fs.read_binary(out + "/types.generated.mbt")
  let before = @fs.mtime(out + "/types.generated.mbt")
  assert_eq(@output.check_output(out, schema).unwrap(), [])
  assert_eq(@fs.mtime(out + "/types.generated.mbt"), before)
  @fs.write_text(out + "/notes.txt", "keep")
  @fs.mkdir(out + "/nested")
  @fs.write_text(out + "/nested/keep.txt", "nested")
  @fs.write_text(out + "/business.generated.mbt", "business")
  assert_eq(@output.check_output(out, schema).unwrap(), [])
  @fs.write_binary(out + "/types.generated.mbt", b"\xff")
  assert_eq(@output.check_output(out, schema).unwrap(), ["types.generated.mbt"])
  assert_eq(@fs.read_binary(out + "/types.generated.mbt"), b"\xff")
  @output.write_output(out, schema).unwrap()
  assert_eq(@fs.read_binary(out + "/types.generated.mbt"), original)
  assert_eq(@fs.read_text(out + "/notes.txt"), "keep")
  assert_eq(@fs.read_text(out + "/nested/keep.txt"), "nested")
  assert_eq(@fs.read_text(out + "/business.generated.mbt"), "business")
  @fs.remove(out + "/types.generated.mbt")
  assert_eq(@output.check_output(out, schema).unwrap(), ["types.generated.mbt"])
}

///|
async test "manifest ownership rejects invalid metadata and protects unowned collisions" {
  let dir = @fs.tmpdir(prefix="moonreflect-ownership-test-")
  defer @fs.remove(dir, recursive=true)
  let out = dir + "/generated"
  let schema = resolved_fixture()
  @output.write_output(out, schema).unwrap()
  let original = @fs.read_binary(out + "/types.generated.mbt")
  for
    invalid in [
      "[]", "{}", "{\"files\":\"types.generated.mbt\"}", "{\"files\":[1]}", "{\"files\":[\"../outside.mbt\"]}",
      "{\"files\":[\"/outside.mbt\"]}", "{\"files\":[\"nested/file.mbt\"]}", "{\"files\":[\"..\"]}",
      "{\"files\":[\"types.generated.mbt\",\"types.generated.mbt\"]}", "{\"files\":[],\"generator\":\"moonreflect-gen\"}",
      "{\"files\":[],\"file_digests\":{\"extra\":\"bad\"}}",
    ] {
    @fs.write_text(out + "/moonreflect-manifest.json", invalid)
    let before = @fs.read_binary(out + "/moonreflect-manifest.json")
    ignore(require_code(@output.check_output(out, schema), "InvalidSchema"))
    ignore(require_code(@output.write_output(out, schema), "InvalidSchema"))
    assert_eq(@fs.read_binary(out + "/moonreflect-manifest.json"), before)
    assert_eq(@fs.read_binary(out + "/types.generated.mbt"), original)
  }
  @fs.remove(out, recursive=true)
  @fs.mkdir(out)
  @fs.write_text(out + "/moon.pkg", "business")
  ignore(require_code(@output.write_output(out, schema), "InvalidSchema"))
  assert_eq(@fs.read_text(out + "/moon.pkg"), "business")
  @fs.remove(out + "/moon.pkg")
  @fs.write_text(out + "/old.generated.mbt", "old")
  @fs.write_text(out + "/notes.txt", "keep")
  @fs.write_text(
    out + "/moonreflect-manifest.json",
    "{\"files\":[\"old.generated.mbt\"]}",
  )
  assert_true(
    @output.check_output(out, schema).unwrap().contains("old.generated.mbt"),
  )
  @output.write_output(out, schema).unwrap()
  assert_false(@fs.exists(out + "/old.generated.mbt"))
  assert_eq(@fs.read_text(out + "/notes.txt"), "keep")
}

///|
async test "symlink and nonregular output entries are rejected without following links" {
  let dir = @fs.tmpdir(prefix="moonreflect-symlink-test-")
  defer @fs.remove(dir, recursive=true)
  let out = dir + "/generated"
  let schema = resolved_fixture()
  @output.write_output(out, schema).unwrap()
  @fs.write_text(dir + "/outside.mbt", "protected")
  for name in ["types.generated.mbt", "moonreflect-manifest.json"] {
    let saved = @fs.read_binary(out + "/" + name)
    @fs.remove(out + "/" + name)
    for target in [dir + "/outside.mbt", dir + "/absent"] {
      @fs.symlink(target~, out + "/" + name)
      ignore(require_code(@output.check_output(out, schema), "InvalidSchema"))
      ignore(require_code(@output.write_output(out, schema), "InvalidSchema"))
      assert_eq(
        @fs.kind(out + "/" + name, follow_symlink=false),
        @fs.FileKind::SymLink,
      )
      assert_eq(@fs.read_text(dir + "/outside.mbt"), "protected")
      @fs.remove(out + "/" + name)
    }
    @fs.write_binary(out + "/" + name, saved)
  }
  @fs.symlink(target=out, dir + "/directory-link")
  ignore(
    require_code(
      @output.check_output(dir + "/directory-link", schema),
      "InvalidSchema",
    ),
  )
  @fs.symlink(target=dir + "/absent", dir + "/dangling")
  ignore(
    require_code(
      @output.write_output(dir + "/dangling", schema),
      "InvalidSchema",
    ),
  )
  @fs.symlink(target=dir + "/outside.mbt", out + "/business-link")
  ignore(require_code(@output.write_output(out, schema), "InvalidSchema"))
  assert_eq(
    @fs.kind(out + "/business-link", follow_symlink=false),
    @fs.FileKind::SymLink,
  )
  assert_eq(@fs.read_text(dir + "/outside.mbt"), "protected")
}

///|
async test "output transactions cover injected preparation swap rollback and cleanup failures" {
  let dir = @fs.tmpdir(prefix="moonreflect-fault-test-")
  defer @fs.remove(dir, recursive=true)
  let out = dir + "/generated"
  let schema = resolved_fixture()
  let replacement = load_schemas([test_fixture("m4-schema/enum.json")]).unwrap()
  @output.write_output(out, schema).unwrap()
  @fs.write_text(out + "/notes.txt", "original")
  for stage in ["create", "write", "formatter", "backup", "replace"] {
    for output_path in [out, out + @path.sep.to_string()] {
      for fault_path in [out, out + @path.sep.to_string()] {
        @env.set_env_var("MOONREFLECT_GEN_FAULT_PATH", fault_path)
        @env.set_env_var("MOONREFLECT_GEN_FAULT", stage)
        let result = @output.write_output(output_path, replacement)
        @env.unset_env_var("MOONREFLECT_GEN_FAULT")
        @env.unset_env_var("MOONREFLECT_GEN_FAULT_PATH")
        ignore(require_code(result, "InvalidSchema"))
        assert_eq(@fs.read_text(out + "/notes.txt"), "original")
        assert_eq(@output.check_output(out, schema).unwrap(), [])
        assert_eq(@fs.readdir(dir, include_hidden=true), ["generated"])
      }
    }
  }
  @env.set_env_var("MOONREFLECT_GEN_FAULT_PATH", out)
  @env.set_env_var("MOONREFLECT_GEN_FAULT", "replace,rollback")
  let result = @output.write_output(out, replacement)
  @env.unset_env_var("MOONREFLECT_GEN_FAULT")
  @env.unset_env_var("MOONREFLECT_GEN_FAULT_PATH")
  let err = require_code(result, "InvalidSchema")
  assert_false(@fs.exists(out))
  let backups = @fs.readdir(dir, include_hidden=true)
  assert_eq(backups.length(), 1)
  assert_true(backups[0].has_suffix("-backup"))
  assert_true(err.to_string().contains(backups[0]))
  assert_eq(@fs.read_text(dir + "/" + backups[0] + "/notes.txt"), "original")
  assert_eq(@output.check_output(dir + "/" + backups[0], schema).unwrap(), [])
  @fs.rename(dir + "/" + backups[0], out)
  @env.set_env_var("MOONREFLECT_GEN_FAULT_PATH", out)
  @env.set_env_var("MOONREFLECT_GEN_FAULT", "cleanup")
  let result = @output.write_output(out, replacement)
  @env.unset_env_var("MOONREFLECT_GEN_FAULT")
  @env.unset_env_var("MOONREFLECT_GEN_FAULT_PATH")
  ignore(require_code(result, "InvalidSchema"))
  assert_eq(@fs.read_text(out + "/notes.txt"), "original")
  assert_eq(@output.check_output(out, replacement).unwrap(), [])
  let entries = @fs.readdir(dir, include_hidden=true)
  assert_eq(entries.length(), 2)
  let retained = entries.filter(fn(name) { name.has_suffix("-backup") })
  assert_eq(retained.length(), 1)
  assert_eq(@output.check_output(dir + "/" + retained[0], schema).unwrap(), [])
}

///|
async test "versioned manifest accepts legacy full headers and validates optional hashes" {
  let dir = @fs.tmpdir(prefix="moonreflect-version-test-")
  defer @fs.remove(dir, recursive=true)
  let out = dir + "/generated"
  let schema = resolved_fixture()
  @output.write_output(out, schema).unwrap()
  let manifest = @fs.read_text(out + "/moonreflect-manifest.json")
  let legacy = manifest
    .replace(old="moonreflect-gen-mbt", new="moonreflect-gen")
    .replace(old="native-1", new="m4-codegen-checkpoint")
  @fs.write_text(out + "/moonreflect-manifest.json", legacy)
  assert_eq(@output.check_output(out, schema).unwrap(), [
    "moonreflect-manifest.json",
  ])
  @output.write_output(out, schema).unwrap()
  assert_eq(@fs.read_text(out + "/moonreflect-manifest.json"), manifest)
  for
    bad in [
      manifest.replace(old="native-1", new="unknown"),
      manifest.replace(old="\"format_version\":1", new="\"format_version\":2"),
      manifest.replace(
        old="\"schema_digest\":\"",
        new="\"schema_digest\":\"BAD",
      ),
      manifest.replace(
        old="\"file_digests\":{",
        new="\"file_digests\":{\"extra.mbt\":\"bad\",",
      ),
    ] {
    @fs.write_text(out + "/moonreflect-manifest.json", bad)
    ignore(require_code(@output.check_output(out, schema), "InvalidSchema"))
    ignore(require_code(@output.write_output(out, schema), "InvalidSchema"))
    assert_eq(@fs.read_text(out + "/moonreflect-manifest.json"), bad)
  }
}

///|
async test "schema fixture semantics and all local JSON errors keep provenance" {
  let minimal = load_schemas([test_fixture("m4-schema/minimal.json")]).unwrap()
  assert_eq(minimal.declarations.length(), 2)
  assert_eq(minimal.roots.length(), 2)
  assert_eq(minimal.instances.length(), 2)
  let normalized = @schema.canonical_ir_text(minimal)
  assert_true(normalized.contains("\"reflect\":false"))
  assert_true(normalized.contains("\"reflect\":true"))
  let enum_schema = load_schemas([test_fixture("m4-schema/enum.json")]).unwrap()
  assert_eq(enum_schema.declarations[0].cases.length(), 4)
  assert_false(enum_schema.declarations[0].cases[3].reflect)
  match enum_schema.declarations[0].cases[2].payload {
    Named(fields) => assert_true(fields[0].reflect)
    _ => fail("expected named payload")
  }
  let recursive = load_schemas([test_fixture("m4-schema/recursive.json")]).unwrap()
  assert_eq(recursive.instances.length(), 1)
  assert_eq(recursive.instances[0].fields[1].type_ref.tag, "Option")
  assert_eq(recursive.instances[0].fields[1].type_ref.args[0].form, "named")
  let dir = @fs.tmpdir(prefix="moonreflect-json-origin-")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/input.json"
  for
    invalid in [
      "{\"format_version\":1,\"format_version\":1}",
      "{\"value\":NaN}",
      "{",
      "[".repeat(2000) + "0" + "]".repeat(2000),
    ] {
    @fs.write_text(path, invalid)
    let result = load_schemas([path])
    match result {
      Err(err) => {
        assert_eq(err.source, @host.diagnostic_source(path))
        assert_false(err.source.has_prefix("/"))
        assert_eq(
          err.to_string(),
          err.code +
          " in " +
          err.source +
          " at " +
          err.path +
          ": " +
          err.message,
        )
        assert_false(err.to_string().contains(" in " + dir))
      }
      Ok(_) => fail("invalid JSON")
    }
  }
}

///|
async test "IR writing creates missing parents and output accepts a trailing slash" {
  let dir = @fs.tmpdir(prefix="moonreflect-path-regression-")
  defer @fs.remove(dir, recursive=true)
  let schema = resolved_fixture()
  let ir = dir + "/new/deep/ir.json"
  @output.write_ir(ir, schema).unwrap()
  assert_eq(@fs.read_text(ir), @schema.canonical_ir_text(schema) + "\n")
  @fs.write_text(ir, "stale")
  @output.write_ir(ir, schema).unwrap()
  assert_eq(@fs.read_text(ir), @schema.canonical_ir_text(schema) + "\n")
  assert_eq(@fs.readdir(dir + "/new/deep", include_hidden=true), ["ir.json"])
  let out = dir + "/generated/"
  @output.write_output(out, schema).unwrap()
  assert_eq(@output.check_output(out, schema).unwrap(), [])
  @output.write_output(out, schema).unwrap()
  assert_eq(@output.check_output(dir + "/generated", schema).unwrap(), [])
}
