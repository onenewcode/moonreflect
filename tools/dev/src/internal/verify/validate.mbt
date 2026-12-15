///|
priv struct SeparateResult {
  code : Int32
  stdout : Bytes
  stderr : Bytes
}

///|
priv struct ValidateContext {
  root : String
  evidence : String
  mode : String
  records : Array[@json.Json]
  runner : async (Array[String], String, Map[String, String], Array[String]) -> SeparateResult
  which_moon : async () -> String?
  build_override : (async (String, String) -> String)?
}

///|
fn pad3(n : Int32) -> String {
  let s = n.to_string()
  if s.length() >= 3 {
    s
  } else {
    "0".repeat(3 - s.length()) + s
  }
}

///|
async fn default_runner(
  argv : Array[String],
  cwd : String,
  env_set : Map[String, String],
  env_unset : Array[String],
) -> SeparateResult {
  if argv.is_empty() {
    fail("empty command")
  }
  let rest : Array[String] = []
  for i = 1; i < argv.length(); i = i + 1 {
    rest.push(argv[i])
  }
  let environment = @env.get_env_vars()
  match @env.get_env_var("MOONREFLECT_TOOLCHAIN_BIN") {
    Some(bin) =>
      environment.set(
        "PATH",
        bin +
        @path.delimiter.to_string() +
        @env.get_env_var("PATH").unwrap_or(""),
      )
    None => ()
  }
  for key in env_unset {
    environment.remove(key)
  }
  for key, value in env_set {
    environment.set(key, value)
  }
  let program = if argv[0] == "moon" {
    @host.executable_path("moon").unwrap_or("moon")
  } else {
    argv[0]
  }
  let result = @async.with_timeout(600000, async fn() {
    @process.run(
      program,
      rest[:],
      cwd~,
      stdout=Collect,
      stderr=Collect,
      inherit_env=false,
      extra_env=environment,
      cancel_handler=@process.hard_cancel(),
      accepted_exit_code=fn(_) { true },
    )
  })
  {
    code: result.exit_code,
    stdout: result.stdout_binary(),
    stderr: result.stderr_binary(),
  }
}

///|
fn make_validate_context(
  root : String,
  evidence : String,
  mode : String,
  runner~ : async (Array[String], String, Map[String, String], Array[String]) -> SeparateResult = default_runner,
  which_moon~ : async () -> String? = async fn() {
    @host.executable_path("moon")
  },
  build_override~ : (async (String, String) -> String)? = None,
) -> ValidateContext {
  { root, evidence, mode, records: [], runner, which_moon, build_override, }
}

///|
fn is_registered_member(module_name : String) -> Bool {
  module_name == "runtime" ||
  module_name == "tests" ||
  module_name == "tools/gen" ||
  module_name == "tools/dev"
}

///|
async fn walk_packages(
  member_dir : String,
  current_dir : String,
  rel_prefix : String,
  out : Array[String],
) -> Unit {
  let entries = @fs.readdir(current_dir, include_hidden=true)
  entries.sort()
  let subdirs : Array[(String, String)] = []
  for name in entries {
    let full = current_dir + "/" + name
    let kind = @fs.kind(full, follow_symlink=false)
    if kind is SymLink {
      if !name.has_prefix(".") && name != "_build" {
        fail("Symlink in source tree: " + current_dir)
      }
      continue
    }
    if kind is Directory {
      if !name.has_prefix(".") && name != "_build" {
        let next_rel = if rel_prefix == "" {
          name
        } else {
          rel_prefix + "/" + name
        }
        subdirs.push((full, next_rel))
      }
    } else if name == "moon.pkg" {
      if !(kind is Regular) {
        fail("Invalid package manifest in " + current_dir)
      }
      out.push(rel_prefix)
    }
  }
  for sub in subdirs {
    walk_packages(member_dir, sub.0, sub.1, out)
  }
}

