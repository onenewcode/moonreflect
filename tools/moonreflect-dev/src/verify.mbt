///|
async fn dispatch_gen(args : Array[String]) -> Int32 {
  let schemas : Array[String] = []
  let mut validate = false
  let mut emit_ir : String? = None
  let mut out_dir : String? = None
  let mut check = false
  let mut index = 1
  while index < args.length() {
    match args[index] {
      "--schema" => {
        index = index + 1
        if index >= args.length() {
          @stdio.stderr.text.write("missing --schema value\n")
          @env.exit(2)
        }
        schemas.push(args[index])
      }
      "--validate" => validate = true
      "--check" => check = true
      "--out" => {
        index = index + 1
        if index >= args.length() {
          @stdio.stderr.text.write("missing --out value\n")
          @env.exit(2)
        }
        out_dir = Some(args[index])
      }
      "--emit-ir" => {
        index = index + 1
        if index >= args.length() {
          @stdio.stderr.text.write("missing --emit-ir value\n")
          @env.exit(2)
        }
        emit_ir = Some(args[index])
      }
      _ => {
        @stdio.stderr.text.write("unknown argument \{args[index]}\n")
        @env.exit(2)
      }
    }
    index = index + 1
  }
  if schemas.is_empty() {
    @stdio.stderr.text.write("at least one --schema is required\n")
    @env.exit(2)
  }
  let modes = (if validate { 1 } else { 0 }) +
    (if emit_ir is Some(_) { 1 } else { 0 }) +
    (if out_dir is Some(_) { 1 } else { 0 })
  if modes != 1 || (check && out_dir is None) {
    @stdio.stderr.text.write(
      "choose exactly one of --validate, --emit-ir or --out; --check requires --out\n",
    )
    @env.exit(2)
  }
  let resolved = match load_schemas(schemas) {
    Ok(value) => value
    Err(err) => {
      @stdio.stderr.text.write(err.to_string() + "\n")
      @env.exit(2)
    }
  }
  match emit_ir {
    Some(path) =>
      match write_ir(path, resolved) {
        Ok(_) => ()
        Err(err) => {
          @stdio.stderr.text.write(err.to_string() + "\n")
          @env.exit(2)
        }
      }
    None => ()
  }
  match out_dir {
    Some(path) =>
      if check {
        let drift = match check_output(path, resolved) {
          Ok(value) => value
          Err(err) => {
            @stdio.stderr.text.write(
              "cannot check output: \{err.to_string()}\n",
            )
            @env.exit(2)
          }
        }
        if !drift.is_empty() {
          @stdio.stderr.text.write("drift: " + drift.join(", ") + "\n")
          @env.exit(1)
        }
        @stdio.stdout.text.write("check: PASS\n")
      } else {
        let written = write_output(path, resolved)
        match written {
          Ok(_) => @stdio.stdout.text.write("generate: PASS\n")
          Err(err) => {
            @stdio.stderr.text.write(
              "cannot write output: \{err.to_string()}\n",
            )
            @env.exit(2)
          }
        }
      }
    None => ()
  }
  if validate || (emit_ir is None && out_dir is None) {
    @stdio.stdout.text.write(
      "schema: PASS declarations=\{resolved.declarations.length()} roots=\{resolved.roots.length()} instances=\{resolved.instances.length()}\n",
    )
  }
  0
}

///|
/// Executes one native validation suite using complete process arguments,
/// including the executable at index zero. Commands use explicit argument arrays
/// and never fall back to an interpreter. Returns zero only when that suite's
/// checks pass; malformed arguments return two. Reports bind tracked source
/// bytes and retain command logs; release readiness additionally requires
/// independent receipts and clean reproduction.
/// Validation defaults to the repository containing the current directory;
/// callers outside it must provide `--root`. Generator paths are interpreted
/// relative to the invocation directory and accept native path separators.
pub async fn run(args : Array[String]) -> Int32 {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = if @fs.exists(cwd + "/spec/contract.md") {
    cwd
  } else if @fs.exists(cwd + "/../../spec/contract.md") {
    cwd + "/../.."
  } else {
    cwd
  }
  if args.length() < 2 {
    println("usage: moonreflect-dev SUITE [--root PATH] [--evidence-dir PATH]")
    return 2
  }
  let suite = args[1]
  if suite == "gen" {
    return dispatch_gen(args[1:].to_owned())
  }
  let mut repository = root
  let mut evidence : String? = None
  let mut i = 2
  while i < args.length() {
    match args[i] {
      "--root" | "--evidence-dir" => {
        if i + 1 >= args.length() {
          return 2
        }
        if args[i] == "--root" {
          repository = args[i + 1]
        } else {
          evidence = Some(args[i + 1])
        }
        i = i + 2
      }
      _ => return 2
    }
  }
  let report = make_report(
    repository,
    evidence.unwrap_or(repository + "/_build/evidence/" + suite),
    suite,
  )
  match suite {
    "identity"
    | "metadata"
    | "registry"
    | "value"
    | "value-composite"
    | "snapshot" => runtime_suite(report, suite)
    "schema" => schema_suite(report)
    "generator" => generator_suite(report)
    "external-module" => external_suite(report)
    "bench" => bench_suite(report)
    "release" => release_suite(report)
    "clean-clone" => clean_clone_suite(report)
    _ => return 2
  }
  report.save()
  if report.success {
    0
  } else {
    1
  }
}
