///|
/// Pinned core library interface digests per backend (`wasm-gc`, `native`, `js`).
/// Each entry holds `(builtin.mi, prelude.mi)` SHA-256 digests.
pub fn backend_interfaces() -> Array[(String, String, String)] {
  [
    (
      "wasm-gc", "7577b2b356f00beaa1319488aebd94faed34ccc1aab5916c85c300f97127a723",
      "60be93b71b6ec141df47f5b616f3fb5d55afb0a584bb547b9ad6a4265642e804",
    ),
    (
      "native", "e793801b2b4d2949c2da44120dfee0221754965598491f632938340c14a080ca",
      "c1d69da6ccca6b1be5f3d1d425820d3f6834469366e380416458fcb56e60d607",
    ),
    (
      "js", "fbf6bed5fa7971759e5a6e511db113d7ef66f94884c69f86fd8ec911a0d3bb68", "288cc3756b8255bebad60e910af58376aa5bbcb60e6e224e966185a43cb99294",
    ),
  ]
}

///|
/// Computes the lowercase SHA-256 hex digest of a file's raw bytes.
pub async fn file_digest(path : String) -> String {
  @host.sha256_hex(@fs.read_binary(path))
}

///|
/// Reads a UTF-8 text file from disk.
pub async fn read_text(path : String) -> String {
  @utf8.decode_lossy(@fs.read_binary(path)[:])
}

///|
/// Writes UTF-8 text to disk, creating parent directories if needed.
pub async fn write_text(path : String, content : String) -> Unit {
  let parent = @path.Path(path).dirname().to_string()
  if parent != "" && parent != "." {
    @fs.mkdir(parent, recursive=true, allow_existing=true)
  }
  @fs.write_binary(path, @utf8.encode(content))
}

///|
/// Collapses all ASCII whitespace runs into single spaces and trims ends.
pub fn normalize_ws(text : String) -> String {
  let out = StringBuilder()
  let mut in_ws = true
  for c in text {
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      if !in_ws {
        out.write_char(' ')
        in_ws = true
      }
    } else {
      out.write_char(c)
      in_ws = false
    }
  }
  let s = out.to_string()
  if s.has_suffix(" ") {
    s[:s.length() - 1].to_owned()
  } else {
    s
  }
}

///|
/// Resolves an executable on PATH (or MOONREFLECT_TOOLCHAIN_BIN), failing if missing.
pub async fn require_executable(name : String) -> String {
  match @host.executable_path(name) {
    Some(path) => path
    None => fail("missing proof tool: " + name)
  }
}

///|
/// Resolves the MoonBit core library root (`$MOON_HOME/lib/core` or relative to `moonc`).
pub async fn core_library() -> String {
  let root = match @env.get_env_var("MOON_HOME") {
    Some(home) if home != "" => @fs.realpath(home)
    _ => {
      let moonc = require_executable("moonc")
      @path.Path(moonc).dirname().dirname().to_string()
    }
  }
  root + "/lib/core"
}

///|
/// Resolves and checks the Z3 SMT solver executable (`$Z3PATH` or `z3`).
pub async fn solver_path() -> String {
  let program = match @env.get_env_var("Z3PATH") {
    Some(p) if p != "" => p
    _ => "z3"
  }
  let solver = require_executable(program)
  let res = @host.command(".", [solver, "--version"])
  if res.code != 0 || !res.output.trim().has_prefix("Z3 version ") {
    fail("unexpected Z3 version output: " + res.output.trim().to_owned())
  }
  solver
}

///|
/// Discharges a single SMT-LIB2 verification condition via Z3.
/// Requires feasible assumptions (`sat`) and no counterexample (`unsat`).
pub async fn discharge_smt(
  solver : String,
  output_dir : String,
  name : String,
  assumptions : Array[String],
  conclusion : String,
  prelude : String,
) -> @json.Json {
  let buf = StringBuilder()
  buf.write_string(prelude)
  for formula in assumptions {
    buf.write_string("(assert ")
    buf.write_string(formula)
    buf.write_string(")\n")
  }
  buf.write_string("(check-sat)\n(assert (not ")
  buf.write_string(conclusion)
  buf.write_string("))\n(check-sat)\n")
  let query = buf.to_string()
  let smt_path = output_dir + "/" + name + ".smt2"
  let log_path = output_dir + "/" + name + ".log"
  write_text(smt_path, query)
  let run = @host.command(output_dir, [solver, smt_path])
  write_text(log_path, run.output)
  let tokens : Array[String] = []
  for tok in normalize_ws(run.output).split(" ") {
    let s = tok.to_owned()
    if s != "" {
      tokens.push(s)
    }
  }
  if run.code != 0 || tokens != ["sat", "unsat"] {
    fail(
      name +
      ": expected feasible assumptions and no counterexample: " +
      run.output,
    )
  }
  @host.json_object([
    ("goal", @host.json_string(name)),
    ("sha256", @host.json_string(file_digest(smt_path))),
    ("result", @host.json_string("valid")),
    ("checks", @host.strings_json(tokens)),
    ("exit", @host.json_int(run.code)),
    ("replay", @host.strings_json([solver, smt_path])),
  ])
}