///|
async fn discover_packages(
  root : String,
  module_name : String,
) -> Array[String] {
  if !is_registered_member(module_name) {
    fail("Unregistered workspace member")
  }
  let member_dir = root + "/" + module_name
  let source = member_dir + "/src"
  let source_ok = try (@fs.kind(source, follow_symlink=false) is Directory) catch {
    _ => false
  }
  if !source_ok {
    fail("Invalid source root in " + module_name)
  }
  let result : Array[String] = []
  walk_packages(member_dir, source, "src", result)
  result.sort()
  if result.is_empty() {
    fail("No source packages in " + module_name)
  }
  result
}

///|
fn moon_test_command(argv : Array[String]) -> Bool {
  if argv.is_empty() {
    return false
  }
  let base = @path.Path(argv[0]).basename().to_owned().to_lower()
  if base != "moon" && base != "moon.exe" {
    return false
  }
  let mut index = 1
  while index < argv.length() {
    let arg = argv[index]
    if arg == "-C" ||
      arg == "--target-dir" ||
      arg == "-Z" ||
      arg == "--unstable-feature" {
      index = index + 2
    } else if arg.has_prefix("-") {
      index = index + 1
    } else {
      return arg == "test"
    }
  }
  false
}

///|
fn parse_summary_line(line : String) -> (Int32, Int32, Int32)? {
  if !line.has_prefix("Total tests: ") {
    return None
  }
  let rest = line[13:].to_owned()
  let parts = rest.split(", ").collect()
  if parts.length() != 3 {
    return None
  }
  let total = match @host.parse_decimal(parts[0]) {
    Some(n) => n
    None => return None
  }
  let passed_part = parts[1].to_owned()
  if !passed_part.has_prefix("passed: ") {
    return None
  }
  let passed = match @host.parse_decimal(passed_part[8:]) {
    Some(n) => n
    None => return None
  }
  let failed_part = parts[2].to_owned()
  if !failed_part.has_prefix("failed: ") {
    return None
  }
  let failed_str = failed_part[8:].to_owned()
  let failed_digits = if failed_str.has_suffix(".") {
    failed_str[:failed_str.length() - 1]
  } else {
    failed_str[:]
  }
  let failed = match @host.parse_decimal(failed_digits) {
    Some(n) => n
    None => return None
  }
  Some((total, passed, failed))
}

///|
fn analyze_test_summaries(
  argv : Array[String],
  text : String,
) -> (Int32, Bool, Bool, Array[(Int32, Int32, Int32)]) {
  let summary_lines : Array[String] = []
  for raw in text.split("\n") {
    let trimmed = raw.to_owned().trim(chars=" \t\r").to_owned()
    if trimmed.has_prefix("Total tests:") {
      summary_lines.push(trimmed)
    }
  }
  let counts : Array[(Int32, Int32, Int32)] = []
  for line in summary_lines {
    match parse_summary_line(line) {
      Some(triple) => counts.push(triple)
      None => ()
    }
  }
  let mut tests : Int32 = 0
  let mut all_passed = true
  for triple in counts {
    tests = tests + triple.0
    if triple.0 != triple.1 || triple.2 != 0 {
      all_passed = false
    }
  }
  let test_execution_required = moon_test_command(argv)
  let summaries_valid = counts.length() == summary_lines.length() &&
    all_passed &&
    (!test_execution_required || (!counts.is_empty() && tests > 0))
  (tests, summaries_valid, test_execution_required, counts)
}

///|
fn concat_bytes(a : Bytes, b : Bytes) -> Bytes {
  let out : Array[Byte] = Array(capacity=a.length() + b.length())
  for byte in a {
    out.push(byte)
  }
  for byte in b {
    out.push(byte)
  }
  Bytes::from_array(out)
}

