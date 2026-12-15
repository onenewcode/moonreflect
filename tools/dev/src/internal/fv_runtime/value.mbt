///|
/// Pinned typed-tree SHA-256 digests for `core`, `registry`, and `access`.
pub fn value_typed_digests() -> Array[(String, String)] {
  [
    ("core", "d0b458784dd8769bfbed2cf785055eb7f14abd8317c1af48ecc80d3a8f142f9d"),
    (
      "registry", "72b1021678a7070fb57ec2e6165f07a5025b38b843085a3c9a3be523c3476917",
    ),
    (
      "access", "7430d8a650bf15689dce87cb309a4c3bf8f45804588bea23fefb6ceb443c78c2",
    ),
  ]
}

///|
/// Pinned Value verification source digests (`runtime/src/...`).
pub fn value_sources() -> Array[(String, String)] {
  [
    (
      "core/value.mbt", "dc7baef9d6d86b1e614dcf9574ba3d677d00d5dfd7a715833bd21efc914b23be",
    ),
    (
      "core/value_projection.mbt", "0deaaa8fe8f9f57355a490d16f8e718385ee8dcf35e31360f9f9a8cc71d80b3e",
    ),
    (
      "core/value_preflight.mbt", "1d6ae77398b8236e6d2037bd669d1c1783b09e63b10c99f6bf8707255a188e92",
    ),
    (
      "core/value_composite.mbt", "01857fba4a3d65594b25ab251024eb164337b50a83752e85f923c4266d7cd9ca",
    ),
    (
      "access/session_value.mbt", "7e32a58bc59ce1879a0d62ffa975a27ea3a5ad95d353a1f9472cdba633c2dd5c",
    ),
    (
      "access/validation.mbt", "bc9985917df40fff7f63cdd01629f85d59d505741ffa578d23bca89b3a54e4a4",
    ),
    (
      "access/snapshot.mbt", "ca70d08d56801982eb37f0ccbc7c81b836da16224d270cfba764c21f59abdba1",
    ),
  ]
}

///|
/// Closed theorem inventory for `runtime/verification/Value.v`.
pub fn value_theorems() -> Array[String] {
  [
    "projection_sound", "projection_complete", "cache_exact", "construction_exact",
    "child_smaller", "checked_summary", "rejected_before_copy", "zero_rejected_effects",
    "successful_factory", "fields_in_order", "visit_sound", "validation_sound", "validated_snapshot",
    "invisible_case", "public_field_projection", "missing_field", "missing_case",
    "failure_publication", "validation_fuel",
  ]
}

///|
/// Runs the Value construction & snapshot validation verifier (`verify_value.py` port).
pub async fn verify_value(runtime : String, output_dir : String) -> String {
  let src_dir = runtime + "/src"
  let coq_src = runtime + "/verification/Value.v"
  let sources : Array[String] = [coq_src]
  for pkg in ["core", "registry", "access"] {
    for p in @fv_bridge.production_files(src_dir + "/" + pkg) {
      sources.push(p)
    }
  }
  let run = @fv_bridge.ProofRun::new(output_dir, runtime, sources)
  let solver = @fv_bridge.solver_path()
  run.pin(solver)
  for entry in value_sources() {
    run.pin(src_dir + "/" + entry.0, expected=Some(entry.1))
  }
  let prelude = "(set-logic ALL)\n(set-option :timeout 5000)\n(declare-const depth Int)\n(declare-const max_depth Int)\n(declare-const nodes Int)\n(declare-const max_nodes Int)\n"
  ignore(
    @fv_bridge.discharge_smt(
      solver,
      run.output,
      "value.bounds",
      [
        "(<= 0 depth)", "(<= depth max_depth)", "(<= 1 nodes)", "(<= nodes max_nodes)",
      ],
      "(and (<= 0 depth) (<= 1 nodes))",
      prelude,
    ),
  )
  for iface in @fv_bridge.backend_interfaces() {
    for item in value_typed_digests() {
      let tree = run.typed_tree(item.0, iface.0)
      if @host.sha256(@fv_bridge.normalize_ws(tree)) != item.1 {
        fail("unreviewed typed tree for " + item.0 + " on " + iface.0)
      }
    }
  }
  run.check_coq(coq_src, value_theorems())
  run.finish()
  value_theorems().length().to_string() +
  " closed value theorems, three typed backends and kernel replay passed"
}