///|
/// Lists sorted production `.mbt` files in a package directory (excluding `_test.mbt` and `_wbtest.mbt`).
pub async fn production_files(package_dir : String) -> Array[String] {
  let entries = @fs.readdir(package_dir, include_hidden=false)
  let files : Array[String] = []
  for name in entries {
    if name.has_suffix(".mbt") &&
      !name.has_suffix("_test.mbt") &&
      !name.has_suffix("_wbtest.mbt") {
      files.push(@fs.realpath(package_dir + "/" + name))
    }
  }
  files.sort()
  files
}

///|
/// Extracts a unique top-level MoonBit declaration starting with `prefix` at line start
/// and ending with a `}` line. Returns `(text, start_line, end_line)` (1-based).
pub fn extract_declaration(
  source : String,
  prefix : String,
) -> (String, Int32, Int32) raise {
  let lines = source.split("\n").map(fn(s) { s.to_owned() }).collect()
  let matches : Array[(String, Int32, Int32)] = []
  let mut i = 0
  while i < lines.length() {
    if lines[i].has_prefix(prefix) {
      let start = i
      let mut j = i
      while j < lines.length() {
        if lines[j] == "}" {
          let block = lines[start:j + 1].iter().join("\n")
          matches.push((block, start + 1, j + 1))
          i = j
          break
        }
        j = j + 1
      }
    }
    i = i + 1
  }
  if matches.length() != 1 {
    fail("expected one declaration matching " + prefix)
  }
  matches[0]
}

///|
/// Extracts a unique typed-tree function declaration whose first line starts with `prefix`
/// (matching whitespace-normalized tokens) and ends at a closing `}` line.
pub fn extract_typed_function(tree : String, prefix : String) -> String raise {
  let norm_prefix = normalize_ws(prefix)
  let lines = tree.split("\n").map(fn(s) { s.to_owned() }).collect()
  let matches : Array[String] = []
  let mut i = 0
  while i < lines.length() {
    let line_norm = normalize_ws(lines[i])
    if line_norm.has_prefix(norm_prefix) && !lines[i].has_prefix(" ") {
      let start = i
      let mut j = i
      while j < lines.length() {
        if lines[j] == "}" {
          let block = lines[start:j + 1].iter().join("\n")
          matches.push(normalize_ws(block))
          i = j
          break
        }
        j = j + 1
      }
    }
    i = i + 1
  }
  if matches.length() != 1 {
    fail("missing or ambiguous typed declaration " + prefix)
  }
  matches[0]
}

///|
/// Splits a POSIX-style shell command line into tokens, respecting single and double quotes.
pub fn split_shell_args(line : String) -> Array[String] {
  let args : Array[String] = []
  let cur = StringBuilder()
  let mut in_single = false
  let mut in_double = false
  let mut has_token = false
  for c in line {
    if in_single {
      if c == '\'' {
        in_single = false
      } else {
        cur.write_char(c)
      }
    } else if in_double {
      if c == '"' {
        in_double = false
      } else {
        cur.write_char(c)
      }
    } else if c == '\'' {
      in_single = true
      has_token = true
    } else if c == '"' {
      in_double = true
      has_token = true
    } else if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      if has_token {
        args.push(cur.to_string())
        cur.reset()
        has_token = false
      }
    } else {
      cur.write_char(c)
      has_token = true
    }
  }
  if has_token {
    args.push(cur.to_string())
  }
  args
}

///|
/// Applies a unique substring mutation to `text`, failing if `before` does not appear exactly once.
pub fn apply_mutation(
  text : String,
  before : String,
  after : String,
) -> String raise {
  let parts = text.split(before).collect()
  if parts.length() != 2 {
    fail("ambiguous or missing mutation target: " + before)
  }
  parts[0].to_owned() + after + parts[1].to_owned()
}