///|
async fn run_cmd(
  ctx : ValidateContext,
  argv : Array[String],
  cwd~ : String = "",
  expected~ : Int32? = Some(0),
  env_set~ : Map[String, String] = Map([]),
  env_unset~ : Array[String] = [],
) -> SeparateResult {
  let actual_cwd = if cwd == "" { ctx.root } else { cwd }
  let result = (ctx.runner)(argv, actual_cwd, env_set, env_unset)
  let name = ctx.mode + "-" + pad3(ctx.records.length())
  @fs.write_binary(ctx.evidence + "/" + name + ".stdout.log", result.stdout)
  @fs.write_binary(ctx.evidence + "/" + name + ".stderr.log", result.stderr)
  let combined = concat_bytes(result.stdout, result.stderr)
  let text = @utf8.decode_lossy(combined[:])
  let (tests, summaries_valid, test_execution_required, counts) = analyze_test_summaries(
    argv, text,
  )
  let counts_json : Array[@json.Json] = []
  for triple in counts {
    counts_json.push(
      @json.Json::array([
        @host.json_int(triple.0),
        @host.json_int(triple.1),
        @host.json_int(triple.2),
      ]),
    )
  }
  let expected_json = match expected {
    Some(e) => @host.json_int(e)
    None => @json.null
  }
  let row = @host.json_object([
    ("argv", @host.strings_json(argv)),
    ("cwd", @host.json_string(actual_cwd)),
    ("exit_code", @host.json_int(result.code)),
    ("expected_exit_code", expected_json),
    ("tests", @host.json_int(tests)),
    ("summaries_valid", @json.Json::boolean(summaries_valid)),
    ("test_execution_required", @json.Json::boolean(test_execution_required)),
    ("test_summaries", @json.Json::array(counts_json)),
    ("stdout", @host.json_string(name + ".stdout.log")),
    ("stderr", @host.json_string(name + ".stderr.log")),
    ("stdout_sha256", @host.json_string(@host.sha256_hex(result.stdout))),
    ("stderr_sha256", @host.json_string(@host.sha256_hex(result.stderr))),
  ])
  ctx.records.push(row)
  let preview_len = if argv.length() < 6 { argv.length() } else { 6 }
  let preview = argv[:preview_len].to_owned().join(" ")
  println(
    name +
    ": exit=" +
    result.code.to_string() +
    " tests=" +
    tests.to_string() +
    " " +
    preview,
  )
  if !summaries_valid {
    fail("Invalid test execution evidence: " + argv.join(" "))
  }
  match expected {
    Some(exp) if result.code != exp =>
      fail(
        "Command exited with " +
        result.code.to_string() +
        ", expected " +
        exp.to_string() +
        ": " +
        argv.join(" "),
      )
    _ => ()
  }
  result
}

///|
async fn build_artifact(
  ctx : ValidateContext,
  module_name : String,
  identity : String,
) -> String {
  match ctx.build_override {
    Some(f) => return f(module_name, identity)
    None => ()
  }
  let result = run_cmd(ctx, [
    "moon", "-C", module_name, "build", "src/cmd/main", "--target", "native", "--release",
    "--deny-warn", "--output-json",
  ])
  let output = @utf8.decode_lossy(result.stdout[:])
  let artifacts : Array[String] = []
  for line in output.split("\n") {
    let parsed = @json.parse(line.to_owned()) catch { _ => @json.null }
    if @host.get_string(parsed, "$message_type") == "artifact" &&
      @host.get_string(parsed, "package") == identity &&
      @host.get_string(parsed, "target_backend") == "native" {
      artifacts.push(@host.get_string(parsed, "path"))
    }
  }
  if artifacts.length() != 1 ||
    !@path.Path(artifacts[0]).is_absolute() ||
    !(@fs.can_execute(artifacts[0]) catch { _ => false }) {
    fail(
      "Expected exactly one executable native artifact with an absolute path",
    )
  }
  artifacts[0]
}

