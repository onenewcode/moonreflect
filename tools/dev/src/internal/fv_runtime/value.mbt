///|
/// Pinned typed-tree SHA-256 digests for `core` and `read`.
pub fn value_typed_digests() -> Array[(String, String)] {
  [
    ("core", "758c585887c8eb50342dfd811391154deaa126f9c5f96d15e4aaf5554d709914"),
    ("read", "a2ebda378ac24f5ebacbafa54be74884525c0b1b9eb1da707466e482bab404ff"),
  ]
}

///|
/// Pinned Value verification source digests (`runtime/src/...`).
pub fn value_sources() -> Array[(String, String)] {
  [
    (
      "core/value.mbt", "7a32d4859a29575070b5185c6c942e5e862e1b56b969bf7bcf4afe595845ad91",
    ),
    (
      "core/value_projection.mbt", "8d4df55dc7122e5a9643eae9b4b4800e168bf8b0c5dff9d94a6ac4bee49786ee",
    ),
    (
      "core/value_preflight.mbt", "1d6ae77398b8236e6d2037bd669d1c1783b09e63b10c99f6bf8707255a188e92",
    ),
    (
      "core/value_composite.mbt", "01857fba4a3d65594b25ab251024eb164337b50a83752e85f923c4266d7cd9ca",
    ),
    (
      "read/session_value.mbt", "7e32a58bc59ce1879a0d62ffa975a27ea3a5ad95d353a1f9472cdba633c2dd5c",
    ),
    (
      "read/validation.mbt", "af1cacb96f90a81a873065e2a036fba9b7d412162676674c7166bb336c533a5b",
    ),
    (
      "read/snapshot.mbt", "4f2c5f6feebf2ddad323f5a35a81d552c1df5230a1640c0247ee90f17cbc15e8",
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
  for pkg in ["core", "read"] {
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