///|
/// Copies `runtime/src` and `runtime/moon.mod` into an isolated mutation folder.
pub async fn copy_runtime_tree(runtime : String, target : String) -> Unit {
  @fs.mkdir(target, recursive=true, allow_existing=true)
  @host.copy_tree(runtime + "/src", target + "/src")
  @fs.write_binary(target + "/moon.mod", @fs.read_binary(runtime + "/moon.mod"))
}

///|
/// Runs `moon check` on a mutated runtime package in an isolated folder.
pub async fn check_mutated_package(
  folder : String,
  package_name : String,
) -> (Int32, String) {
  let res = @host.command(folder, [
    "moon",
    "-C",
    folder,
    "check",
    "src/" + package_name,
    "--target",
    "native",
    "--no-mbti",
  ])
  write_text(folder + "/check.log", res.output)
  (res.code, res.output)
}

///|
/// Coordinates pinned compiler builds, typed-tree extraction, and Coq kernel replay.
pub struct ProofRun {
  output : String
  runtime : String
  root : String
  home : String
  tools : Map[String, String]
  commands : Array[@json.Json]
  inputs : Map[String, String]
  results : Map[String, @json.Json]
}

///|
/// Initializes a new `ProofRun`, pinning tools and verifying toolchain versions.
/// When `require_coq` is true, `coqc` and `coqchk` must be installed.
pub async fn ProofRun::new(
  output : String,
  runtime : String,
  sources : Array[String],
  require_coq~ : Bool = true,
) -> ProofRun {
  @fs.mkdir(output, recursive=true, allow_existing=true)
  let abs_output = @fs.realpath(output)
  let abs_runtime = @fs.realpath(runtime)
  let parent = @path.Path(abs_runtime).dirname().to_string()
  let has_work = @fs.exists(parent + "/moon.work") catch { _ => false }
  let root = if has_work { parent } else { abs_runtime }
  let tools : Map[String, String] = Map([])
  tools.set("moon", require_executable("moon"))
  tools.set("moonc", require_executable("moonc"))
  if require_coq {
    tools.set("coqc", require_executable("coqc"))
    tools.set("coqchk", require_executable("coqchk"))
  } else {
    match @host.executable_path("coqc") {
      Some(p) => tools.set("coqc", p)
      None => ()
    }
    match @host.executable_path("coqchk") {
      Some(p) => tools.set("coqchk", p)
      None => ()
    }
  }
  let core_lib = core_library()
  let home = @path.Path(core_lib).dirname().dirname().to_string()
  let run : ProofRun = {
    output: abs_output,
    runtime: abs_runtime,
    root,
    home,
    tools,
    commands: [],
    inputs: Map([]),
    results: Map([]),
  }
  for _, path in run.tools {
    run.pin(path)
  }
  run.pin(
    home + "/lib/core/moon.mod",
    expected=Some(
      "530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd",
    ),
  )
  run.pin(
    home + "/lib/core/builtin/pkg.generated.mbti",
    expected=Some(
      "2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc",
    ),
  )
  for src in sources {
    run.pin(@fs.realpath(src))
  }
  run.pin(abs_runtime + "/moon.mod")
  let moon_ver = run.run_cmd("moon-version", ["moon", "version", "--all"])
  if !moon_ver.contains("moon 0.1.20261207 (454d7df 2026-12-07) ") {
    fail("unexpected moon version: " + moon_ver)
  }
  let moonc_ver = run.run_cmd("moonc-version", ["moonc", "-v"])
  if moonc_ver.trim().to_owned() != "v1.0.0-rc2+ca74ebe6d (2026-12-04)" {
    fail("unexpected moonc version: " + moonc_ver)
  }
  if require_coq {
    let coqc_ver = run.run_cmd("coqc-version", ["coqc", "--version"])
    if !coqc_ver.contains("8.20.1") {
      fail("expected coqc 8.20.1, got: " + coqc_ver)
    }
    let coqchk_ver = run.run_cmd("coqchk-version", ["coqchk", "-v"])
    if !coqchk_ver.contains("8.20.1") {
      fail("expected coqchk 8.20.1, got: " + coqchk_ver)
    }
  }
  run
}

///|
/// Pins an input file's SHA-256 digest, optionally checking against an expected digest.
pub async fn ProofRun::pin(
  self : ProofRun,
  path : String,
  expected~ : String? = None,
) -> Unit {
  let actual = file_digest(path)
  match expected {
    Some(exp) if actual != exp => fail("unreviewed input " + path)
    _ => ()
  }
  match self.inputs.get(path) {
    Some(prev) if prev != actual => fail("changed input " + path)
    _ => self.inputs.set(path, actual)
  }
}

