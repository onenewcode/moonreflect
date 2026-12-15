///|
/// Pinned registry verification dependency digests (`runtime/src/...`).
pub fn registry_dependencies() -> Array[(String, String)] {
  [
    (
      "core/moon.pkg", "6a502827105a07c33e3c5ac54c4e4f8bad1692ab9f8584bcb3685bf894224778",
    ),
    (
      "core/identity_equal.mbt", "c337be75c1e35ccd0f41fe7948da8a1af498bfd93dc9979397507e4e6f16ee34",
    ),
    (
      "core/identity_normalize.mbt", "a70e5aa458e051cd2c31db7b2447f4474b33bab14b6d9688e24183ff135e5851",
    ),
    (
      "core/metadata.mbt", "b0de9b9da5d68980d29c78dcb8561bdba3fd4cb5bafacdc5921af82f5c494366",
    ),
    (
      "core/identity.mbt", "a74ddf835ae9e5f20db5c93d861fb2cecffb64d7709f033ffaeb38702ea38310",
    ),
    (
      "core/error.mbt", "8239474c13b2521fc6a81c9fe487ab5ea610bbbbfe103c9cbbc48fe5edf17b80",
    ),
    (
      "registry/moon.pkg", "e8045c78eebbc8e747e1203aabc9727efd23e4e41a0f50b7a2413c9090153e74",
    ),
    (
      "registry/ordering.mbt", "4381665d8a512463406b6cf17c6039be0f9b3864bc64c35ed558fdf149ae26bf",
    ),
    (
      "registry/limits.mbt", "883fd664575bb49019dbd9562edb2d859735aca105ba304e68d9a7ee3af512e5",
    ),
    (
      "registry/internal/transition/moon.pkg", "4c101234ff3b8c290853b7332e06fba85c21443c3c8f8d6877fbcc1a23ee640a",
    ),
    (
      "registry/internal/transition/transaction.mbt", "58f49580f9ab9011b2ef5a57b83a30f6a5692a66dd8373bd4206f9fc7f40093e",
    ),
    (
      "registry/internal/transition/transition.mbt", "6cf8e3a9b87ab3b78528ab7c2a98450b6445e12a07b0cc3bac6b55bea24fc2eb",
    ),
    (
      "registry/internal/transition/closure.mbt", "f47ba343dcc5c028c80b5c8c07de1169791bf42656668381ec9ce5f779390ba9",
    ),
    (
      "registry/internal/transition/closure.mbtp", "f7358c4c1f8d8d7b9264925616aa10e4872531294b26a546022015a2bc98ad6c",
    ),
    (
      "registry/internal/transition/graph_progress.mbt", "db575727bac6078e1e9987652931964f3311aca5058a19f5e456a3533cc6517a",
    ),
    (
      "registry/internal/transition/graph_progress.mbtp", "63a8ff9e0fc6497d80d6fd793041dac966f525c5b1258d8e6266583a72c355ee",
    ),
    (
      "registry/internal/transition/reference_cursor.mbt", "de76effc5a10f7b428c095b81b8ef397e09deb8e67226198e02d77846d18cea0",
    ),
    (
      "registry/internal/transition/reference_cursor.mbtp", "afcaf420173d2ca1664f7a7b6a5b756b6f126dc60ad1d9bbd68a7d5028db6a58",
    ),
  ]
}

///|
/// Pinned registry source digests (`runtime/src/registry/*.mbt`).
pub fn registry_sources() -> Array[(String, String)] {
  [
    (
      "builder", "451b40a5633854ae991561df8885c3ef44d78847d003c61306edbf27443f1f1b",
    ),
    (
      "freeze", "ba5c9b5e395d9c01a690e50403e2ca7af99bc9ed9a5d9b2b9ef7ab8a3c82426c",
    ),
    (
      "registry", "8da27a5ca07550c93035999cbccfb6b56555fca9a440c40d9e994d7b504bb944",
    ),
  ]
}

///|
/// Closed theorem inventory for `runtime/verification/Registry.v`.
pub fn registry_theorems() -> Array[String] {
  [
    "initial", "batch_prefix", "repeat_batch", "conflict", "declaration_conflict",
    "rejection_prefix", "rollback", "publish_success", "retry", "alias_visible",
    "unrelated", "freeze_lifecycle", "named_preserves", "root_step", "root_prefix",
    "mixed_rollback", "mixed_success", "mixed_repeat", "mixed_legacy", "visit_spec",
    "advance", "decreasing", "exact_closure", "missing_named",
  ]
}

///|
fn registry_smt_goals() -> Array[(String, Array[String], String, String)] {
  let prelude = "(set-logic ALL)\n(set-option :timeout 5000)\n(declare-const nodes Int)\n(declare-const edges Int)\n(declare-const limit_nodes Int)\n(declare-const limit_edges Int)\n(declare-const batch_len Int)\n(declare-const roots_len Int)\n"
  [
    (
      "publication.batch_gate",
      [
        "(<= 0 batch_len)", "(<= batch_len 10000)", "(<= 0 roots_len)", "(<= roots_len 10000)",
      ],
      "(and (not (> batch_len 10000)) (not (> roots_len 10000)))",
      prelude,
    ),
    (
      "staging.budget",
      [
        "(<= 0 nodes)", "(<= nodes limit_nodes)", "(<= 0 edges)", "(<= edges limit_edges)",
      ],
      "(and (<= 0 nodes) (<= 0 edges))",
      prelude,
    ),
    (
      "graph.root_budget",
      ["(<= 0 nodes)", "(<= (+ 6 nodes) limit_nodes)"],
      "(<= 6 (+ 6 nodes))",
      prelude,
    ),
  ]
}

