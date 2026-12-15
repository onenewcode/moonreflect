///|
/// Filename of generated source types, owned only when listed in a valid manifest.
pub const GENERATED_TYPES_FILE : String = "types.generated.mbt"

///|
/// Filename of generated descriptors and typed snapshot adapters.
pub const GENERATED_REFLECT_FILE : String = "reflect.generated.mbt"

///|
/// Filename of the generator ownership and content manifest.
pub const GENERATED_MANIFEST_FILE : String = "moonreflect-manifest.json"

///|
/// Filename of the generated package configuration, subject to ownership checks.
pub const GENERATED_PKG_FILE : String = "moon.pkg"

///|
priv suberror OutputFailure {
  OutputFailure(@schema.SchemaError)
}

///|
fn output_error(message : String) -> @schema.SchemaError {
  @schema.error("InvalidSchema", "output", message)
}

///|
async fn kind_optional(path : String) -> @host.EntryKind? {
  try @host.kind(path) catch {
    _ => None
  } noraise {
    kind => Some(kind)
  }
}

///|
async fn ensure_file(path : String) -> Result[Bool, @schema.SchemaError] {
  match kind_optional(path) {
    None => Ok(false)
    Some(Regular) => Ok(true)
    Some(_) =>
      Err(
        output_error(
          "output entry must be a regular file: " + @host.basename(path),
        ),
      )
  }
}

///|
async fn ensure_directory(path : String) -> Result[Bool, @schema.SchemaError] {
  match kind_optional(path) {
    None => Ok(false)
    Some(Directory) => Ok(true)
    Some(_) =>
      Err(
        output_error(
          "output path must be a directory, not a symlink or special file",
        ),
      )
  }
}

///|
fn valid_owned_name(name : String) -> Bool {
  if !@validate.valid_owned_name_header(
      name.length(),
      name == ".",
      name == "..",
      name == GENERATED_MANIFEST_FILE,
    ) {
    return false
  }
  let mut ok = true
  for ch in name {
    ok = @validate.step_owned_name(ok, ch.to_int())
    if !ok {
      return false
    }
  }
  ok
}

///|
fn valid_hex_digest(text : String) -> Bool {
  let len = text.length()
  if !@validate.valid_hex_digest_length(len) {
    return false
  }
  let mut ok = true
  for ch in text {
    ok = @validate.step_hex_digest(ok, ch.to_int())
    if !ok {
      return false
    }
  }
  @validate.finish_hex_digest(len, ok)
}

