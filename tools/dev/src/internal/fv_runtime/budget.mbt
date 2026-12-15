///|
/// Closed theorem inventory for `runtime/verification/Budget.v`.
pub fn budget_theorems() -> Array[String] {
  [
    "initial_position", "child_index", "ancestor_order", "parent_termination", "empty_index",
    "install_child", "coverage_exact", "initial_bounds", "charge_success", "charge_rejection",
    "account_success", "account_repeat", "shared_occurrences", "reserve_step", "rooted_ancestry",
    "reserve_bounded", "reserve_idempotent", "case_free", "reserve_frame", "reserve_exact",
    "reserved_payment", "prepaid_occurrences", "account_failure", "descent_measure",
    "controlled_termination", "completed_termination", "validation_total", "validation_window",
  ]
}

///|
/// Pinned budget verification source digests (`runtime/src/access/...`).
pub fn budget_sources() -> Array[(String, String)] {
  [
    (
      "limits.mbt", "ed864330eda4a0f867d4cac3d511c2f16a5a9b40c4e378a6c60c1f8dd43eebd2",
    ),
    (
      "session.mbt", "43ae951af00aeb63b4407ccfe8425f07eba4e623ac5150238ab70531bed80071",
    ),
    (
      "walker.mbt", "695845f42d4aca13713c10fe4fd48dc0854737f967812211a8b9f8feef20b73a",
    ),
    (
      "snapshot.mbt", "ca70d08d56801982eb37f0ccbc7c81b836da16224d270cfba764c21f59abdba1",
    ),
    (
      "session_value.mbt", "7e32a58bc59ce1879a0d62ffa975a27ea3a5ad95d353a1f9472cdba633c2dd5c",
    ),
    (
      "validation.mbt", "bc9985917df40fff7f63cdd01629f85d59d505741ffa578d23bca89b3a54e4a4",
    ),
    (
      "internal/budget/charge.mbt", "33faf52f852d06969c0e32a7ab63ecf1d21543965c0670179b9a84f018e34291",
    ),
    (
      "internal/budget/counters.mbt", "1f7d7ac1396ea3bc1d19363c15ab729aaf984fb97ac82d9ec7a0e2aecaac55cb",
    ),
  ]
}

///|
/// Runs the snapshot budget & recursion bound verifier (`verify_budget.py` port).
pub async fn verify_budget(runtime : String, output_dir : String) -> String {
  let access_dir = runtime + "/src/access"
  let coq_src = runtime + "/verification/Budget.v"
  let sources : Array[String] = [coq_src]
  for entry in budget_sources() {
    sources.push(access_dir + "/" + entry.0)
  }
  let run = @fv_bridge.ProofRun::new(output_dir, runtime, sources)
  let solver = @fv_bridge.solver_path()
  run.pin(solver)
  for entry in budget_sources() {
    run.pin(access_dir + "/" + entry.0, expected=Some(entry.1))
  }
  let prelude = "(set-logic QF_LIA)\n(declare-const used Int)\n(declare-const count Int)\n(declare-const limit Int)\n(declare-const depth Int)\n"
  ignore(
    @fv_bridge.discharge_smt(
      solver,
      run.output,
      "budget.charge_bound",
      [
        "(<= 0 used)", "(<= used limit)", "(<= 0 count)", "(<= count (- limit used))",
      ],
      "(<= (+ used count) limit)",
      prelude,
    ),
  )
  ignore(
    @fv_bridge.discharge_smt(
      solver,
      run.output,
      "budget.depth_step",
      ["(<= 0 depth)", "(< depth limit)"],
      "(<= (+ depth 1) limit)",
      prelude,
    ),
  )
  for iface in @fv_bridge.backend_interfaces() {
    ignore(run.typed_tree("access", iface.0))
  }
  run.check_coq(coq_src, budget_theorems())
  run.finish()
  budget_theorems().length().to_string() +
  " closed budget theorems, three typed backends and kernel replay passed"
}