///|
/// Runs a tool command, records its log and metadata, and returns its combined output.
pub async fn ProofRun::run_cmd(
  self : ProofRun,
  name : String,
  cmd : Array[String],
  cwd~ : String? = None,
) -> String {
  if cmd.is_empty() {
    fail("empty command for " + name)
  }
  let workdir = cwd.unwrap_or(self.root)
  let resolved : Array[String] = []
  match self.tools.get(cmd[0]) {
    Some(tool_path) => resolved.push(tool_path)
    None => resolved.push(cmd[0])
  }
  for i = 1; i < cmd.length(); i = i + 1 {
    resolved.push(cmd[i])
  }
  let res = @host.command(workdir, resolved)
  let log_path = self.output + "/" + name + ".log"
  write_text(log_path, res.output)
  self.commands.push(
    @host.json_object([
      ("cwd", @host.json_string(workdir)),
      ("command", @host.strings_json(resolved)),
      ("exit", @host.json_int(res.code)),
      ("log", @host.json_string(log_path)),
    ]),
  )
  write_text(
    self.output + "/commands.json",
    @json.Json::array(self.commands).stringify(indent=2),
  )
  if res.code != 0 {
    fail(name + " failed, see " + log_path)
  }
  res.output
}

///|
/// Builds a runtime package for `backend` and extracts its `-dtypedtree` `.tast` file.
pub async fn ProofRun::typed_tree(
  self : ProofRun,
  package_name : String,
  backend : String,
) -> String {
  let destination = self.output + "/" + backend + "/" + package_name
  @fs.mkdir(destination, recursive=true, allow_existing=true)
  for entry in backend_interfaces() {
    if entry.0 == backend {
      self.pin(
        self.home +
        "/lib/core/_build/" +
        backend +
        "/release/bundle/builtin/builtin.mi",
        expected=Some(entry.1),
      )
      self.pin(
        self.home +
        "/lib/core/_build/" +
        backend +
        "/release/bundle/prelude/prelude.mi",
        expected=Some(entry.2),
      )
    }
  }
  let base_cmd = [
    "moon",
    "-C",
    self.runtime,
    "build",
    "src/" + package_name,
    "--release",
    "--target",
    backend,
    "--deny-warn",
    "--target-dir",
    destination + "/build",
  ]
  let label = backend + "-" + package_name.replace_all(old="/", new="-")
  let dry_cmd : Array[String] = []
  for item in base_cmd {
    dry_cmd.push(item)
  }
  dry_cmd.push("--dry-run")
  let steps = self.run_cmd(label + "-selection", dry_cmd)
  ignore(self.run_cmd(label + "-build", base_cmd))
  let matches : Array[Array[String]] = []
  let target_pkg = "moonreflect/moonreflect/" + package_name
  for line in steps.split("\n") {
    let trimmed = line.to_owned().trim().to_owned()
    if trimmed == "" {
      continue
    }
    let expanded = trimmed.replace_all(old="$MOON_HOME", new=self.home)
    let args = split_shell_args(expanded)
    if args.length() < 2 || args[0] != "moonc" || args[1] != "build-package" {
      fail("unexpected build step " + trimmed)
    }
    let mut pkg_idx = -1
    for i = 0; i < args.length(); i = i + 1 {
      if args[i] == "-pkg" {
        pkg_idx = i
        break
      }
    }
    if pkg_idx >= 0 &&
      pkg_idx + 1 < args.length() &&
      args[pkg_idx + 1] == target_pkg {
      matches.push(args)
    }
  }
  if matches.length() != 1 {
    fail("unexpected typed package selection: " + package_name)
  }
  let args = matches[0]
  let selected : Array[String] = []
  for item in args {
    if item.has_suffix(".mbt") {
      selected.push(@fs.realpath(self.root + "/" + item))
    }
  }
  selected.sort()
  let expected_prod = production_files(self.runtime + "/src/" + package_name)
  if selected.is_empty() || selected != expected_prod {
    fail("unexpected sources " + package_name)
  }
  for src in selected {
    self.pin(src)
  }
  let mut out_idx = -1
  for i = 0; i < args.length(); i = i + 1 {
    if args[i] == "-o" {
      out_idx = i
      break
    }
  }
  if out_idx < 0 || out_idx + 1 >= args.length() {
    fail("missing -o flag in moonc build-package")
  }
  args[out_idx + 1] = destination + "/typed.core"
  args.push("-dtypedtree")
  ignore(self.run_cmd(label + "-typed", args))
  let tast_path = destination + "/typed.trace.tast"
  self.results.set(
    label,
    @host.json_object([
      ("source", @host.json_string(tast_path)),
      ("sha256", @host.json_string(file_digest(tast_path))),
      ("inputs", @host.strings_json(selected)),
    ]),
  )
  read_text(tast_path)
}

