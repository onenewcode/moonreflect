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
  let root = repository_root(cwd)
  if args.length() < 2 {
    println("usage: moonreflect-dev SUITE [--root PATH] [--evidence-dir PATH]")
    return 2
  }
  let suite = args[1]
  if ![
      "identity", "metadata", "registry", "value", "value-composite", "snapshot",
      "schema", "generator", "external-module", "bench", "release", "clean-clone",
    ].contains(suite) {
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
  let report = @evidence.make_report(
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
  if suite != "release" && suite != "clean-clone" {
    let diagnostics = negative_diagnostics(report.root(), suite)
    report.require(suite_rows_exact(suite, report.data(), diagnostics))
  }
  report.set_extra(
    "catalog_validation",
    @host.json_string(if report.succeeded() { "PASS" } else { "FAIL" }),
  )
  report.save()
  if report.succeeded() {
    0
  } else {
    1
  }
}
