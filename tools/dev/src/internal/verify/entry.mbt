///|
/// Executes one native validation suite, QA driver mode (`matrix`, `suites`,
/// `forward`, `reproduce`, `prove`), generator QA/finish mode (`gen-qa`,
/// `gen-finish`), package-consumer check (`package-consumer`), or the
/// historical caller audit using complete process arguments, including the
/// executable at index zero.
/// Commands use explicit argument arrays and never fall back to an interpreter.
/// Returns zero only when the selected checks pass; malformed arguments return
/// two. Suite reports bind tracked source bytes and retain command logs; release
/// readiness additionally requires independent receipts and clean reproduction.
/// Validation defaults to the repository containing the current directory;
/// callers outside it must provide `--root`. Generator paths are interpreted
/// relative to the invocation directory and accept native path separators.
/// `legacy-callers` verifies the checked-out inventory against its frozen
/// digest and audits historical sources from Git. Missing or modified inputs
/// return one. `--check` additionally compares existing evidence without
/// writing files. Restore the inputs before retrying.
pub async fn run(args : Array[String]) -> Int32 {
  let cwd = @env.current_dir().unwrap_or(".")
  let root = repository_root(cwd)
  if args.length() < 2 {
    println(
      "usage: moonreflect-dev SUITE [--root PATH] [--evidence-dir PATH] [--check]",
    )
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
  if suite == "gen-qa" || suite == "gen-finish" {
    let mut repository = root
    let mut evidence : String? = None
    let mut mode : String? = None
    let mut i = 2
    while i < args.length() {
      match args[i] {
        "--help" | "-h" => {
          if suite == "gen-qa" {
            println(
              "usage: moonreflect-dev gen-qa <forward|matrix|consumers> [--root PATH] [--evidence-dir PATH]",
            )
          } else {
            println(
              "usage: moonreflect-dev gen-finish <documentation|archive|visibility|proof> [--root PATH] [--evidence-dir PATH]",
            )
          }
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
        arg if !arg.has_prefix("-") && mode is None => {
          mode = Some(arg)
          i = i + 1
        }
        _ => return 2
      }
    }
    let default_ev = match @env.get_env_var("MOONREFLECT_GEN_EVIDENCE") {
      Some(val) if val != "" =>
        if @path.Path(val).is_absolute() {
          val
        } else {
          repository + "/" + val
        }
      _ => repository + "/_build/evidence/v2-generator"
    }
    let ev_dir = evidence.unwrap_or(default_ev)
    match mode {
      Some(selected_mode) =>
        if suite == "gen-qa" {
          if !["forward", "matrix", "consumers"].contains(selected_mode) {
            return 2
          }
          return run_gen_qa(repository, ev_dir, selected_mode)
        } else {
          if !["documentation", "archive", "visibility", "proof"].contains(
              selected_mode,
            ) {
            return 2
          }
          return run_gen_finish(repository, ev_dir, selected_mode)
        }
      None => return 2
    }
  }
  if suite == "package-consumer" {
    let mut repository = root
    let mut evidence : String? = None
    let mut phase : String? = None
    let mut revision : String? = None
    let mut i = 2
    while i < args.length() {
      match args[i] {
        "--help" | "-h" => {
          println(
            "usage: moonreflect-dev package-consumer --phase <preflight|package|consume|audit|handoff> --revision SHA [--root PATH] [--evidence-dir PATH]",
          )
          return 0
        }
        "--phase" | "--revision" | "--root" | "--evidence-dir" => {
          if i + 1 >= args.length() {
            return 2
          }
          match args[i] {
            "--phase" => phase = Some(args[i + 1])
            "--revision" => revision = Some(args[i + 1])
            "--root" => repository = args[i + 1]
            _ => evidence = Some(args[i + 1])
          }
          i = i + 2
        }
        arg if !arg.has_prefix("-") && phase is None => {
          phase = Some(arg)
          i = i + 1
        }
        _ => return 2
      }
    }
    match phase {
      Some(selected_phase) =>
        return run_package_consumer(
          repository,
          evidence.unwrap_or(repository + "/_build/evidence/v2-pack-verifier"),
          selected_phase,
          revision,
        )
      None => return 2
    }
  }
  let is_validate_mode = ["matrix", "suites", "forward", "reproduce", "prove"].contains(
    suite,
  )
  if !is_validate_mode &&
    ![
      "identity", "metadata", "registry", "value", "value-composite", "snapshot",
      "schema", "generator", "external-module", "bench", "release", "clean-clone",
      "legacy-callers",
    ].contains(suite) {
    return 2
  }
  let mut repository = root
  let mut evidence : String? = None
  let mut check_only = false
  let mut i = 2
  while i < args.length() {
    match args[i] {
      "--check" if suite == "legacy-callers" && !check_only => {
        check_only = true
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
      _ => return 2
    }
  }
  if is_validate_mode {
    return run_validate_mode(
      repository,
      evidence.unwrap_or(repository + "/_build/evidence/v2-qa"),
      suite,
    )
  }
  if suite == "legacy-callers" {
    return try {
      audit_legacy_callers(
        repository,
        evidence.unwrap_or(repository + "/_build/evidence/legacy-callers"),
        check_only,
      )
      0
    } catch {
      error => {
        println(error.to_string())
        1
      }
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
