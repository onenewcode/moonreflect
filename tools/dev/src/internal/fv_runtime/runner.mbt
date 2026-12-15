///|
/// Lists all supported `fv-runtime` sub-targets.
pub fn valid_fv_runtime_targets() -> Array[String] {
  [
    "all", "collections", "identity", "identity-bridge", "registry", "registry-bridge",
    "value", "budget", "isolation", "collection-mutations", "identity-mutations",
    "registry-mutations", "bridge-mutations",
  ]
}

///|
/// Runs one `fv-runtime` verifier or mutation suite and returns 0 on pass, 1 on failure, 2 on invalid target.
pub async fn run_fv_runtime(
  repository : String,
  output_dir : String,
  target : String,
  mutations~ : Bool = false,
) -> Int32 {
  if !valid_fv_runtime_targets().contains(target) {
    println("unknown fv-runtime target: " + target)
    return 2
  }
  let runtime = repository + "/runtime"
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  if target == "all" {
    let verifiers = [
      "collections", "identity", "identity-bridge", "registry", "registry-bridge",
      "value", "budget", "isolation",
    ]
    let mut passed = 0
    let mut failed = 0
    for name in verifiers {
      let sub_out = output_dir + "/" + name
      let code = run_single_target(runtime, sub_out, name, mutations)
      if code == 0 {
        passed = passed + 1
      } else {
        failed = failed + 1
      }
    }
    println(
      "fv-runtime summary: passed=" +
      passed.to_string() +
      " failed=" +
      failed.to_string(),
    )
    return if failed == 0 { 0 } else { 1 }
  }
  run_single_target(runtime, output_dir + "/" + target, target, mutations)
}

///|
async fn run_single_target(
  runtime : String,
  output_dir : String,
  target : String,
  mutations : Bool,
) -> Int32 {
  try {
    let summary = match target {
      "collections" =>
        if mutations {
          check_collection_mutations(runtime, output_dir)
        } else {
          verify_collections(runtime, output_dir)
        }
      "identity" =>
        if mutations {
          check_identity_mutations(runtime, output_dir)
        } else {
          verify_identity(runtime, output_dir)
        }
      "identity-bridge" =>
        if mutations {
          check_bridge_mutations(runtime, output_dir)
        } else {
          verify_identity_bridge(runtime, output_dir)
        }
      "registry" =>
        if mutations {
          check_registry_mutations(runtime, output_dir)
        } else {
          verify_registry(runtime, output_dir)
        }
      "registry-bridge" => verify_registry_bridge(runtime, output_dir)
      "value" => verify_value(runtime, output_dir)
      "budget" => verify_budget(runtime, output_dir)
      "isolation" => verify_isolation(runtime, output_dir)
      "collection-mutations" => check_collection_mutations(runtime, output_dir)
      "identity-mutations" => check_identity_mutations(runtime, output_dir)
      "registry-mutations" => check_registry_mutations(runtime, output_dir)
      "bridge-mutations" => check_bridge_mutations(runtime, output_dir)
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