///|
async fn validate_matrix(ctx : ValidateContext) -> Unit {
  for module_name in ["tools/dev", "tools/gen"] {
    let selected = discover_packages(ctx.root, module_name)
    let fmt_args = ["moon", "-C", module_name, "fmt", "--check"]
    fmt_args.append(selected)
    ignore(run_cmd(ctx, fmt_args))
    let check_args = ["moon", "-C", module_name, "check"]
    check_args.append(selected)
    check_args.append(["--target", "native", "--deny-warn", "--no-mbti"])
    ignore(run_cmd(ctx, check_args))
    for release in [false, true] {
      let test_args = ["moon", "-C", module_name, "test"]
      test_args.append(selected)
      test_args.append(["--target", "native", "--deny-warn"])
      if release {
        test_args.push("--release")
      }
      ignore(run_cmd(ctx, test_args))
    }
    let build_args = ["moon", "-C", module_name, "build"]
    build_args.append(selected)
    build_args.append(["--target", "native", "--release", "--deny-warn"])
    ignore(run_cmd(ctx, build_args))
  }
  for module_name in ["runtime", "tests"] {
    let selected = discover_packages(ctx.root, module_name)
    for backend in ["wasm-gc", "js", "native"] {
      let steps : Array[(String, Bool)] = [
        ("check", false),
        ("test", false),
        ("test", true),
        ("build", true),
      ]
      for step in steps {
        let args = ["moon", "-C", module_name, step.0]
        args.append(selected)
        args.append(["--target", backend, "--deny-warn"])
        if step.1 {
          args.push("--release")
        }
        if step.0 == "check" {
          args.push("--no-mbti")
        }
        ignore(run_cmd(ctx, args))
      }
    }
  }
  ignore(run_cmd(ctx, ["git", "diff", "--check"]))
}

///|
async fn validate_suites(ctx : ValidateContext) -> Unit {
  let suites = [
    "identity", "metadata", "registry", "value", "value-composite", "snapshot", "schema",
    "generator", "external-module", "bench",
  ]
  for suite in suites {
    ignore(
      run_cmd(ctx, [
        "moon", "-C", "tools/dev", "run", "src/cmd/main", "--target", "native", "--",
        suite,
      ]),
    )
    let report_path = ctx.root + "/_build/evidence/" + suite + "/report.json"
    let report = @json.parse(
      @utf8.decode_lossy(@fs.read_binary(report_path)[:]),
    )
    let status = @host.get_string(report, "status")
    let catalog_validation = @host.get_string(report, "catalog_validation")
    let executed = @host.get_int(report, "executed_tests").unwrap_or(0)
    if status != "PASS" || catalog_validation != "PASS" || executed <= 0 {
      fail("Suite did not pass with executed tests: " + suite)
    }
  }
}

///|
fn check_protocol(
  result : SeparateResult,
  expected : Int32,
  stdout : Bytes,
  stderr : Bytes,
) -> Unit raise {
  if result.code != expected {
    fail("CLI protocol exit code differs")
  }
  if result.stdout != stdout {
    fail("CLI protocol stdout differs")
  }
  if result.stderr != stderr {
    fail("CLI protocol stderr differs")
  }
}

