///|
/// Lists all supported `fv-gen` sub-targets.
pub fn valid_fv_gen_targets() -> Array[String] {
  ["all", "effects", "traversal", "serialization", "mutations", "replay"]
}

///|
/// Runs one `fv-gen` verifier or mutation/replay suite and returns 0 on pass, 1 on failure, 2 on invalid target.
pub async fn run_fv_gen(
  repository : String,
  output_dir : String,
  target : String,
) -> Int32 {
  if !valid_fv_gen_targets().contains(target) {
    println("unknown fv-gen target: " + target)
    return 2
  }
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  if target == "all" {
    let suites = [
      "effects", "traversal", "serialization", "mutations", "replay",
    ]
    let mut passed = 0
    let mut failed = 0
    for name in suites {
      let code = run_single_fv_gen_target(
        repository,
        output_dir + "/" + name,
        name,
      )
      if code == 0 {
        passed = passed + 1
      } else {
        failed = failed + 1
      }
    }
    println(
      "fv-gen summary: passed=" +
      passed.to_string() +
      " failed=" +
      failed.to_string(),
    )
    return if failed == 0 { 0 } else { 1 }
  }
  run_single_fv_gen_target(repository, output_dir + "/" + target, target)
}

///|
async fn run_single_fv_gen_target(
  repository : String,
  output_dir : String,
  target : String,
) -> Int32 {
  try {
    let module_dir = repository + "/tools/gen"
    let summary = match target {
      "effects" => {
        let graph = run_effects(module_dir, output_dir)
        gen_roots().length().to_string() +
        " clean roots, " +
        graph.length().to_string() +
        " functions"
      }
      "traversal" => {
        let graph = run_effects(module_dir, output_dir)
        verify_traversal(graph, output_dir)
        "9 member coverage checks passed"
      }
      "serialization" => {
        let graph = run_effects(module_dir, output_dir)
        verify_serialization(graph, output_dir)
        verify_coq_induction(repository, output_dir + "/coq")
        "serialization and Coq induction passed"
      }
      "mutations" => run_mutations(repository, output_dir)
      "replay" => run_replay(repository, output_dir)
      _ => fail("unknown target: " + target)
    }
    println("[PASS] " + target + ": " + summary)
    0
  } catch {
    err => {
      println("[FAIL] " + target + ": " + err.to_string())
      1
    }
  }
}
