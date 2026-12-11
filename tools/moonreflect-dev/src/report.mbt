///|
priv struct Report {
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
async fn make_report(
  root : String,
  evidence : String,
  suite : String,
) -> Report {
  let root = @fs.realpath(root)
  @fs.mkdir(evidence, recursive=true, allow_existing=true)
  let evidence = @fs.realpath(evidence)
  let revision = command(root, ["git", "rev-parse", "HEAD"])
  let (candidate, manifest) = candidate_binding(root)
  ignore(manifest_digest(manifest))
  let source_revision = revision.output.trim().to_owned()
  let committed = committed_binding(root, source_revision)
  let metadata = execution_metadata(root)
  {
    root,
    evidence,
    suite,
    revision: source_revision,
    contract: sha256_hex(@fs.read_binary(root + "/spec/contract.md")),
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
    success: revision.code == 0 && execution_metadata_valid(metadata),
    tests: 0,
  }
}

///|
fn Report::data(self : Report) -> @json.Json {
  let data = json_object([
    ("format_version", json_int(2)),
    ("scope", json_string(self.suite)),
    ("source_revision", json_string(self.revision)),
    ("contract_revision", json_string(self.contract)),
    ("candidate_sha256", json_string(self.candidate)),
    ("candidate_manifest", self.manifest),
    ("candidate_state", json_string(self.state)),
    ("execution_metadata", self.metadata),
    ("finished_unix_ms", json_string(@env.now().to_string())),
    ("status", json_string(if self.success { "PASS" } else { "FAIL" })),
    ("executed_tests", json_int(self.tests)),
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
async fn Report::save(self : Report) -> Unit {
  ignore(validation_link(self.data(), self.suite, self.root, self.evidence))
  @fs.write_text(
    self.evidence + "/report.json",
    self.data().stringify(indent=2) + "\n",
  )
}

///|
async fn Report::run(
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
) -> CommandResult {
  let directory = cwd.unwrap_or(self.root)
  let result = command(directory, args, overrides~)
  let (count, valid_counts) = test_counts(result.output)
  let mut ok = result.code == expected
  if diagnostic != "" {
    ok = ok && expected == 1 && diagnostic_matches(diagnostic, result.output)
  }
  ok = ok && (contains == "" || result.output.contains(contains))
  if tests {
    ok = ok && valid_counts
  }
  let log = id + ".log"
  @fs.write_binary(self.evidence + "/" + log, result.bytes)
  let digest = sha256_hex(result.bytes)
  self.rows.push(
    json_object([
      ("scenario_id", json_string(id)),
      ("requirement_ids", strings_json(["RF-BE-01", "RF-AGENT-01"])),
      ("command", strings_json(args)),
      ("working_directory", json_string(directory)),
      ("backend", json_string(backend)),
      ("mode", json_string(mode)),
      ("exit_code", json_int(result.code)),
      ("expected_exit_code", json_int(expected)),
      ("expected_compile_failure", json_string(diagnostic)),
      ("executed_tests", json_int(if tests { count } else { 0 })),
      ("status", json_string(if ok { "PASS" } else { "FAIL" })),
      ("artifact", json_string(log)),
      ("artifact_sha256", json_string(digest)),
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
async fn execution_metadata(root : String) -> @json.Json {
  let versions : Array[(String, @json.Json)] = []
  for
    item in [
      ("moon", ["moon", "version"]),
      ("moonc", ["moonc", "-v"]),
      ("moonrun", ["moonrun", "--version"]),
      ("node", ["node", "--version"]),
      ("cc", compiler_version_command()),
    ] {
    let result = command(root, item.1)
    versions.push(
      (
        item.0,
        json_object([
          ("command", strings_json(item.1)),
          ("exit_code", json_int(result.code)),
          ("output", json_string(result.output.trim().to_owned())),
        ]),
      ),
    )
  }
  let library = match executable_path("moon") {
    Some(installed) =>
      (@path.Path(installed).dirname().dirname() / @path.Path("lib/core")).to_string()
    None => ""
  }
  let stdlib : Array[(String, @json.Json)] = []
  for name in ["moon.mod", "builtin/pkg.generated.mbti"] {
    let path = library + "/" + name
    let digest = sha256_hex(@fs.read_binary(path)) catch { _ => "" }
    stdlib.push((name, json_string(digest)))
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
    environment.push((key, json_string(@env.get_env_var(key).unwrap_or(""))))
  }
  json_object([
    ("started_unix_ms", json_string(@env.now().to_string())),
    ("platform", json_string(platform)),
    ("toolchain", json_object(versions)),
    ("stdlib", json_object(stdlib)),
    ("environment", json_object(environment)),
  ])
}

///|
async fn Report::compare(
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
    json_object([
      ("scenario_id", json_string(id)),
      ("command", strings_json(["internal-comparison", id])),
      ("working_directory", json_string(self.root)),
      ("backend", json_string("host")),
      ("mode", json_string("comparison")),
      ("exit_code", json_int(if ok { 0 } else { 1 })),
      ("expected_exit_code", json_int(0)),
      ("executed_tests", json_int(count)),
      ("status", json_string(if ok { "PASS" } else { "FAIL" })),
      ("artifact", json_string(log)),
      ("artifact_sha256", json_string(sha256(description))),
    ]),
  )
  self.success = self.success && ok
  self.tests = self.tests + count
  self.save()
}