///|
async fn validate_forward(ctx : ValidateContext) -> Unit {
  let gen = build_artifact(
    ctx, "tools/gen", "onenewcode/moonreflect_gen/cmd/main",
  )
  let dev = build_artifact(ctx, "tools/dev", "moonreflect/dev/cmd/main")
  let cwd = ctx.evidence + "/moonreflect qa forward " + @async.now().to_string()
  @fs.mkdir(cwd, recursive=true, allow_existing=true)
  defer (@fs.remove(cwd, recursive=true) catch { _ => () })
  let fixture = @fs.read_binary(
    ctx.root + "/tests/fixtures/schema/minimal.json",
  )
  @fs.write_binary(cwd + "/schema input.json", fixture)
  let choose : Bytes = b"choose exactly one of --validate, --emit-ir or --out; --check requires --out\n"
  let cases : Array[(Array[String], Int32, Bytes, Bytes)] = [
    ([], 2, b"", b"at least one --schema is required\n"),
    (["--schema"], 2, b"", b"missing --schema value\n"),
    (["--wat"], 2, b"", b"unknown argument --wat\n"),
    (["--schema", "schema input.json"], 2, b"", choose),
    (
      ["--schema", "schema input.json", "--validate", "--out", "out"],
      2,
      b"",
      choose,
    ),
    (
      ["--schema", "missing.json", "--validate"],
      2,
      b"",
      b"InvalidSchema in missing.json at : cannot stat schema input\n",
    ),
    (
      ["--schema", "schema input.json", "--validate"],
      0,
      b"schema: PASS declarations=2 roots=2 instances=2\n",
      b"",
    ),
    (
      ["--schema", "schema input.json", "--emit-ir", "ir/output.json"],
      0,
      b"",
      b"",
    ),
    (
      ["--schema", "schema input.json", "--out", "out"],
      0,
      b"generate: PASS\n",
      b"",
    ),
    (
      ["--schema", "schema input.json", "--out", "out", "--check"],
      0,
      b"check: PASS\n",
      b"",
    ),
  ]
  for c in cases {
    let (args, expected, stdout, stderr) = c
    let direct_argv = [gen]
    direct_argv.append(args)
    let direct = run_cmd(ctx, direct_argv, cwd~, expected=Some(expected))
    check_protocol(direct, expected, stdout, stderr)
    let fwd_argv = [dev, "gen"]
    fwd_argv.append(args)
    let forwarded = run_cmd(ctx, fwd_argv, cwd~, expected=Some(expected))
    check_protocol(forwarded, expected, stdout, stderr)
    if direct.code != forwarded.code ||
      direct.stdout != forwarded.stdout ||
      direct.stderr != forwarded.stderr {
      fail("Forwarded process differs")
    }
  }
  @fs.write_binary(cwd + "/out/types.generated.mbt", b"drift")
  let drift_args = ["--schema", "schema input.json", "--out", "out", "--check"]
  let direct_drift_argv = [gen]
  direct_drift_argv.append(drift_args)
  let direct_drift = run_cmd(ctx, direct_drift_argv, cwd~, expected=Some(1))
  check_protocol(direct_drift, 1, b"", b"drift: types.generated.mbt\n")
  let fwd_drift_argv = [dev, "gen"]
  fwd_drift_argv.append(drift_args)
  let fwd_drift = run_cmd(ctx, fwd_drift_argv, cwd~, expected=Some(1))
  check_protocol(fwd_drift, 1, b"", b"drift: types.generated.mbt\n")
  if direct_drift.stdout != fwd_drift.stdout ||
    direct_drift.stderr != fwd_drift.stderr {
    fail("Forwarded drift streams differ")
  }
  @fs.mkdir(cwd + "/blocked", recursive=true, allow_existing=true)
  @fs.write_binary(cwd + "/blocked/types.generated.mbt", b"unowned\n")
  let extra_cases : Array[(Array[String], Bytes)] = [
    (["--out"], b"missing --out value\n"),
    (["--emit-ir"], b"missing --emit-ir value\n"),
    (["--schema", "schema input.json", "--validate", "--check"], choose),
    (
      [
        "--schema", "schema input.json", "--validate", "--emit-ir", "unused.json",
      ],
      choose,
    ),
    (
      ["--schema", "schema input.json", "--out", "blocked"],
      b"cannot write output: InvalidSchema at output: refusing to overwrite unowned file: types.generated.mbt\n",
    ),
  ]
  for c in extra_cases {
    let (args, stderr) = c
    let direct_argv = [gen]
    direct_argv.append(args)
    let direct = run_cmd(ctx, direct_argv, cwd~, expected=Some(2))
    check_protocol(direct, 2, b"", stderr)
    let fwd_argv = [dev, "gen"]
    fwd_argv.append(args)
    let forwarded = run_cmd(ctx, fwd_argv, cwd~, expected=Some(2))
    check_protocol(forwarded, 2, b"", stderr)
    if direct.code != forwarded.code ||
      direct.stdout != forwarded.stdout ||
      direct.stderr != forwarded.stderr {
      fail("Forwarded error process differs")
    }
  }
  let blocked_content = @utf8.decode_lossy(
    @fs.read_binary(cwd + "/blocked/types.generated.mbt")[:],
  )
  if blocked_content != "unowned\n" {
    fail("Ownership rejection modified input")
  }
  let assertions = @host.json_object([
    ("pairs", @host.json_int(11)),
    ("processes", @host.json_int(22)),
    ("cwd_with_spaces", @json.Json::boolean(true)),
    ("equal_streams", @json.Json::boolean(true)),
    ("additional_pairs", @host.json_int(5)),
    ("additional_processes", @host.json_int(10)),
    ("independent_protocol", @json.Json::boolean(true)),
    ("gen_sha256", @host.json_string(@host.sha256_hex(@fs.read_binary(gen)))),
    ("dev_sha256", @host.json_string(@host.sha256_hex(@fs.read_binary(dev)))),
  ])
  @fs.write_binary(
    ctx.evidence + "/forward-assertions.json",
    @utf8.encode(assertions.stringify(indent=2) + "\n"),
  )
}