///|
/// Runs the registry VC verifier (`verify_registry.py` port).
pub async fn verify_registry(runtime : String, output_dir : String) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let src_dir = runtime + "/src"
  let solver = @fv_bridge.solver_path()
  for entry in registry_dependencies() {
    let path = src_dir + "/" + entry.0
    if @fv_bridge.file_digest(path) != entry.1 {
      fail("unreviewed registry dependency: " + path)
    }
  }
  for entry in registry_sources() {
    let path = src_dir + "/registry/" + entry.0 + ".mbt"
    if @fv_bridge.file_digest(path) != entry.1 {
      fail("unreviewed registry source: " + path)
    }
  }
  let goals_json : Array[@json.Json] = []
  for goal in registry_smt_goals() {
    goals_json.push(
      @fv_bridge.discharge_smt(
        solver,
        output_dir,
        goal.0,
        goal.1,
        goal.2,
        goal.3,
      ),
    )
  }
  let report = @host.json_object([("goals", @json.Json::array(goals_json))])
  @fv_bridge.write_text(output_dir + "/report.json", report.stringify(indent=2))
  goals_json.length().to_string() + " registry VCs valid"
}

///|
/// Runs the registry typed-tree & Coq bridge verifier (`verify_registry_bridge.py` port).
pub async fn verify_registry_bridge(
  runtime : String,
  output_dir : String,
) -> String {
  let src_dir = runtime + "/src"
  let coq_src = runtime + "/verification/Registry.v"
  let sources : Array[String] = [coq_src]
  for p in @fv_bridge.production_files(src_dir + "/core") {
    sources.push(p)
  }
  for p in @fv_bridge.production_files(src_dir + "/registry") {
    sources.push(p)
  }
  let run = @fv_bridge.ProofRun::new(output_dir, runtime, sources)
  for entry in registry_dependencies() {
    run.pin(src_dir + "/" + entry.0, expected=Some(entry.1))
  }
  let expected_typed = "72b1021678a7070fb57ec2e6165f07a5025b38b843085a3c9a3be523c3476917"
  for iface in @fv_bridge.backend_interfaces() {
    run.pin(
      run.home +
      "/lib/core/_build/" +
      iface.0 +
      "/release/bundle/immut/hashmap/hashmap.mi",
      expected=Some(
        "b22ea12e2c647f3071d130c49535b900e6b99ed1147b3a7fd857e641dd495760",
      ),
    )
    let tree = run.typed_tree("registry", iface.0)
    let norm = @fv_bridge.normalize_ws(tree)
    if @host.sha256(norm) != expected_typed {
      fail("unreviewed typed registry expression on " + iface.0)
    }
  }
  run.check_coq(coq_src, registry_theorems())
  run.finish()
  registry_theorems().length().to_string() +
  " closed registry theorems, three typed backends and kernel replay passed"
}

///|
/// Runs the registry mutation suite (`check_registry_mutations.py` port).
pub async fn check_registry_mutations(
  runtime : String,
  output_dir : String,
) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let cases = [
    (
      "batch-limit", "builder", "descriptors.length() > 10000", "descriptors.length() >= 10000",
    ),
    (
      "builtin-limit", "builder", "builtin_roots.length() > 10000", "builtin_roots.length() >= 10000",
    ),
    ("add-frozen", "builder", "if self.frozen {", "if !self.frozen {"),
    (
      "add-alias", "builder", "self.registration = registration", "self.registration = self.registration",
    ),
    (
      "seal-failure", "freeze", "seal(registry is Ok(_))", "seal(registry is Err(_))",
    ),
    ("freeze-alias", "freeze", "self.frozen = true", "self.frozen = false"),
    ("reopen", "freeze", "if self.frozen {", "if false {"),
    ("double-charge", "builder", "Repeated => continue", "Repeated => ()"),
    (
      "arity", "builder", "a.declaration_arity() != b", "a.declaration_arity() == b",
    ),
    (
      "wrong-node", "freeze", "references(queue[cursor],", "references(queue[0],",
    ),
  ]
  let receipts : Array[@json.Json] = []
  for item in cases {
    let (name, unit, before, after) = item
    let folder = output_dir + "/" + name
    @fv_bridge.copy_runtime_tree(runtime, folder)
    let target = folder + "/src/registry/" + unit + ".mbt"
    let mutated = @fv_bridge.apply_mutation(
      @fv_bridge.read_text(target),
      before,
      after,
    )
    @fv_bridge.write_text(target, mutated)
    let (code, output) = @fv_bridge.check_mutated_package(folder, "registry")
    if code != 0 {
      fail(name + " did not compile: " + output)
    }
    let rejected = try {
      ignore(verify_registry(folder, folder + "/out"))
      false
    } catch {
      _ => true
    }
    if !rejected {
      fail("registry mutation not rejected: " + name)
    }
    receipts.push(@host.json_object([("name", @host.json_string(name))]))
  }
  @fv_bridge.write_text(
    output_dir + "/mutations.json",
    @json.Json::array(receipts).stringify(indent=2),
  )
  receipts.length().to_string() + " registry mutations rejected"
}
