///|
/// Package path suffix to short package name mapping for `tools/gen`.
pub fn gen_packages() -> Array[(String, String)] {
  [
    ("schema", "schema"),
    ("schema/identity", "identity"),
    ("schema/internal/measure", "measure"),
    ("proof", "proof"),
    ("codegen", "codegen"),
    ("codegen/internal/render", "render"),
  ]
}

///|
/// The 15 production generator entrypoints whose transitive effects are verified.
pub fn gen_roots() -> Array[String] {
  [
    "schema.resolve_schema", "schema.normalized_ir", "schema.canonical_json", "schema.canonical_ir_text",
    "schema.public_instances", "codegen.generate_types_checked", "codegen.generated_types",
    "codegen.generated_reflect_source", "codegen.generated_moon_pkg", "codegen.generated_manifest",
    "codegen.generated_descriptors", "codegen.generated_reflect_refs", "codegen.generated_encode_functions",
    "codegen.generated_adapters", "codegen.generated_register",
  ]
}

///|
/// Pinned SHA-256 digests of native core library `.mi` bundles.
pub fn gen_core_pins() -> Array[(String, String)] {
  [
    ("json", "b30e3c1ecc528fcf14298bb6744145cc2fe172ee022dd6eecbdff2e853d6888c"),
    (
      "builtin", "e793801b2b4d2949c2da44120dfee0221754965598491f632938340c14a080ca",
    ),
    (
      "prelude", "c1d69da6ccca6b1be5f3d1d425820d3f6834469366e380416458fcb56e60d607",
    ),
  ]
}

///|
const GEN_PREFIX : String = "onenewcode/moonreflect_gen/internal/"

///|
fn library_ops() -> Array[String] {
  [
    "Array::make", "Array::makei", "Array::length", "Array::is_empty", "Array::op_get",
    "Array::map", "Array::join", "ArrayView::map", "FixedArray::make", "FixedArray::join",
    "ReadOnlyArray::from_array", "ReadOnlyArray::map", "ReadOnlyArray::op_get", "ReadOnlyArray::length",
    "ReadOnlyArray::filter", "ReadOnlyArray::iter", "ReadOnlyArray::iter2", "ReadOnlyArray::is_empty",
    "ReadOnlyArray::join", "Map::Map", "Map::get", "Map::contains", "Option::unwrap",
    "String::op_get", "String::replace", "Char::to_int", "UInt16::to_string", "Int::to_string",
    "Int::to_double", "Int::min", "Int::compare", "Key::compare", "Atom::compare",
    "Eq::equal", "Hash::hash_combine", "json.Json::array", "json.Json::string", "json.Json::object",
    "json.Json::number", "json.Json::stringify", "json.ToJson::to_json", "Iter::collect",
    "Map::keys", "abort",
  ]
}

///|
fn write_ops() -> Array[String] {
  [
    "Array::push", "Array::op_set", "Array::sort", "Array::sort_by", "FixedArray::op_set",
    "Map::set",
  ]
}

///|
fn constructor_names() -> Array[String] {
  [
    "Ok", "Err", "Some", "Array", "Object", "Parameter", "Builtin", "Named", "Tuple",
    "Cases", "Fields", "Reference", "Drained", "Append", "Reuse", "Next", "ResolvedPayload::Tuple",
    "ResolvedPayload::Named", "PayloadExpr::Tuple", "PayloadExpr::Named", "schema.ResolvedPayload::Tuple",
    "schema.ResolvedPayload::Named", "schema.PayloadExpr::Tuple", "schema.PayloadExpr::Named",
    "IRBody::Fields", "IRBody::Cases",
  ]
}

///|
fn trait_methods() -> Array[String] {
  [
    "identity.Eq::equal", "identity.Hash::hash_combine", "schema.Eq::equal", "schema.ReferenceOrder::compare",
  ]
}

///|
fn callback_ops() -> Array[String] {
  [
    "Array::makei", "Array::map", "ArrayView::map", "ReadOnlyArray::map", "ReadOnlyArray::filter",
    "Array::sort_by", "type_shape_json",
  ]
}

///|
/// Analyzed call-graph node for one typed-tree function.
pub struct GenGraphNode {
  calls : Array[String]
  library : Array[String]
  writes : Array[(String, String)]
  bad : Array[String]
  body : Array[String]
}

///|
fn lookup_package(suffix : String) -> String? {
  for entry in gen_packages() {
    if entry.0 == suffix {
      return Some(entry.1)
    }
  }
  None
}

///|
fn require(condition : Bool, message : String) -> Unit raise {
  if !condition {
    fail(message)
  }
}

