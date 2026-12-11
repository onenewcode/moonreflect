///|
/// Executes one native validation suite using complete process arguments,
/// including the executable at index zero. Commands use explicit argument arrays
/// and never fall back to an interpreter. Returns zero only when that suite's
/// checks pass; malformed arguments return two. Reports bind tracked source
/// bytes and retain command logs; release readiness additionally requires
/// independent receipts and clean reproduction.
pub async fn run(args : Array[String]) -> Int32 {
  let root = @env.current_dir().unwrap_or(".")
  if args.length() < 2 {
    println("usage: moonreflect-dev SUITE [--root PATH] [--evidence-dir PATH]")
    return 2
  }
  let suite = args[1]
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