///|
async fn owned_files(
  out_dir : String,
) -> Result[Array[String], @schema.SchemaError] {
  let manifest = out_dir + "/" + GENERATED_MANIFEST_FILE
  let exists = match ensure_file(manifest) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if !exists {
    return Ok([])
  }
  let text = @host.read_text(manifest) catch {
    _ => return Err(output_error("cannot read output manifest"))
  }
  let json = @json.parse(
    text,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    _ => return Err(output_error("invalid output manifest JSON"))
  }
  let fields = match json {
    Object(fields) => fields
    _ => return Err(output_error("output manifest must be an object"))
  }
  let raw = match fields.get("files") {
    Some(Array(items)) => items
    _ => return Err(output_error("output manifest must contain a files array"))
  }
  let names : Array[String] = []
  for item in raw {
    let name = match item {
      String(name) => name
      _ => return Err(output_error("invalid manifest owned filename"))
    }
    if !valid_owned_name(name) || names.contains(name) {
      return Err(output_error("invalid or duplicate manifest owned filename"))
    }
    names.push(name)
  }
  let header_keys = ["generator", "version", "format_version", "schema_digest"]
  let supplied = header_keys.filter(fn(k) { fields.contains(k) }).length()
  if supplied != 0 {
    if supplied != 4 {
      return Err(output_error("incomplete output manifest header"))
    }
    let generator = match fields.get("generator") {
      Some(String(s)) => s
      _ => return Err(output_error("invalid manifest generator"))
    }
    let version = match fields.get("version") {
      Some(String(s)) => s
      _ => return Err(output_error("invalid manifest generator version"))
    }
    if !((generator == "moonreflect-gen" && version == "m4-codegen-checkpoint") ||
      (
        generator == @codegen.GENERATOR_NAME &&
        version == @codegen.GENERATOR_VERSION
      )) {
      return Err(output_error("unsupported manifest generator version"))
    }
    match fields.get("format_version") {
      Some(Number(1.0, repr~)) =>
        if repr != None && repr != Some("1") {
          return Err(output_error("invalid manifest format version"))
        }
      _ => return Err(output_error("unsupported manifest format version"))
    }
    match fields.get("schema_digest") {
      Some(String(s)) =>
        if !valid_hex_digest(s) {
          return Err(output_error("invalid manifest schema digest"))
        }
      _ => return Err(output_error("invalid manifest schema digest"))
    }
  }
  for name in names {
    match ensure_file(out_dir + "/" + name) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  // Optional file digests validate ownership metadata. Content drift remains drift,
  // so edited generated files can still be diagnosed or regenerated.
  match fields.get("file_digests") {
    None => ()
    Some(Object(digests)) => {
      if digests.length() != names.length() {
        return Err(
          output_error("manifest digest keys must exactly cover owned files"),
        )
      }
      for name in names {
        match digests.get(name) {
          Some(String(s)) =>
            if !valid_hex_digest(s) {
              return Err(output_error("invalid manifest file digest"))
            }
          _ => return Err(output_error("invalid manifest file digest"))
        }
      }
    }
    Some(_) => return Err(output_error("invalid manifest file digests"))
  }
  Ok(names)
}

///|
fn output_fault(stage : String, target : String) -> Bool {
  let fault_path = @host.get_env_var("MOONREFLECT_GEN_FAULT_PATH").unwrap_or("")
  if fault_path != "" &&
    @host.normalize_output_path(fault_path) !=
    @host.normalize_output_path(target) {
    return false
  }
  @host.get_env_var("MOONREFLECT_GEN_FAULT")
  .unwrap_or("")
  .split(",")
  .any(fn(s) { s == stage })
}

///|
async fn render_files(
  schema : @schema.ResolvedSchema,
  target : String,
) -> Result[Map[String, String], @schema.SchemaError] {
  let types = match @codegen.generate_types_checked(schema) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let work = @host.tmpdir(prefix="moonreflect-format-") catch {
    _ => return Err(output_error("cannot create formatter staging"))
  }
  let result = try {
    let sources : Map[String, String] = Map([
      (GENERATED_PKG_FILE, @codegen.generated_moon_pkg()),
      (GENERATED_TYPES_FILE, types),
      (GENERATED_REFLECT_FILE, @codegen.generated_reflect_source(schema)),
    ])
    @host.write_text(
      work + "/moon.mod",
      "name = \"moonreflect/formatter-stage\"\nversion = \"0.0.0\"\n",
    )
    for name, text in sources {
      @host.write_text(work + "/" + name, text)
    }
    if output_fault("formatter", target) {
      raise OutputFailure(output_error("injected formatter failure"))
    }
    let moon = @host.executable_path("moon").unwrap_or("moon")
    let process = @host.command(moon, ["fmt", "--sort-input"], work)
    if process.exit_code != 0 {
      raise OutputFailure(output_error("locked moon formatter failed"))
    }
    let files : Map[String, String] = Map([])
    let digests : Map[String, @json.Json] = Map([])
    let names = [
      GENERATED_PKG_FILE,
      GENERATED_REFLECT_FILE,
      GENERATED_TYPES_FILE,
    ]
    for name in names {
      let text = @host.read_text(work + "/" + name)
      files.set(name, text)
      digests.set(name, @json.Json::string(@host.sha256(text)))
    }
    let manifest : @json.Json = {
      "generator": @codegen.GENERATOR_NAME,
      "version": @codegen.GENERATOR_VERSION,
      "format_version": 1,
      "schema_digest": @host.sha256(@schema.canonical_ir_text(schema)),
      "files": @json.Json::array(names.map(@json.Json::string)),
      "file_digests": @json.Json::object(digests),
    }
    files.set(GENERATED_MANIFEST_FILE, @schema.canonical_json(manifest) + "\n")
    Ok(files)
  } catch {
    OutputFailure(err) => Err(err)
    _ => Err(output_error("cannot render and format generated files"))
  }
  @host.remove(work, recursive=true, allow_missing=true) catch {
    _ => ()
  }
  result
}

///|
/// Compares every formatted generated file, manifest and stale owned entry.
/// Returns sorted drift filenames. No output directory, content, permissions or
/// mtime is changed. Invalid ownership or symlink paths are errors, never followed.
/// Native path separators and optional trailing separators identify the same output.
pub async fn check_output(
  path : String,
  schema : @schema.ResolvedSchema,
) -> Result[Array[String], @schema.SchemaError] {
  let out_dir = @host.normalize_output_path(path)
  match ensure_directory(out_dir) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let owned = match owned_files(out_dir) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let files = match render_files(schema, out_dir) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let drift : Array[String] = []
  for name, expected in files {
    let present = match ensure_file(out_dir + "/" + name) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if !present {
      drift.push(name)
      continue
    }
    let bytes = @host.read_binary(out_dir + "/" + name) catch {
      _ => return Err(output_error("cannot read generated file"))
    }
    if bytes != @utf8.encode(expected) {
      drift.push(name)
    }
  }
  for name in owned {
    if !files.contains(name) {
      drift.push(name)
    }
  }
  drift.sort()
  Ok(drift)
}

///|
/// Writes a complete formatted candidate with process-exception rollback.
/// Only a validated manifest grants ownership. Unowned files and subdirectories
/// are copied recursively with the standard library, rejecting symlinks and
/// special entries without following them. Staging and backup live beside the
/// output for same-filesystem rename. Failed replacement restores the original;
/// if rollback also fails its recoverable backup is retained and named in the error.
/// This protocol does not promise crash or power-loss consistency.
/// Native path separators and optional trailing separators identify the same output.
pub async fn write_output(
  path : String,
  schema : @schema.ResolvedSchema,
) -> Result[Unit, @schema.SchemaError] {
  let out_dir = @host.normalize_output_path(path)
  let exists = match ensure_directory(out_dir) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let owned = match owned_files(out_dir) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let files = match render_files(schema, out_dir) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  for name, _ in files {
    let present = match ensure_file(out_dir + "/" + name) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if present && name != GENERATED_MANIFEST_FILE && !owned.contains(name) {
      return Err(output_error("refusing to overwrite unowned file: " + name))
    }
  }
  let parent = @host.dirname(out_dir)
  @host.mkdir(parent, recursive=true, allow_existing=true) catch {
    _ => return Err(output_error("cannot create output parent"))
  }
  if output_fault("create", out_dir) {
    return Err(output_error("injected staging creation failure"))
  }
  let stage = parent +
    "/.moonreflect-staging-" +
    @host.now().to_string() +
    "-" +
    @host.sha256(out_dir)[:8].to_owned()
  @host.mkdir(stage) catch {
    _ => return Err(output_error("cannot create output staging"))
  }
  let backup = stage + "-backup"
  let prepared = try {
    if exists {
      @host.copy_tree(out_dir, stage)
    }
    for name in owned {
      @host.remove(stage + "/" + name, allow_missing=true)
    }
    for name, text in files {
      if output_fault("write", out_dir) {
        raise OutputFailure(output_error("injected output write failure"))
      }
      @host.write_text(stage + "/" + name, text)
    }
    Ok(())
  } catch {
    OutputFailure(err) => Err(err)
    _ => Err(output_error("cannot prepare output candidate"))
  }
  match prepared {
    Err(e) => {
      @host.remove(stage, recursive=true, allow_missing=true) catch {
        _ => ()
      }
      return Err(e)
    }
    Ok(_) => ()
  }
  if exists {
    if output_fault("backup", out_dir) {
      @host.remove(stage, recursive=true) catch {
        _ => ()
      }
      return Err(output_error("injected backup failure"))
    }
    @host.rename(out_dir, backup) catch {
      _ => {
        @host.remove(stage, recursive=true) catch {
          _ => ()
        }
        return Err(output_error("cannot preserve original output backup"))
      }
    }
  }
  let replaced = try {
    if output_fault("replace", out_dir) {
      false
    } else {
      @host.rename(stage, out_dir)
      true
    }
  } catch {
    _ => false
  }
  if !replaced {
    let restored = if exists {
      try {
        if output_fault("rollback", out_dir) {
          false
        } else {
          @host.rename(backup, out_dir)
          true
        }
      } catch {
        _ => false
      }
    } else {
      true
    }
    @host.remove(stage, recursive=true, allow_missing=true) catch {
      _ => ()
    }
    if !restored {
      return Err(
        output_error(
          "replacement and rollback failed; original backup preserved at " +
          @host.diagnostic_source(backup),
        ),
      )
    }
    return Err(output_error("output replacement failed; original restored"))
  }
  if exists {
    if output_fault("cleanup", out_dir) {
      return Err(
        output_error(
          "output committed; backup cleanup failed at " +
          @host.diagnostic_source(backup),
        ),
      )
    }
    @host.remove(backup, recursive=true) catch {
      _ =>
        return Err(
          output_error(
            "output committed; original backup retained at " +
            @host.diagnostic_source(backup),
          ),
        )
    }
  }
  Ok(())
}

///|
/// Atomically writes canonical IR, creating missing parent directories first.
/// A temporary sibling is renamed only after the complete UTF-8 file is written;
/// failures remove that temporary file and preserve an existing destination.
pub async fn write_ir(
  path : String,
  schema : @schema.ResolvedSchema,
) -> Result[Unit, @schema.SchemaError] {
  let parent = @host.dirname(path)
  @host.mkdir(parent, recursive=true, allow_existing=true) catch {
    _ => return Err(output_error("cannot create IR parent directory"))
  }
  let temporary = parent + "/.moonreflect-ir-" + @host.now().to_string()
  let result = try {
    @host.write_text(temporary, @schema.canonical_ir_text(schema) + "\n")
    @host.rename(temporary, path, replace=true)
    Ok(())
  } catch {
    _ => Err(output_error("cannot commit IR output"))
  }
  @host.remove(temporary, allow_missing=true) catch {
    _ => ()
  }
  result
}