///|
async fn validate_reproduce(ctx : ValidateContext) -> Unit {
  for suite in ["release", "clean-clone"] {
    ignore(
      run_cmd(ctx, [
        "moon", "-C", "tools/dev", "run", "src/cmd/main", "--target", "native", "--",
        suite,
      ]),
    )
  }
}

///|
fn is_proof_enabled_manifest(text : String) -> Bool {
  for raw in text.split("\n") {
    let line = raw.to_owned().trim(chars="\r").to_owned()
    if !line.has_prefix("proof_enabled") {
      continue
    }
    let after_key = line[13:].to_owned().trim_start(chars=" \t").to_owned()
    if !after_key.has_prefix("=") {
      continue
    }
    let after_eq = after_key[1:].to_owned().trim(chars=" \t").to_owned()
    if after_eq == "true" {
      return true
    }
  }
  false
}

///|
async fn collect_proof_reports(dir : String, out : Array[String]) -> Unit {
  let exists = @fs.exists(dir)
  if !exists {
    return
  }
  let entries = @fs.readdir(dir, include_hidden=true)
  entries.sort()
  for name in entries {
    let full = dir + "/" + name
    let kind = @fs.kind(full, follow_symlink=false)
    if kind is Directory {
      collect_proof_reports(full, out)
    } else if kind is Regular && name.has_suffix(".proof.json") {
      out.push(full)
    }
  }
}

