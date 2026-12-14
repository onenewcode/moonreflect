///|
/// Validates toolchain and host metadata recorded in a native report. Requires
/// successful version commands, the exact pinned moon/moonc/moonrun versions,
/// and the pinned core `moon.mod` and builtin interface SHA256 values. Node and
/// the native compiler must have nonempty successful version observations.
/// Missing or mismatched metadata returns false without changing the input.
pub fn execution_metadata_valid(data : @json.Json) -> Bool {
  let versions = @host.get_value(data, "toolchain")
  for name in ["moon", "moonc", "moonrun", "node", "cc"] {
    let row = @host.get_value(versions, name)
    if @host.get_int(row, "exit_code") != Some(0) ||
      @host.get_string(row, "output") == "" {
      return false
    }
    if @host.get_array(row, "command").is_empty() {
      return false
    }
  }
  let stdlib = @host.get_value(data, "stdlib")
  @host.get_string(@host.get_value(versions, "moon"), "output") ==
  "moon 0.1.20261207 (454d7df 2026-12-07)" &&
  @host.get_string(@host.get_value(versions, "moonc"), "output") ==
  "v1.0.0-rc2+ca74ebe6d (2026-12-04)" &&
  @host.get_string(@host.get_value(versions, "moonrun"), "output") ==
  "moonrun 0.1.20261207 (454d7df 2026-12-07)" &&
  @host.get_string(stdlib, "moon.mod") ==
  "530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd" &&
  @host.get_string(stdlib, "builtin/pkg.generated.mbti") ==
  "2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc" &&
  @host.get_string(data, "platform") != "" &&
  @host.decimal_text(@host.get_string(data, "started_unix_ms"))
}

///|
/// Indexes successful report rows only when each exit code equals its catalog-supplied expectation; rejects duplicate, unknown, malformed or failed rows.
pub fn indexed_rows(
  data : @json.Json,
  expected_codes : Map[String, Int32],
) -> Map[String, @json.Json]? {
  let rows = @host.get_array(data, "results")
  if rows.is_empty() {
    return None
  }
  let indexed : Map[String, @json.Json] = Map([])
  for row in rows {
    let id = @host.get_string(row, "scenario_id")
    if id == "" ||
      indexed.contains(id) ||
      @host.get_string(row, "status") != "PASS" {
      return None
    }
    let code = @host.get_int(row, "exit_code")
    let expected = @host.get_int(row, "expected_exit_code")
    let tests = @host.get_int(row, "executed_tests").unwrap_or(-1)
    if tests < 0 {
      return None
    }
    let required = expected_codes.get(id)
    if required is None || code != required || expected != required {
      return None
    }
    let diagnostic = @host.get_string(row, "expected_compile_failure")
    if diagnostic != "" &&
      (required != Some(1) || @host.get_string(row, "mode") != "compile-fail") {
      return None
    }
    if !row_metadata_valid(row) {
      return None
    }
    indexed.set(id, row)
  }
  Some(indexed)
}

///|
/// Accepts a safe relative path only when every path component is not a symlink and the final entry is a regular file inside base. Missing entries return false.
pub async fn safe_artifact(base : String, relative : String) -> Bool {
  if !@host.safe_relative(relative) {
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
/// Loads JSON with duplicate-key rejection and preserved number spelling. Returns null for unreadable or malformed files.
pub async fn load_report(path : String) -> @json.Json {
  @json.parse(
    @fs.read_text(path),
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    _ => @json.null
  }
}

///|
/// Requires nonempty report rows, safe regular log paths, matching exact-byte SHA256, and every recorded diagnostic pattern matching its log. Does not decide suite completeness.
pub async fn logs_valid(data : @json.Json, directory : String) -> Bool {
  let rows = @host.get_array(data, "results")
  if rows.is_empty() {
    return false
  }
  for row in rows {
    let artifact = @host.get_string(row, "artifact")
    if !safe_artifact(directory, artifact) {
      return false
    }
    let digest = @host.get_string(row, "artifact_sha256")
    if !@host.hex_digest(digest, 64) ||
      @host.sha256_hex(@fs.read_binary(directory + "/" + artifact)) != digest {
      return false
    }
    let diagnostic = @host.get_string(row, "expected_compile_failure")
    if diagnostic != "" &&
      !@host.diagnostic_matches(
        diagnostic,
        @utf8.decode_lossy(@fs.read_binary(directory + "/" + artifact)),
      ) {
      return false
    }
  }
  true
}

///|
/// Checks a nonempty string argv, absolute cwd, nonempty backend/mode, safe log path, and lowercase SHA256. Exit expectations are checked separately.
pub fn row_metadata_valid(row : @json.Json) -> Bool {
  let command = @host.get_array(row, "command")
  if command.is_empty() {
    return false
  }
  for arg in command {
    match arg {
      String(_) => ()
      _ => return false
    }
  }
  @path.Path(@host.get_string(row, "working_directory")).is_absolute() &&
  @host.get_string(row, "backend") != "" &&
  @host.get_string(row, "mode") != "" &&
  @host.safe_relative(@host.get_string(row, "artifact")) &&
  @host.hex_digest(@host.get_string(row, "artifact_sha256"), 64)
}

///|
/// Requires all three backend check/debug-test/release-test/release-build rows to pass with exit zero, and positive executed counts on both test modes. Extra rows are checked by the caller.
pub fn matrix_valid(rows : Map[String, @json.Json]) -> Bool {
  for backend in ["wasm-gc", "js", "native"] {
    for mode in ["check", "test-debug", "test-release", "build-release"] {
      let row = rows.get(backend + "-" + mode).unwrap_or(@json.null)
      if @host.get_string(row, "status") != "PASS" ||
        @host.get_int(row, "exit_code") != Some(0) {
        return false
      }
      if mode.has_prefix("test") &&
        @host.get_int(row, "executed_tests").unwrap_or(0) <= 0 {
        return false
      }
    }
  }
  true
}
