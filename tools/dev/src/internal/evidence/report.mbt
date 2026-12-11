///|
/// Mutable evidence accumulator bound to a repository HEAD and exact source bytes.
/// Its private state retains command rows and metadata until saved; callers use
/// methods to record observations and treat returned JSON as read-only.
struct Report {
  root : String
  evidence : String
  suite : String
  revision : String
  contract : String
  candidate : String
  manifest : @json.Json
  state : String
  metadata : @json.Json
  rows : Array[@json.Json]
  extra : Map[String, @json.Json]
  mut success : Bool
  mut tests : Int32
}

///|
/// Creates a candidate-bound report and evidence directory, recording actual toolchain metadata. Reports stay draft until their source binding matches HEAD.
pub async fn make_report(
  root : String,
  evidence : String,
  suite : String,
) -> Report {
  let root = @fs.realpath(root)
  @fs.mkdir(evidence, recursive=true, allow_existing=true)
  let evidence = @fs.realpath(evidence)
  let revision = @host.command(root, ["git", "rev-parse", "HEAD"])
  let (candidate, manifest) = candidate_binding(root)
  let valid_manifest = manifest_digest(manifest) == Some(candidate)
  let source_revision = revision.output.trim().to_owned()
  let committed = committed_binding(root, source_revision)
  let metadata = execution_metadata(root)
  {
    root,
    evidence,
    suite,
    revision: source_revision,
    contract: @host.sha256_hex(@fs.read_binary(root + "/spec/contract.md")),
    candidate,
    manifest,
    state: if committed == candidate {
      "committed"
    } else {
      "draft-worktree"
    },
    metadata,
    rows: [],
    extra: Map([]),
    success: revision.code == 0 &&
    valid_manifest &&
    execution_metadata_valid(metadata),
    tests: 0,
  }
}

///|
/// Returns the current JSON report, including candidate binding and rows; internal callers treat returned collections as read-only.
pub fn Report::data(self : Report) -> @json.Json {
  let data = @host.json_object([
    ("format_version", @host.json_int(2)),
    ("scope", @host.json_string(self.suite)),
    ("source_revision", @host.json_string(self.revision)),
    ("contract_revision", @host.json_string(self.contract)),
    ("candidate_sha256", @host.json_string(self.candidate)),
    ("candidate_manifest", self.manifest),
    ("candidate_state", @host.json_string(self.state)),
    ("execution_metadata", self.metadata),
    ("finished_unix_ms", @host.json_string(@env.now().to_string())),
    ("status", @host.json_string(if self.success { "PASS" } else { "FAIL" })),
    ("executed_tests", @host.json_int(self.tests)),
    ("results", @json.Json::array(self.rows)),
  ])
  match data {
    Object(map) =>
      for key, value in self.extra {
        map.set(key, value)
      }
    _ => ()
  }
  data
}

///|
/// Writes the current report to report.json; filesystem failures propagate. Suite completeness is validated by the caller before aggregation.
pub async fn Report::save(self : Report) -> Unit {
  @fs.write_text(
    self.evidence + "/report.json",
    self.data().stringify(indent=2) + "\n",
  )
}

///|
/// Executes argv and records exact logs, exit expectations, diagnostics and verified test counts. Any mismatch permanently marks this report failed.
pub async fn Report::run(
  self : Report,
  id : String,
  args : Array[String],
  cwd? : String,
  backend~ : String = "host",
  mode~ : String = "tool",
  expected~ : Int32 = 0,
  tests~ : Bool = false,
  contains~ : String = "",
  diagnostic~ : String = "",
  overrides~ : Map[String, String] = Map([]),
) -> @host.CommandResult {
  let directory = cwd.unwrap_or(self.root)
  let result = @host.command(directory, args, overrides~)
  let (count, valid_counts) = @host.test_counts(result.output)
  let mut ok = result.code == expected
  if diagnostic != "" {
    ok = ok &&
      expected == 1 &&
      @host.diagnostic_matches(diagnostic, result.output)
  }
  ok = ok && (contains == "" || result.output.contains(contains))
  if tests {
    ok = ok && valid_counts
  }
  let log = id + ".log"
  @fs.write_binary(self.evidence + "/" + log, result.bytes)
  let digest = @host.sha256_hex(result.bytes)
  self.rows.push(
    @host.json_object([
      ("scenario_id", @host.json_string(id)),
      ("requirement_ids", @host.strings_json(["RF-BE-01", "RF-AGENT-01"])),
      ("command", @host.strings_json(args)),
      ("working_directory", @host.json_string(directory)),
      ("backend", @host.json_string(backend)),
      ("mode", @host.json_string(mode)),
      ("exit_code", @host.json_int(result.code)),
      ("expected_exit_code", @host.json_int(expected)),
      ("expected_compile_failure", @host.json_string(diagnostic)),
      ("executed_tests", @host.json_int(if tests { count } else { 0 })),
      ("status", @host.json_string(if ok { "PASS" } else { "FAIL" })),
      ("artifact", @host.json_string(log)),
      ("artifact_sha256", @host.json_string(digest)),
    ]),
  )
  self.success = self.success && ok
  if tests {
    self.tests = self.tests + count
  }
  self.save()
  println(
    "\{self.suite}/\{id}: \{if ok { "PASS" } else { "FAIL" }} exit=\{result.code} tests=\{count}",
  )
  result
}