///|
/// Checks a Coq proof file with `coqc` and `coqchk`, verifying no axioms/admits
/// and that every listed theorem is closed under the global context.
pub async fn ProofRun::check_coq(
  self : ProofRun,
  source : String,
  theorems : Array[String],
) -> Unit {
  self.pin(source)
  let text = read_text(source)
  let observed : Array[String] = []
  for line in text.split("\n") {
    let trimmed = line.to_owned().trim().to_owned()
    if trimmed.has_prefix("Print Assumptions ") && trimmed.has_suffix(".") {
      let name = trimmed[18:trimmed.length() - 1].to_owned()
      observed.push(name)
    }
  }
  if observed != theorems || theorems.is_empty() {
    fail("unexpected theorem inventory in " + source)
  }
  for
    forbidden in [
      "Admitted", "admit", "Axiom", "Parameter", "Abort", "Unshelve", "native_compute",
    ] {
    if contains_word(text, forbidden) {
      fail("unexpected trust declaration " + forbidden + " in " + source)
    }
  }
  let basename = @path.Path(source).basename().to_owned()
  let stem = if basename.has_suffix(".v") {
    basename[:basename.length() - 2].to_owned()
  } else {
    basename
  }
  let target = self.output + "/" + basename
  if @fs.realpath(source) != (@fs.realpath(target) catch { _ => "" }) {
    @fs.write_binary(target, @fs.read_binary(source))
  }
  let checked = self.run_cmd(
    stem + "-proof",
    ["coqc", "-q", "-color", "no", basename],
    cwd=Some(self.output),
  )
  let lines : Array[String] = []
  for line in checked.split("\n") {
    let s = line.to_owned().trim().to_owned()
    if s != "" {
      lines.push(s)
    }
  }
  let expected_lines : Array[String] = Array::make(
    theorems.length(),
    "Closed under the global context",
  )
  if lines != expected_lines {
    fail("open assumptions in " + basename)
  }
  ignore(
    self.run_cmd(
      stem + "-kernel",
      ["coqchk", "-silent", stem],
      cwd=Some(self.output),
    ),
  )
  self.results.set(
    stem,
    @host.json_object([
      ("closed", @host.strings_json(theorems)),
      (
        "object",
        @host.json_string(file_digest(self.output + "/" + stem + ".vo")),
      ),
    ]),
  )
}

///|
/// Checks whether `word` appears as a whole identifier in `text`.
pub fn contains_word(text : String, word : String) -> Bool {
  let n = word.length()
  if n == 0 || text.length() < n {
    return false
  }
  let mut pos = 0
  while pos <= text.length() - n {
    match text[pos:].to_owned().find(word) {
      None => return false
      Some(rel) => {
        let start = pos + rel
        let end = start + n
        let left_ok = start == 0 || !is_ident_char(text[start - 1])
        let right_ok = end == text.length() || !is_ident_char(text[end])
        if left_ok && right_ok {
          return true
        }
        pos = start + 1
      }
    }
  }
  false
}

///|
fn is_ident_char(c : UInt16) -> Bool {
  (c >= 'a'.to_int().to_uint16() && c <= 'z'.to_int().to_uint16()) ||
  (c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16()) ||
  (c >= '0'.to_int().to_uint16() && c <= '9'.to_int().to_uint16()) ||
  c == '_'.to_int().to_uint16()
}

///|
/// Verifies no pinned input changed during the run and writes `report.json`.
pub async fn ProofRun::finish(self : ProofRun) -> Unit {
  for path, expected in self.inputs {
    if file_digest(path) != expected {
      fail("proof inputs changed: " + path)
    }
  }
  let input_entries : Array[(String, @json.Json)] = []
  for path, digest in self.inputs {
    input_entries.push((path, @host.json_string(digest)))
  }
  let result_entries : Array[(String, @json.Json)] = []
  for key, val in self.results {
    result_entries.push((key, val))
  }
  let report = @host.json_object([
    ("inputs", @host.json_object(input_entries)),
    ("commands", @json.Json::array(self.commands)),
    ("results", @host.json_object(result_entries)),
  ])
  write_text(self.output + "/report.json", report.stringify(indent=2))
}