///|
/// Locks `moon`, `moonc`, `z3`, and core `.mi` bundles, returning `(moon_home, solver_path)`.
pub async fn lock_gen_tools() -> (String, String) {
  let moon = @fv_bridge.require_executable("moon")
  let moonc = @fv_bridge.require_executable("moonc")
  let solver = @fv_bridge.solver_path()
  let core_lib = @fv_bridge.core_library()
  let home = @path.Path(core_lib).dirname().dirname().to_string()
  let moon_ver = @host.command(".", [moon, "version"])
  require(
    moon_ver.code == 0 &&
    moon_ver.output.trim().has_prefix("moon 0.1.20261207 (454d7df 2026-12-07)"),
    "unexpected moon version: " + moon_ver.output.trim().to_owned(),
  )
  let moonc_ver = @host.command(".", [moonc, "-v"])
  require(
    moonc_ver.code == 0 &&
    moonc_ver.output.trim().to_owned() == "v1.0.0-rc2+ca74ebe6d (2026-12-04)",
    "unexpected moonc version: " + moonc_ver.output.trim().to_owned(),
  )
  for pin in gen_core_pins() {
    let mi_path = home +
      "/lib/core/_build/native/release/bundle/" +
      pin.0 +
      "/" +
      pin.0 +
      ".mi"
    let actual = @fv_bridge.file_digest(mi_path)
    require(actual == pin.1, "unreviewed " + pin.0 + " at " + mi_path)
  }
  (home, solver)
}

///|
/// Computes SHA-256 digests of all tracked production source files in `module_dir`.
pub async fn gen_source_hashes(module_dir : String) -> Map[String, String] {
  let result : Map[String, String] = Map([])
  for entry in gen_packages() {
    let rel_dir = "src/internal/" + entry.0
    let abs_dir = module_dir + "/" + rel_dir
    let names = @fs.readdir(abs_dir, include_hidden=false)
    for name in names {
      let is_tracked = name == "moon.pkg" ||
        (
          (name.has_suffix(".mbt") || name.has_suffix(".mbtp")) &&
          !name.has_suffix("test.mbt")
        )
      if is_tracked {
        let rel = rel_dir + "/" + name
        result.set(rel, @fv_bridge.file_digest(module_dir + "/" + rel))
      }
    }
  }
  result.set("moon.mod", @fv_bridge.file_digest(module_dir + "/moon.mod"))
  result
}

///|
fn map_string_json(m : Map[String, String]) -> @json.Json {
  let keys : Array[String] = []
  for k, _ in m {
    keys.push(k)
  }
  keys.sort()
  let entries : Array[(String, @json.Json)] = []
  for k in keys {
    entries.push((k, @host.json_string(m.get(k).unwrap_or(""))))
  }
  @host.json_object(entries)
}