///|
/// Collects actual tool versions, C compiler command, host platform, selected environment, start time, and installed core hashes. Call execution_metadata_valid before trusting the result.
pub async fn execution_metadata(root : String) -> @json.Json {
  let versions : Array[(String, @json.Json)] = []
  for
    item in [
      ("moon", ["moon", "version"]),
      ("moonc", ["moonc", "-v"]),
      ("moonrun", ["moonrun", "--version"]),
      ("node", ["node", "--version"]),
      ("cc", @host.compiler_version_command()),
    ] {
    let result = @host.command(root, item.1)
    versions.push(
      (
        item.0,
        @host.json_object([
          ("command", @host.strings_json(item.1)),
          ("exit_code", @host.json_int(result.code)),
          ("output", @host.json_string(result.output.trim().to_owned())),
        ]),
      ),
    )
  }
  let library = match @host.executable_path("moon") {
    Some(installed) =>
      (@path.Path(installed).dirname().dirname() / @path.Path("lib/core")).to_string()
    None => ""
  }
  let stdlib : Array[(String, @json.Json)] = []
  for name in ["moon.mod", "builtin/pkg.generated.mbti"] {
    let path = library + "/" + name
    let digest = @host.sha256_hex(@fs.read_binary(path)) catch { _ => "" }
    stdlib.push((name, @host.json_string(digest)))
  }
  let platform = match @async.platform {
    Linux => "Linux"
    MacOS => "macOS"
    Windows => "Windows"
    @types.Platform::.. => "unknown"
  }
  let environment : Array[(String, @json.Json)] = []
  for
    key in [
      "MOONREFLECT_TOOLCHAIN_BIN", "MOONREFLECT_GENERATOR", "MOONREFLECT_DEV",
    ] {
    environment.push(
      (key, @host.json_string(@env.get_env_var(key).unwrap_or(""))),
    )
  }
  @host.json_object([
    ("started_unix_ms", @host.json_string(@env.now().to_string())),
    ("platform", @host.json_string(platform)),
    ("toolchain", @host.json_object(versions)),
    ("stdlib", @host.json_object(stdlib)),
    ("environment", @host.json_object(environment)),
  ])
}

///|
/// Records an internal assertion and optional verified child test count. Failure permanently marks the report failed.
pub async fn Report::compare(
  self : Report,
  id : String,
  ok : Bool,
  description : String,
  tests~ : Int32 = 0,
) -> Unit {
  let counts_valid = tests >= 0 && self.tests <= 2147483647 - tests
  let ok = ok && counts_valid
  let count = if counts_valid { tests } else { 0 }
  let log = id + ".log"
  @fs.write_text(self.evidence + "/" + log, description)
  self.rows.push(
    @host.json_object([
      ("scenario_id", @host.json_string(id)),
      ("command", @host.strings_json(["internal-comparison", id])),
      ("working_directory", @host.json_string(self.root)),
      ("backend", @host.json_string("host")),
      ("mode", @host.json_string("comparison")),
      ("exit_code", @host.json_int(if ok { 0 } else { 1 })),
      ("expected_exit_code", @host.json_int(0)),
      ("executed_tests", @host.json_int(count)),
      ("status", @host.json_string(if ok { "PASS" } else { "FAIL" })),
      ("artifact", @host.json_string(log)),
      ("artifact_sha256", @host.json_string(@host.sha256(description))),
    ]),
  )
  self.success = self.success && ok
  self.tests = self.tests + count
  self.save()
}

///|
/// Returns the absolute repository root bound when this report was created.
pub fn Report::root(self : Report) -> String {
  self.root
}

///|
/// Returns the absolute evidence directory retaining command logs.
pub fn Report::directory(self : Report) -> String {
  self.evidence
}

///|
/// Returns the exact Git HEAD recorded when this report was created.
pub fn Report::revision(self : Report) -> String {
  self.revision
}

///|
/// Returns true only while all observed assertions and command rows pass.
pub fn Report::succeeded(self : Report) -> Bool {
  self.success
}

///|
/// Permanently fails this report if the supplied requirement is false.
pub fn Report::require(self : Report, condition : Bool) -> Unit {
  self.success = self.success && condition
}

///|
/// Stores tool-specific JSON metadata; callers must not mutate retained JSON containers.
pub fn Report::set_extra(
  self : Report,
  key : String,
  value : @json.Json,
) -> Unit {
  self.extra.set(key, value)
}

///|
/// Reads tool-specific metadata or null if absent; callers treat returned JSON as read-only.
pub fn Report::extra(self : Report, key : String) -> @json.Json {
  self.extra.get(key).unwrap_or(@json.null)
}