///|
async fn validate_prove(ctx : ValidateContext) -> Unit {
  let moon_path = match (ctx.which_moon)() {
    Some(p) => @fs.realpath(p) catch { _ => p }
    None => fail("Missing pinned machine-integer prelude")
  }
  let selected : Array[(String, String)] = []
  for module_name in ["runtime", "tools/gen"] {
    let pkgs = discover_packages(ctx.root, module_name)
    for pkg in pkgs {
      let manifest = @utf8.decode_lossy(
        @fs.read_binary(ctx.root + "/" + module_name + "/" + pkg + "/moon.pkg")[:],
      )
      if is_proof_enabled_manifest(manifest) {
        selected.push((module_name, pkg))
      }
    }
  }
  if selected.is_empty() {
    fail("No proof-enabled packages; zero selected targets cannot pass")
  }
  let machine = @path.Path(moon_path).dirname().dirname().to_string() +
    "/lib/prelude_proof_machine_int"
  let prelude_ok = try (
    @fs.kind(machine + "/moonbit_builtin_prelude.mlw", follow_symlink=true)
    is Regular
  ) catch {
    _ => false
  }
  if !prelude_ok {
    fail("Missing pinned machine-integer prelude")
  }
  let results : Array[@json.Json] = []
  let mut all_pass = true
  let proof_root = ctx.evidence + "/proofs-" + @async.now().to_string()
  for prelude in ["math", "machine"] {
    for pair in selected {
      let (module_name, pkg) = pair
      let target = proof_root + "/" + prelude + "/" + module_name + "/" + pkg
      let argv = [
        "moon", "-C", module_name, "prove", pkg, "--deny-warn", "--output-json",
        "--target-dir", target,
      ]
      let env_set : Map[String, String] = Map([])
      let env_unset : Array[String] = []
      if prelude == "machine" {
        env_set.set("MOON_PROVE_PRELUDE_OVERRIDE", machine)
      } else {
        env_unset.push("MOON_PROVE_PRELUDE_OVERRIDE")
      }
      let result = run_cmd(ctx, argv, expected=None, env_set~, env_unset~)
      let report_paths : Array[String] = []
      collect_proof_reports(target, report_paths)
      report_paths.sort()
      let reports_json : Array[@json.Json] = []
      let parsed_reports : Array[@json.Json] = []
      for path in report_paths {
        let bytes = @fs.read_binary(path)
        let value = @json.parse(@utf8.decode_lossy(bytes[:]))
        parsed_reports.push(value)
        reports_json.push(
          @host.json_object([
            ("path", @host.json_string(path)),
            ("sha256", @host.json_string(@host.sha256_hex(bytes))),
            ("report", value),
          ]),
        )
      }
      let mut valid = parsed_reports.length() == 1 && result.code == 0
      if valid {
        let value = parsed_reports[0]
        let summary = @host.get_value(value, "summary")
        let valid_count = @host.get_int(summary, "valid").unwrap_or(0)
        let mut no_bad = true
        for
          key in [
            "invalid", "timeout", "oom", "step_limit", "unknown", "failure",
          ] {
          if @host.get_int(summary, key) != Some(0) {
            no_bad = false
          }
        }
        valid = @host.get_string(value, "result") == "success" &&
          valid_count > 0 &&
          no_bad
      }
      if !valid {
        all_pass = false
      }
      results.push(
        @host.json_object([
          ("module", @host.json_string(module_name)),
          ("package", @host.json_string(pkg)),
          ("prelude", @host.json_string(prelude)),
          ("exit_code", @host.json_int(result.code)),
          (
            "status",
            @host.json_string(if valid { "PASS" } else { "NOT PROVED" }),
          ),
          ("reports", @json.Json::array(reports_json)),
        ]),
      )
    }
  }
  let selected_json : Array[@json.Json] = []
  for pair in selected {
    selected_json.push(
      @json.Json::array([@host.json_string(pair.0), @host.json_string(pair.1)]),
    )
  }
  let prove_results = @host.json_object([
    ("status", @host.json_string(if all_pass { "PASS" } else { "NOT PROVED" })),
    ("selected_packages", @json.Json::array(selected_json)),
    ("results", @json.Json::array(results)),
    (
      "scope",
      @host.json_string(
        "Actual enabled local kernels only; does not close the seven complete framework obligations",
      ),
    ),
  ])
  @fs.write_binary(
    ctx.evidence + "/prove-results.json",
    @utf8.encode(prove_results.stringify(indent=2) + "\n"),
  )
  if !all_pass {
    fail(
      "One or more actual enabled package proofs failed or emitted zero goals",
    )
  }
}

///|
async fn run_validate_mode(
  root : String,
  evidence_dir : String,
  mode : String,
) -> Int32 {
  let resolved_evidence = @path.Path(evidence_dir).resolve().to_string()
  @fs.mkdir(resolved_evidence, recursive=true, allow_existing=true)
  let ctx = make_validate_context(root, resolved_evidence, mode)
  let commands_path = resolved_evidence + "/" + mode + "-commands.json"
  if @fs.exists(commands_path) {
    let existing = @json.parse(
      @utf8.decode_lossy(@fs.read_binary(commands_path)[:]),
    )
    match existing {
      Array(items) => ctx.records.append(items)
      _ => ()
    }
  }
  let exit_code : Int32 = try {
    match mode {
      "matrix" => validate_matrix(ctx)
      "suites" => validate_suites(ctx)
      "forward" => validate_forward(ctx)
      "reproduce" => validate_reproduce(ctx)
      "prove" => validate_prove(ctx)
      _ => fail("unknown validate mode: " + mode)
    }
    0
  } catch {
    error => {
      println(error.to_string())
      1
    }
  }
  @fs.write_binary(
    commands_path,
    @utf8.encode(@json.Json::array(ctx.records).stringify(indent=2) + "\n"),
  ) catch {
    _ => ()
  }
  exit_code
}