///|
fn maps_equal(a : Map[String, String], b : Map[String, String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for k, v in a {
    match b.get(k) {
      Some(other) if other == v => ()
      _ => return false
    }
  }
  true
}

///|
/// Compiles `tools/gen` and extracts `-dtypedtree` `.trace.tast` files for all 6 packages.
pub async fn compile_gen_trees(
  module_dir : String,
  destination : String,
  release~ : Bool = false,
) -> Map[String, String] {
  @fs.mkdir(destination, recursive=true, allow_existing=true)
  let (home, _) = lock_gen_tools()
  let abs_module = @fs.realpath(module_dir)
  let parent = @path.Path(abs_module).dirname().to_string()
  let grand = @path.Path(parent).dirname().to_string()
  let has_work = @fs.exists(grand + "/moon.work") catch { _ => false }
  let root = if has_work &&
    @path.Path(abs_module).basename().to_owned() == "gen" &&
    @path.Path(parent).basename().to_owned() == "tools" {
    grand
  } else {
    abs_module
  }
  let build_dir = destination + "/build"
  let base_cmd = [
    "moon", "-C", abs_module, "build", "src/internal/codegen", "--target", "native",
  ]
  if release {
    base_cmd.push("--release")
  }
  base_cmd.push("--target-dir")
  base_cmd.push(build_dir)
  base_cmd.push("--deny-warn")
  let inputs = gen_source_hashes(abs_module)
  let dry_cmd : Array[String] = []
  for item in base_cmd {
    dry_cmd.push(item)
  }
  dry_cmd.push("--dry-run")
  let dry = @host.command(root, dry_cmd)
  require(dry.code == 0, "moon build --dry-run failed: " + dry.output)
  let build_res = @host.command(root, base_cmd)
  require(build_res.code == 0, "moon build failed: " + build_res.output)
  let trees : Map[String, String] = Map([])
  let artifacts : Array[(String, @json.Json)] = []
  for raw_line in dry.output.split("\n") {
    let line = raw_line.to_owned().trim().to_owned()
    if line == "" {
      continue
    }
    let expanded = line.replace_all(old="$MOON_HOME", new=home)
    let args = @fv_bridge.split_shell_args(expanded)
    require(
      args.length() >= 2 && args[0] == "moonc" && args[1] == "build-package",
      "unknown compilation step " + line,
    )
    let pkg_idx = find_flag(args, "-pkg")
    require(
      pkg_idx >= 0 && pkg_idx + 1 < args.length(),
      "missing -pkg in " + line,
    )
    let pkg_name = args[pkg_idx + 1]
    require(
      pkg_name.has_prefix(GEN_PREFIX),
      "unexpected dependency " + pkg_name,
    )
    let suffix = pkg_name[GEN_PREFIX.length():].to_owned()
    let name = match lookup_package(suffix) {
      Some(n) => n
      None => fail("unexpected dependency " + pkg_name)
    }
    require(!trees.contains(name), "duplicate package " + name)
    let sources : Array[String] = []
    for arg in args {
      if arg.has_suffix(".mbt") {
        sources.push(@fs.realpath(root + "/" + arg))
      }
    }
    sources.sort()
    let expected = @fv_bridge.production_files(
      abs_module + "/src/internal/" + suffix,
    )
    require(
      !expected.is_empty() && sources == expected,
      "source mismatch in " + name,
    )
    let target_idx = find_flag(args, "-target")
    require(
      target_idx >= 0 &&
      target_idx + 1 < args.length() &&
      args[target_idx + 1] == "native",
      "unexpected target in " + name,
    )
    let has_o0 = args.contains("-O0")
    let has_g = args.contains("-g")
    require(
      has_o0 == !release && has_g == !release,
      "unexpected mode in " + name,
    )
    let out_idx = find_flag(args, "-o")
    require(
      out_idx >= 0 && out_idx + 1 < args.length(),
      "missing -o in " + name,
    )
    let original = root + "/" + args[out_idx + 1]
    let compiled = destination + "/" + name + ".core"
    let tree_path = destination + "/" + name + ".trace.tast"
    args[out_idx + 1] = compiled
    args.push("-dtypedtree")
    let tast_res = @host.command(root, args)
    require(
      tast_res.code == 0,
      "moonc -dtypedtree failed for " + name + ": " + tast_res.output,
    )
    let orig_bytes = @fs.read_binary(original)
    let comp_bytes = @fs.read_binary(compiled)
    require(
      orig_bytes == comp_bytes && comp_bytes.length() > 0,
      "typed dump changed the compiled package " + name,
    )
    let tree_text = @fv_bridge.read_text(tree_path)
    trees.set(name, tree_text)
    let rel_sources : Array[String] = []
    for src in sources {
      let prefix = abs_module + "/"
      if src.has_prefix(prefix) {
        rel_sources.push(src[prefix.length():].to_owned())
      } else {
        rel_sources.push(src)
      }
    }
    rel_sources.sort()
    artifacts.push(
      (
        name,
        @host.json_object([
          ("mode", @host.json_string(if release { "release" } else { "debug" })),
          ("original", @host.json_string(original)),
          ("compiled", @host.json_string(compiled)),
          (
            "original_sha256",
            @host.json_string(@fv_bridge.file_digest(original)),
          ),
          (
            "compiled_sha256",
            @host.json_string(@fv_bridge.file_digest(compiled)),
          ),
          ("tree", @host.json_string(@fv_bridge.file_digest(tree_path))),
          ("sources", @host.strings_json(rel_sources)),
        ]),
      ),
    )
  }
  require(
    trees.length() == gen_packages().length(),
    "incomplete typed package set",
  )
  require(
    maps_equal(inputs, gen_source_hashes(abs_module)),
    "source changed during compilation",
  )
  @fv_bridge.write_text(
    destination + "/sources.json",
    map_string_json(inputs).stringify(indent=2) + "\n",
  )
  @fv_bridge.write_text(
    destination + "/artifacts.json",
    @host.json_object(artifacts).stringify(indent=2) + "\n",
  )
  trees
}

///|
fn find_flag(args : Array[String], flag : String) -> Int32 {
  for i = 0; i < args.length(); i = i + 1 {
    if args[i] == flag {
      return i
    }
  }
  -1
}

///|
/// Compiles both debug and release modes and verifies their typed trees and sources match.
pub async fn compile_gen_modes(
  module_dir : String,
  destination : String,
) -> Map[String, String] {
  let debug = compile_gen_trees(module_dir, destination, release=false)
  let release = compile_gen_trees(
    module_dir,
    destination + "/release",
    release=true,
  )
  require(maps_equal(debug, release), "debug and release typed trees differ")
  require(
    @fv_bridge.file_digest(destination + "/sources.json") ==
    @fv_bridge.file_digest(destination + "/release/sources.json"),
    "debug and release used different sources",
  )
  debug
}

///|
fn is_alpha(c : UInt16) -> Bool {
  (c >= 'a'.to_int().to_uint16() && c <= 'z'.to_int().to_uint16()) ||
  (c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16()) ||
  c == '_'.to_int().to_uint16()
}

///|
fn is_digit(c : UInt16) -> Bool {
  c >= '0'.to_int().to_uint16() && c <= '9'.to_int().to_uint16()
}

///|
fn is_alnum(c : UInt16) -> Bool {
  is_alpha(c) || is_digit(c)
}

///|
fn is_upper(c : UInt16) -> Bool {
  c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16()
}

///|
fn is_lower(c : UInt16) -> Bool {
  c >= 'a'.to_int().to_uint16() && c <= 'z'.to_int().to_uint16()
}

///|
fn is_ws(c : UInt16) -> Bool {
  c == ' '.to_int().to_uint16() ||
  c == '\t'.to_int().to_uint16() ||
  c == '\n'.to_int().to_uint16() ||
  c == '\r'.to_int().to_uint16()
}

///|
fn is_common_ident(token : String) -> Bool {
  if token.is_empty() {
    return false
  }
  let mut i = 0
  if token[0] == '*'.to_int().to_uint16() {
    i = 1
  }
  if i >= token.length() || !is_alpha(token[i]) {
    return false
  }
  while i < token.length() && is_alnum(token[i]) {
    i = i + 1
  }
  if i < token.length() && token[i] == '#'.to_int().to_uint16() {
    i = i + 1
    let start = i
    while i < token.length() && is_digit(token[i]) {
      i = i + 1
    }
    if i == start {
      return false
    }
  }
  while i < token.length() {
    if i + 1 < token.length() &&
      token[i] == ':'.to_int().to_uint16() &&
      token[i + 1] == ':'.to_int().to_uint16() {
      i = i + 2
    } else if token[i] == '.'.to_int().to_uint16() {
      i = i + 1
    } else {
      return false
    }
    let seg_start = i
    while i < token.length() && is_alnum(token[i]) {
      i = i + 1
    }
    if i == seg_start {
      return false
    }
  }
  true
}

///|
fn is_type_arg_name(part : String) -> Bool {
  if part.is_empty() {
    return false
  }
  let mut i = 0
  match part.find(".") {
    Some(dot) => {
      if dot == 0 || dot + 1 >= part.length() {
        return false
      }
      for j = 0; j < dot; j = j + 1 {
        if !is_alnum(part[j]) {
          return false
        }
      }
      i = dot + 1
    }
    None => ()
  }
  if i >= part.length() || !is_upper(part[i]) {
    return false
  }
  i = i + 1
  while i < part.length() {
    if !is_alnum(part[i]) {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn normalize_token_name(token : String) -> String raise {
  let at_prefix = "@" + GEN_PREFIX
  if token.has_prefix(at_prefix) {
    let rest = token[at_prefix.length():].to_owned()
    match rest.find(".") {
      Some(dot) => {
        let pkg = rest[:dot].to_owned()
        let sym = rest[dot + 1:].to_owned()
        match lookup_package(pkg) {
          Some(short_name) => return short_name + "." + sym
          None => fail("unknown package " + pkg)
        }
      }
      None => fail("malformed package token " + token)
    }
  }
  token.replace_all(old="@moonbitlang/core/json.", new="json.")
}

///|
/// Tokenizes a MoonBit typed tree snippet, preserving code inside string interpolations
/// and optionally stripping type argument brackets.
pub fn tokenize_tast(
  text : String,
  strip_types~ : Bool = true,
) -> Array[String] raise {
  let pos : Ref[Int32] = { val: 0, }
  let len = text.length()
  fn read_string(
    read_tokens_fn : (String?) -> Array[String] raise,
  ) -> Array[String] raise {
    pos.val = pos.val + 1
    let mut start = pos.val
    let result : Array[String] = []
    while pos.val < len {
      if pos.val + 1 < len &&
        text[pos.val] == '\\'.to_int().to_uint16() &&
        text[pos.val + 1] == '{'.to_int().to_uint16() {
        result.push("\"" + text[start:pos.val].to_owned() + "\"")
        result.push("«")
        pos.val = pos.val + 2
        for tok in read_tokens_fn(Some("}")) {
          result.push(tok)
        }
        result.push("»")
        start = pos.val
      } else if text[pos.val] == '\\'.to_int().to_uint16() {
        pos.val = pos.val + 2
      } else if text[pos.val] == '"'.to_int().to_uint16() {
        let tail = text[start:pos.val].to_owned()
        pos.val = pos.val + 1
        result.push("\"" + tail + "\"")
        return result
      } else {
        pos.val = pos.val + 1
      }
    }
    fail("unterminated typed string")
  }
  fn next_raw_token() -> String {
    let p = pos.val
    let c = text[p]
    // Whitespace
    if is_ws(c) {
      let mut j = p + 1
      while j < len && is_ws(text[j]) {
        j = j + 1
      }
      pos.val = j
      return text[p:j].to_owned()
    }
    // Line comment
    if c == '/'.to_int().to_uint16() &&
      p + 1 < len &&
      text[p + 1] == '/'.to_int().to_uint16() {
      let mut j = p + 2
      while j < len && text[j] != '\n'.to_int().to_uint16() {
        j = j + 1
      }
      pos.val = j
      return text[p:j].to_owned()
    }
    // @pkg/path.COMMON
    if c == '@'.to_int().to_uint16() {
      let mut j = p + 1
      while j < len &&
            (
              is_alnum(text[j]) ||
              text[j] == '/'.to_int().to_uint16() ||
              text[j] == '-'.to_int().to_uint16()
            ) {
        j = j + 1
      }
      if j > p + 1 && j < len && text[j] == '.'.to_int().to_uint16() {
        let after_dot = j + 1
        let end_common = scan_common(text, after_dot)
        if end_common > after_dot {
          pos.val = end_common
          return text[p:end_common].to_owned()
        }
      }
    }
    // COMMON identifier (optional leading *, ident, optional #digits, (:: or .) ident*)
    let end_common = scan_common(text, p)
    if end_common > p {
      pos.val = end_common
      return text[p:end_common].to_owned()
    }
    // Number literal
    if is_digit(c) {
      let mut j = p + 1
      while j < len && is_digit(text[j]) {
        j = j + 1
      }
      if j + 1 < len &&
        text[j] == '.'.to_int().to_uint16() &&
        is_digit(text[j + 1]) {
        j = j + 2
        while j < len && is_digit(text[j]) {
          j = j + 1
        }
      }
      pos.val = j
      return text[p:j].to_owned()
    }
    // Multi-char operators: ..<, =>, ->, ==, !=, <=, >=, &&, ||
    if p + 2 < len &&
      text[p] == '.'.to_int().to_uint16() &&
      text[p + 1] == '.'.to_int().to_uint16() &&
      text[p + 2] == '<'.to_int().to_uint16() {
      pos.val = p + 3
      return "..<"
    }
    if p + 1 < len {
      let two = text[p:p + 2].to_owned()
      if two == "=>" ||
        two == "->" ||
        two == "==" ||
        two == "!=" ||
        two == "<=" ||
        two == ">=" ||
        two == "&&" ||
        two == "||" {
        pos.val = p + 2
        return two
      }
    }
    pos.val = p + 1
    text[p:p + 1].to_owned()
  }
  fn read_tokens(stop : String?) -> Array[String] raise {
    let result : Array[String] = []
    while pos.val < len {
      if text[pos.val] == '"'.to_int().to_uint16() {
        for tok in read_string(read_tokens) {
          result.push(tok)
        }
        continue
      }
      let token = next_raw_token()
      match stop {
        Some(s) if token == s => return result
        _ => ()
      }
      if token.is_empty() || is_ws(token[0]) || token.has_prefix("//") {
        continue
      }
      if token == "(" || token == "[" || token == "{" {
        let end_tok = if token == "(" {
          ")"
        } else if token == "[" {
          "]"
        } else {
          "}"
        }
        let group = read_tokens(Some(end_tok))
        if strip_types &&
          token == "[" &&
          !group.is_empty() &&
          group[0] != ":" &&
          !result.is_empty() &&
          is_common_ident(result[result.length() - 1]) {
          for part in group {
            let ok = part == "(" ||
              part == ")" ||
              part == "," ||
              part == "=" ||
              part == "noraise" ||
              is_type_arg_name(part)
            require(ok, "expression in type arguments: " + part)
          }
          continue
        }
        result.push(token)
        for item in group {
          result.push(item)
        }
        result.push(end_tok)
      } else {
        require(
          token != "}" &&
          token != "]" &&
          token != ")" &&
          token != "«" &&
          token != "»",
          "unexpected delimiter " + token,
        )
        result.push(normalize_token_name(token))
      }
    }
    require(stop is None, "unterminated typed group")
    result
  }
  read_tokens(None)
}

///|
fn scan_common(text : String, start : Int32) -> Int32 {
  let len = text.length()
  let mut i = start
  if i < len && text[i] == '*'.to_int().to_uint16() {
    i = i + 1
  }
  if i >= len || !is_alpha(text[i]) {
    return start
  }
  while i < len && is_alnum(text[i]) {
    i = i + 1
  }
  if i + 1 < len && text[i] == '#'.to_int().to_uint16() && is_digit(text[i + 1]) {
    i = i + 2
    while i < len && is_digit(text[i]) {
      i = i + 1
    }
  }
  while i < len {
    if i + 2 < len &&
      text[i] == ':'.to_int().to_uint16() &&
      text[i + 1] == ':'.to_int().to_uint16() &&
      is_alnum(text[i + 2]) {
      i = i + 2
      while i < len && is_alnum(text[i]) {
        i = i + 1
      }
    } else if i + 1 < len &&
      text[i] == '.'.to_int().to_uint16() &&
      is_alnum(text[i + 1]) {
      i = i + 1
      while i < len && is_alnum(text[i]) {
        i = i + 1
      }
    } else {
      break
    }
  }
  i
}

///|
/// Extracts all top-level function definitions from compiled typed trees.
pub fn extract_definitions(
  trees : Map[String, String],
) -> Map[String, String] raise {
  let functions : Map[String, String] = Map([])
  for pkg, tree in trees {
    let blocks = split_top_level_blocks(tree.trim().to_owned())
    for raw_block in blocks {
      let block = if raw_block.has_prefix("// derived\n") {
        raw_block[11:].to_owned()
      } else {
        raw_block
      }
      if block.has_prefix("pub struct ") ||
        block.has_prefix("priv struct ") ||
        block.has_prefix("pub enum ") ||
        block.has_prefix("priv enum ") ||
        block.has_prefix("pub using ") ||
        block.has_prefix("priv using ") {
        let has_mut = @fv_bridge.contains_word(block, "mut") ||
          @fv_bridge.contains_word(block, "Array") ||
          @fv_bridge.contains_word(block, "FixedArray") ||
          @fv_bridge.contains_word(block, "Map") ||
          @fv_bridge.contains_word(block, "Ref") ||
          block.contains("->")
        require(!has_mut, "mutable schema input")
        continue
      }
      if block.has_prefix("let ") &&
        !block.contains("\n") &&
        (block.contains(" : Int = ") || block.contains(" : String = ")) {
        continue
      }
      let name = match parse_fn_header(block) {
        Some(n) => n
        None =>
          if block.has_prefix("impl Compare for ReferenceOrder with compare(") {
            "ReferenceOrder::compare"
          } else {
            let preview = if block.length() > 100 {
              block[:100].to_owned()
            } else {
              block
            }
            fail("unsupported top-level binding in " + pkg + ": " + preview)
          }
      }
      let qualified = pkg + "." + name
      require(
        !functions.contains(qualified) && block.has_suffix("\n}"),
        "ambiguous binding " + qualified,
      )
      functions.set(qualified, block)
    }
  }
  functions
}

///|
fn split_top_level_blocks(text : String) -> Array[String] {
  if text.is_empty() {
    return []
  }
  let blocks : Array[String] = []
  let mut start = 0
  let len = text.length()
  let mut i = 0
  while i + 2 < len {
    if text[i] == '\n'.to_int().to_uint16() &&
      text[i + 1] == '\n'.to_int().to_uint16() &&
      !is_ws(text[i + 2]) {
      blocks.push(text[start:i].to_owned())
      start = i + 2
      i = i + 2
    } else {
      i = i + 1
    }
  }
  if start < len {
    blocks.push(text[start:].to_owned())
  }
  blocks
}

///|
fn parse_fn_header(block : String) -> String? {
  if !block.has_prefix("fn") {
    return None
  }
  let mut i = 2
  let len = block.length()
  if i < len && block[i] == '['.to_int().to_uint16() {
    i = i + 1
    while i < len && is_alnum(block[i]) {
      i = i + 1
    }
    if i >= len || block[i] != ']'.to_int().to_uint16() {
      return None
    }
    i = i + 1
  }
  if i >= len || block[i] != ' '.to_int().to_uint16() {
    return None
  }
  i = i + 1
  let name_start = i
  while i < len && (is_alnum(block[i]) || block[i] == ':'.to_int().to_uint16()) {
    i = i + 1
  }
  if i > name_start && i < len && block[i] == '('.to_int().to_uint16() {
    Some(block[name_start:i].to_owned())
  } else {
    None
  }
}

///|
/// Extracts the comma-separated argument token lists for a call at `index`.
pub fn arguments_at(
  body : Array[String],
  index : Int32,
) -> Array[Array[String]] raise {
  require(
    index + 1 < body.length() && body[index + 1] == "(",
    "indirect operation " + body[index],
  )
  let args : Array[Array[String]] = []
  let mut start = index + 2
  let mut depth = 0
  for cursor = start; cursor < body.length(); cursor = cursor + 1 {
    let tok = body[cursor]
    if depth == 0 && (tok == "," || tok == ")") {
      if cursor != start {
        let arg : Array[String] = []
        for k = start; k < cursor; k = k + 1 {
          arg.push(body[k])
        }
        args.push(arg)
      }
      if tok == ")" {
        return args
      }
      start = cursor + 1
    } else if tok == "(" || tok == "[" || tok == "{" || tok == "«" {
      depth = depth + 1
    } else if tok == ")" || tok == "]" || tok == "}" || tok == "»" {
      depth = depth - 1
    }
  }
  fail("unterminated call " + body[index])
}

///|
fn extract_body_slice(block : String) -> String raise {
  let open = match block.find("{") {
    Some(idx) => idx
    None => fail("missing body opening brace")
  }
  let close = match block.rev_find("}") {
    Some(idx) => idx
    None => fail("missing body closing brace")
  }
  block[open + 1:close].to_owned()
}

///|
/// Analyzes a single function's typed body for calls, library usage, writes, and effect violations.
pub fn analyze_function(
  functions : Map[String, String],
  name : String,
) -> GenGraphNode raise {
  let pkg = match name.find(".") {
    Some(dot) => name[:dot].to_owned()
    None => fail("unqualified function name " + name)
  }
  let block = match functions.get(name) {
    Some(b) => b
    None => fail("missing function " + name)
  }
  let body = tokenize_tast(extract_body_slice(block))
  let calls_set : Map[String, Unit] = Map([])
  let lib_set : Map[String, Unit] = Map([])
  let writes : Array[(String, String)] = []
  let bad : Array[String] = []
  let owned : Map[String, Unit] = Map([])
  if name == "schema.add_instance" {
    owned.set("slots", ())
    owned.set("queue", ())
    owned.set("trace", ())
  }
  if name == "identity.Hash::hash_combine" {
    owned.set("*x#1", ())
  }
  let lib_list = library_ops()
  let write_list = write_ops()
  let ctor_list = constructor_names()
  let cb_list = callback_ops()
  let keywords = [
    "fn", "return", "if", "while", "match", "guard", "for", "in", "break", "continue",
    "else",
  ]
  let forbidden = ["async", "raise", "try", "extern", "unsafe", "as", "defer"]
  for index = 0; index < body.length(); index = index + 1 {
    let token = body[index]
    let next1 = if index + 1 < body.length() {
      Some(body[index + 1])
    } else {
      None
    }
    if cb_list.contains(token) {
      let args = arguments_at(body, index)
      let callback = args[args.length() - 1]
      let first = callback[0]
      let binding = if first.contains(".") { first } else { pkg + "." + first }
      if first != "fn" &&
        !(callback.length() == 1 &&
        (functions.contains(binding) || first == "json.Json::string")) {
        bad.push("unresolved callback " + callback.join(" "))
      }
    }
    if (token == ")" || token == "]") && next1 == Some("(") {
      bad.push("indirect application")
    }
    if token == "let" &&
      index + 5 < body.length() &&
      body[index + 2] == ":" &&
      body[index + 4] == "=" {
      let rhs = body[index + 5]
      if [
          "[", "Array::make", "Array::makei", "FixedArray::make", "Map::Map", "Iter::collect",
        ].contains(rhs) {
        owned.set(body[index + 1], ())
      }
      if rhs == "declaration_docs" && name == "codegen.source_declaration" {
        owned.set(body[index + 1], ())
      }
    }
    if forbidden.contains(token) {
      bad.push("unsupported operation " + token)
    }
    if token.has_prefix("\"") {
      continue
    }
    let target : String? = if token == "Hash::hash_combine" ||
      token == "Eq::equal" {
      None
    } else if token.contains(".") {
      Some(token)
    } else {
      Some(pkg + "." + token)
    }
    match target {
      Some(t) if functions.contains(t) => {
        calls_set.set(t, ())
        if t == "schema.add_instance" {
          require(
            name == "schema.resolve_schema" || name == "schema.add_instance",
            "unscoped resolver state",
          )
          require(
            owned.contains("slots") &&
            owned.contains("queue") &&
            owned.contains("trace"),
            "unowned resolver state",
          )
          let args = arguments_at(body, index)
          require(
            args.length() >= 6 &&
            args[3] == ["slots"] &&
            args[4] == ["queue"] &&
            args[5] == ["trace"],
            "aliased resolver state",
          )
        }
        continue
      }
      _ => ()
    }
    if lib_list.contains(token) || write_list.contains(token) {
      lib_set.set(token, ())
      if write_list.contains(token) || token == "Hash::hash_combine" {
        let args = arguments_at(body, index)
        let arg_idx = if write_list.contains(token) { 0 } else { 1 }
        let receiver = args[arg_idx].join(" ")
        if !owned.contains(receiver) {
          bad.push("unowned write " + token + " on " + receiver)
        }
        writes.push((token, receiver))
      }
      if token == "Map::keys" && name != "schema.canonical_json" {
        bad.push("map enumeration outside canonical JSON")
      }
      continue
    }
    if token == "arguments" && name == "schema.type_shape_json" {
      calls_set.set("schema.expr_json", ())
      calls_set.set("schema.type_ref_json", ())
      continue
    }
    if ctor_list.contains(token) || keywords.contains(token) {
      continue
    }
    let has_lower_method = match token.rev_find("::") {
      Some(idx) if idx + 2 < token.length() => is_lower(token[idx + 2])
      _ => false
    }
    if token.has_prefix("@") || has_lower_method {
      bad.push("unresolved operation " + token)
    } else if next1 == Some("(") && is_common_ident(token) {
      bad.push("unresolved application " + token)
    }
  }
  if [
      "schema.canonical_indices", "schema.add_instance", "schema.check_visit", "schema.public_instances",
      "codegen.render_references",
    ].contains(name) {
    for tr in trait_methods() {
      calls_set.set(tr, ())
    }
  }
  if name == "schema.Eq::equal" {
    calls_set.set("identity.Eq::equal", ())
  }
  if name == "identity.Eq::equal" || name == "identity.Hash::hash_combine" {
    calls_set.set(name, ())
  }
  let calls : Array[String] = []
  for k, _ in calls_set {
    calls.push(k)
  }
  calls.sort()
  let library : Array[String] = []
  for k, _ in lib_set {
    library.push(k)
  }
  library.sort()
  { calls, library, writes, bad, body, }
}

///|
/// Builds the transitive effect call graph from the 15 generator roots and discharges
/// HORN clauses via Z3, writing `effects.smt2` and `effects.json`.
pub async fn verify_effects(
  trees : Map[String, String],
  destination : String,
) -> Map[String, GenGraphNode] {
  let functions = extract_definitions(trees)
  let graph : Map[String, GenGraphNode] = Map([])
  let pending : Array[String] = []
  for root in gen_roots() {
    pending.push(root)
  }
  while !pending.is_empty() {
    let name = pending.pop().unwrap()
    if graph.contains(name) {
      continue
    }
    require(functions.contains(name), "missing required function " + name)
    let node = analyze_function(functions, name)
    graph.set(name, node)
    for callee in node.calls {
      pending.push(callee)
    }
  }
  let sorted_names : Array[String] = []
  for k, _ in graph {
    sorted_names.push(k)
  }
  sorted_names.sort()
  let identifiers : Map[String, String] = Map([])
  for i = 0; i < sorted_names.length(); i = i + 1 {
    identifiers.set(sorted_names[i], "effect" + i.to_string())
  }
  let rules : Array[String] = ["(set-logic HORN)"]
  for name in sorted_names {
    rules.push("(declare-rel " + identifiers.get(name).unwrap() + " ())")
  }
  for name in sorted_names {
    let info = graph.get(name).unwrap()
    let sym = identifiers.get(name).unwrap()
    if !info.bad.is_empty() {
      rules.push("(rule " + sym + ")")
    }
    for called in info.calls {
      let callee_sym = identifiers.get(called).unwrap()
      rules.push("(rule (=> " + callee_sym + " " + sym + "))")
    }
  }
  let roots = gen_roots()
  for root in roots {
    rules.push("(query " + identifiers.get(root).unwrap() + ")")
  }
  let smt_path = destination + "/effects.smt2"
  @fv_bridge.write_text(smt_path, rules.join("\n") + "\n")
  let (_, solver) = lock_gen_tools()
  let res = @host.command(".", [solver, "-T:15", smt_path])
  require(res.code == 0, "z3 failed on effects.smt2: " + res.output)
  let answers : Array[String] = []
  for line in res.output.split("\n") {
    let s = line.to_owned().trim().to_owned()
    if s != "" {
      answers.push(s)
    }
  }
  require(
    answers.length() == roots.length() &&
    answers.iter().all(fn(a) { a == "sat" || a == "unsat" }),
    "incomplete effect proof",
  )
  let query_entries : Array[(String, @json.Json)] = []
  for i = 0; i < roots.length(); i = i + 1 {
    query_entries.push((roots[i], @host.json_string(answers[i])))
  }
  let fn_entries : Array[(String, @json.Json)] = []
  let mut total_calls = 0
  let mut total_writes = 0
  let error_names : Array[String] = []
  for name in sorted_names {
    let info = graph.get(name).unwrap()
    total_calls = total_calls + info.calls.length()
    total_writes = total_writes + info.writes.length()
    if !info.bad.is_empty() {
      error_names.push(name)
    }
    let write_json : Array[@json.Json] = []
    for w in info.writes {
      write_json.push(@host.strings_json([w.0, w.1]))
    }
    fn_entries.push(
      (
        name,
        @host.json_object([
          ("calls", @host.strings_json(info.calls)),
          ("library", @host.strings_json(info.library)),
          ("writes", @json.Json::array(write_json)),
          ("bad", @host.strings_json(info.bad)),
          ("body", @host.strings_json(info.body)),
        ]),
      ),
    )
  }
  let report = @host.json_object([
    ("queries", @host.json_object(query_entries)),
    ("identifiers", map_string_json(identifiers)),
    ("functions", @host.json_object(fn_entries)),
    ("calls", @host.json_int(total_calls)),
    ("writes", @host.json_int(total_writes)),
  ])
  @fv_bridge.write_text(
    destination + "/effects.json",
    report.stringify(indent=2) + "\n",
  )
  require(
    error_names.is_empty() && answers.iter().all(fn(a) { a == "unsat" }),
    "unproved generator effect: " + error_names.join(", "),
  )
  graph
}

///|
/// Compiles `tools/gen` in debug and release modes and verifies transitive effects.
pub async fn run_effects(
  module_dir : String,
  destination : String,
) -> Map[String, GenGraphNode] {
  let trees = compile_gen_modes(module_dir, destination)
  verify_effects(trees, destination)
}
