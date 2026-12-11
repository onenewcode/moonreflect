///|
fn get_value(value : @json.Json, key : String) -> @json.Json {
  match value {
    Object(map) => map.get(key).unwrap_or(@json.null)
    _ => @json.null
  }
}

///|
fn get_int(value : @json.Json, key : String) -> Int32? {
  match get_value(value, key) {
    Number(number, repr~) => {
      // Integer spelling is significant for evidence: 0.0 is not an exit code.
      let text = repr.unwrap_or(number.to_string())
      parse_decimal(text[:])
    }
    _ => None
  }
}

///|
fn hex_digest(value : String, size : Int32) -> Bool {
  if value.length() != size {
    return false
  }
  for ch in value {
    if !(ch >= '0' && ch <= '9') && !(ch >= 'a' && ch <= 'f') {
      return false
    }
  }
  true
}

///|
fn decimal_text(value : String) -> Bool {
  if value == "" {
    return false
  }
  for ch in value {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
/// Validate the toolchain and host metadata recorded in every native report.
fn execution_metadata_valid(data : @json.Json) -> Bool {
  let versions = get_value(data, "toolchain")
  for name in ["moon", "moonc", "moonrun", "node", "cc"] {
    let row = get_value(versions, name)
    if get_int(row, "exit_code") != Some(0) || get_string(row, "output") == "" {
      return false
    }
    if get_array(row, "command").is_empty() {
      return false
    }
  }
  let stdlib = get_value(data, "stdlib")
  get_string(get_value(versions, "moon"), "output") ==
  "moon 0.1.20261207 (454d7df 2026-12-07)" &&
  get_string(get_value(versions, "moonc"), "output") ==
  "v1.0.0-rc2+ca74ebe6d (2026-12-04)" &&
  get_string(get_value(versions, "moonrun"), "output") ==
  "moonrun 0.1.20261207 (454d7df 2026-12-07)" &&
  hex_digest(get_string(stdlib, "moon.mod"), 64) &&
  hex_digest(get_string(stdlib, "builtin/pkg.generated.mbti"), 64) &&
  get_string(data, "platform") != "" &&
  decimal_text(get_string(data, "started_unix_ms"))
}

///|
fn indexed_rows(data : @json.Json) -> Map[String, @json.Json]? {
  let rows = get_array(data, "results")
  if rows.is_empty() {
    return None
  }
  let indexed : Map[String, @json.Json] = Map([])
  for row in rows {
    let id = get_string(row, "scenario_id")
    if id == "" || indexed.contains(id) || get_string(row, "status") != "PASS" {
      return None
    }
    let code = get_int(row, "exit_code")
    let expected = get_int(row, "expected_exit_code")
    let tests = get_int(row, "executed_tests").unwrap_or(-1)
    if tests < 0 {
      return None
    }
    let diagnostic = get_string(row, "expected_compile_failure")
    if diagnostic != "" {
      if code != Some(1) ||
        expected != Some(1) ||
        get_string(row, "mode") != "compile-fail" ||
        !registered_negative_id(id) {
        return None
      }
    } else {
      let required = if id == "reject-invalid-unresolved" ||
        id == "reject-invalid-duplicate-key" ||
        id == "reject-infinite" {
        2
      } else if id == "check-drift-content" || id == "check-drift-missing" {
        1
      } else {
        0
      }
      if code != Some(required) || expected != Some(required) {
        return None
      }
    }
    if !row_metadata_valid(row) {
      return None
    }
    indexed.set(id, row)
  }
  Some(indexed)
}

///|
async fn safe_artifact(base : String, relative : String) -> Bool {
  if !safe_relative(relative) {
    return false
  }
  let mut path = base
  for segment in relative.split("/") {
    path = path + "/" + segment.to_owned()
    let kind = @fs.kind(path, follow_symlink=false) catch { _ => return false }
    if kind == SymLink {
      return false
    }
  }
  @fs.kind(path, follow_symlink=false) == Regular
}

///|
async fn load_report(path : String) -> @json.Json {
  @json.parse(
    @fs.read_text(path),
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    _ => @json.null
  }
}

///|
async fn logs_valid(data : @json.Json, directory : String) -> Bool {
  let rows = get_array(data, "results")
  if rows.is_empty() {
    return false
  }
  for row in rows {
    let artifact = get_string(row, "artifact")
    if !safe_artifact(directory, artifact) {
      return false
    }
    let digest = get_string(row, "artifact_sha256")
    if !hex_digest(digest, 64) ||
      sha256_hex(@fs.read_binary(directory + "/" + artifact)) != digest {
      return false
    }
    let diagnostic = get_string(row, "expected_compile_failure")
    if diagnostic != "" &&
      !diagnostic_matches(
        diagnostic,
        @utf8.decode_lossy(@fs.read_binary(directory + "/" + artifact)),
      ) {
      return false
    }
  }
  true
}

///|
async fn negative_diagnostics(
  root : String,
  suite : String,
) -> Map[String, String] {
  let diagnostics : Map[String, String] = Map([])
  let folders = [
    "m1-identity", "m2-metadata", "m2-registry", "m3-value", "m3-value-composite",
    "m3-snapshot",
  ]
  let limit = match suite {
    "identity" => 1
    "metadata" => 2
    "registry" => 3
    "value" => 4
    "value-composite" => 5
    _ => 6
  }
  for index = 0; index < limit; index = index + 1 {
    let folder = folders[index]
    let entries = match
      @json.parse(
        @fs.read_text(fixture_root(root) + "/" + folder + "/compile-fail.json"),
      ) {
      Array(items) => items
      _ => return Map([])
    }
    if entries.is_empty() {
      return Map([])
    }
    for item in entries {
      let id = get_string(item, "id")
      let diagnostic = get_string(item, "diagnostic")
      let source = get_string(item, "source")
      if id == "" || diagnostic == "" || !safe_relative(source) {
        return Map([])
      }
      for backend in ["wasm-gc", "js", "native"] {
        let name = backend + "-" + folder + "-" + id
        if diagnostics.contains(name) {
          return Map([])
        }
        diagnostics.set(name, diagnostic)
      }
    }
  }
  if suite == "snapshot" && diagnostics.length() != 63 {
    return Map([])
  }
  diagnostics
}

///|
fn add_matrix_ids(ids : Array[String]) -> Unit {
  for backend in ["wasm-gc", "js", "native"] {
    for mode in ["check", "test-debug", "test-release", "build-release"] {
      ids.push(backend + "-" + mode)
    }
  }
}

///|
fn exact_suite_ids(
  suite : String,
  diagnostics : Map[String, String],
) -> Array[String] {
  let ids = required_suite_rows(suite)
  if suite == "runtime" ||
    suite == "generator" ||
    suite == "external-module" ||
    suite == "identity" ||
    suite == "metadata" ||
    suite == "registry" ||
    suite == "value" ||
    suite == "value-composite" ||
    suite == "snapshot" {
    add_matrix_ids(ids)
  }
  for id, _ in diagnostics {
    ids.push(id)
    ids.push(id + "-control")
  }
  ids
}

///|
fn suite_rows_exact(
  suite : String,
  data : @json.Json,
  diagnostics : Map[String, String],
) -> Bool {
  if get_string(data, "status") != "PASS" ||
    !execution_metadata_valid(get_value(data, "execution_metadata")) {
    return false
  }
  let rows = match indexed_rows(data) {
    Some(value) => value
    None => return false
  }
  if suite != "schema" && suite != "bench" && !matrix_valid(rows) {
    return false
  }
  let expected = exact_suite_ids(suite, diagnostics)
  if expected.is_empty() || rows.length() != expected.length() {
    return false
  }
  for id in expected {
    if !rows.contains(id) {
      return false
    }
  }
  for id, pattern in diagnostics {
    let row = rows.get(id).unwrap_or(@json.null)
    if get_string(row, "expected_compile_failure") != pattern ||
      get_int(row, "exit_code") != Some(1) ||
      get_string(row, "mode") != "compile-fail" {
      return false
    }
    let control = rows.get(id + "-control").unwrap_or(@json.null)
    if get_string(control, "mode") != "compile-control" ||
      get_int(control, "exit_code") != Some(0) {
      return false
    }
  }
  for backend in ["wasm-gc", "js", "native"] {
    for mode in ["check", "test-debug", "test-release", "build-release"] {
      let id = backend + "-" + mode
      let row = rows.get(id).unwrap_or(@json.null)
      if get_string(row, "backend") != backend ||
        get_string(row, "mode") != mode ||
        get_int(row, "exit_code") != Some(0) {
        return false
      }
      if mode.has_prefix("test") &&
        get_int(row, "executed_tests").unwrap_or(0) <= 0 {
        return false
      }
    }
  }
  let unit = rows.get("unit-tests").unwrap_or(@json.null)
  if suite == "schema" || suite == "generator" {
    if get_int(unit, "executed_tests").unwrap_or(0) <= 0 {
      return false
    }
  }
  let mut total = 0
  for _, row in rows {
    let count = get_int(row, "executed_tests").unwrap_or(0)
    if count > 0 && total > 2147483647 - count {
      return false
    }
    total = total + count
  }
  get_int(data, "executed_tests") == Some(total) && total > 0
}

///|
fn row_metadata_valid(row : @json.Json) -> Bool {
  let command = get_array(row, "command")
  if command.is_empty() {
    return false
  }
  for arg in command {
    match arg {
      String(_) => ()
      _ => return false
    }
  }
  @path.Path(get_string(row, "working_directory")).is_absolute() &&
  get_string(row, "backend") != "" &&
  get_string(row, "mode") != "" &&
  safe_relative(get_string(row, "artifact")) &&
  hex_digest(get_string(row, "artifact_sha256"), 64)
}

///|
fn registered_negative_id(id : String) -> Bool {
  for
    folder in [
      "m1-identity", "m2-metadata", "m2-registry", "m3-value", "m3-value-composite",
      "m3-snapshot",
    ] {
    for backend in ["wasm-gc", "js", "native"] {
      if id.has_prefix(backend + "-" + folder + "-") {
        return true
      }
    }
  }
  false
}

///|
fn matrix_valid(rows : Map[String, @json.Json]) -> Bool {
  for backend in ["wasm-gc", "js", "native"] {
    for mode in ["check", "test-debug", "test-release", "build-release"] {
      let row = rows.get(backend + "-" + mode).unwrap_or(@json.null)
      if get_string(row, "status") != "PASS" ||
        get_int(row, "exit_code") != Some(0) {
        return false
      }
      if mode.has_prefix("test") &&
        get_int(row, "executed_tests").unwrap_or(0) <= 0 {
        return false
      }
    }
  }
  true
}

///|
fn required_suite_rows(suite : String) -> Array[String] {
  match suite {
    "schema" =>
      [
        "unit-tests", "validate-minimal", "validate-recursive", "validate-enum",
        "validate-generic-enum", "reject-invalid-unresolved", "reject-invalid-duplicate-key",
        "reject-infinite", "emit-ir-first", "emit-ir-second", "deterministic-ir",
      ]
    "generator" =>
      [
        "unit-tests", "moon-version", "moonc-version", "moonrun-version", "node-version",
        "cc-version", "format-generated", "generate-minimal", "generate-enum", "generate-generic-enum",
        "generate-recursive", "transaction-regenerate", "transaction-preserve-user-file",
        "check-clean", "check-drift-content", "check-drift-missing", "check-unowned-extra",
        "deterministic-first", "deterministic-second", "deterministic-generation",
      ]
    "external-module" =>
      [
        "generate-minimal", "generate-enum", "generate-generic-enum", "generate-recursive",
        "workspace-init", "workspace-sync", "format-consumer",
      ]
    "snapshot" =>
      [
        "format", "public-api", "api-baseline", "moon-version", "moonc-version",
        "toolchain-locked",
      ]
    "identity" | "metadata" | "registry" | "value" | "value-composite" =>
      [
        "format", "public-api", "api-baseline", "moon-version", "moonc-version",
        "toolchain-locked",
      ]
    "bench" => {
      let result = [
        "moon-version", "moonc-version", "moonrun-version", "node-version", "cc-version",
      ]
      for backend in ["wasm-gc", "js", "native"] {
        result.push("bench-" + backend)
        result.push(backend + "-benchmark-samples")
      }
      for name in ["validate-minimal", "generate-minimal"] {
        for index = 0; index < 5; index = index + 1 {
          result.push("tool-" + name + "-" + index.to_string())
        }
        result.push("tool-timing-" + name)
      }
      result
    }
    _ => []
  }
}

///|
fn safe_relative(path : String) -> Bool {
  if path == "" || path.has_prefix("/") || path.contains("\\") {
    return false
  }
  for part in path.split("/") {
    if part == "" || part == "." || part == ".." {
      return false
    }
  }
  true
}

///|
/// Internal linkage for strict validators used by release aggregation.
async fn validation_link(
  data : @json.Json,
  suite : String,
  root : String,
  directory : String,
) -> Bool {
  let path = safe_relative(directory)
  let loaded = load_report(directory + "/report.json")
  let diagnostics = negative_diagnostics(root, suite)
  let shape = suite_rows_exact(suite, data, diagnostics)
  let logs = logs_valid(data, directory)
  path && (shape || logs || report_binding_valid(data, loaded, committed=false))
}
