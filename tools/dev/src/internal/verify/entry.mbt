///|
/// Executes one native validation suite or QA driver mode (`matrix`, `suites`,
/// `forward`, `reproduce`, `prove`, `fv-runtime`, `fv-gen`) using complete
/// process arguments, including the executable at index zero.
/// Commands use explicit argument arrays and never fall back to an interpreter.
/// Returns zero only when the selected checks pass; malformed arguments return
/// two. Validation defaults to the repository containing the current directory;
/// callers outside it must provide `--root`.
pub async fn run(args : Array[String]) -> Int32 {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = repository_root(cwd)
  if args.length() < 2 {
    println("usage: moonreflect-dev SUITE [--root PATH] [--evidence-dir PATH]")
    return 2
  }
  let suite = args[1]
  if suite == "fv-runtime" {
    let mut repository = root
    let mut evidence : String? = None
    let mut target : String? = None
    let mut mutations = false
    let mut i = 2
    while i < args.length() {
      match args[i] {
        "--help" | "-h" => {
          println(
            "usage: moonreflect-dev fv-runtime <all|collections|identity|identity-bridge|registry|registry-bridge|value|budget|isolation|collection-mutations|identity-mutations|registry-mutations|bridge-mutations> [--mutations] [--root PATH] [--evidence-dir PATH]",
          )
          return 0
        }
        "--mutations" => {
          mutations = true
          i = i + 1
        }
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
        arg if !arg.has_prefix("-") && target is None => {
          target = Some(arg)
          i = i + 1
        }
        _ => return 2
      }
    }
    let selected = target.unwrap_or("all")
    let out_dir = evidence.unwrap_or(repository + "/_build/evidence/fv-runtime")
    return @fv_runtime.run_fv_runtime(repository, out_dir, selected, mutations~)
  }
  if suite == "fv-gen" {
    let mut repository = root
    let mut evidence : String? = None
    let mut target : String? = None
    let mut i = 2
    while i < args.length() {
      match args[i] {
        "--help" | "-h" => {
          println(
            "usage: moonreflect-dev fv-gen <all|effects|traversal|serialization|mutations|replay> [--root PATH] [--evidence-dir PATH]",
          )
          return 0
        }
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
        arg if !arg.has_prefix("-") && target is None => {
          target = Some(arg)
          i = i + 1
        }
        _ => return 2
      }
    }
    let selected = target.unwrap_or("all")
    let out_dir = evidence.unwrap_or(repository + "/_build/evidence/fv-gen")
    return @fv_gen.run_fv_gen(repository, out_dir, selected)
  }
  let is_validate_mode = ["matrix", "suites", "forward", "reproduce", "prove"].contains(
    suite,
  )
  if !is_validate_mode &&
    !["runtime", "schema", "generator", "bench", "release", "clean-clone"].contains(
      suite,
    ) {
    return 2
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
  if is_validate_mode {
    return run_validate_mode(
      repository,
      evidence.unwrap_or(repository + "/_build/evidence/qa"),
      suite,
    )
  }
  let report = @evidence.make_report(
    repository,
    evidence.unwrap_or(repository + "/_build/evidence/" + suite),
    suite,
  )
  match suite {
    "runtime" => runtime_suite(report)
    "schema" => schema_suite(report)
    "generator" => generator_suite(report)
    "bench" => bench_suite(report)
    "release" => release_suite(report)
    "clean-clone" => clean_clone_suite(report)
    _ => return 2
  }
  report.save()
  if report.succeeded() {
    0
  } else {
    1
  }
}
