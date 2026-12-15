///|
/// Closed theorem inventory for `runtime/verification/Isolation.v`.
pub fn isolation_theorems() -> Array[String] {
  [
    "recursive_region", "disjoint_mutable", "frozen_reach", "source_write", "fresh_frame",
    "allocation", "empty_valid", "construction_heap", "writes_frame", "exact_cells",
    "exact_reach", "freeze_collection", "public_copy", "query_write", "nested_queries",
    "stable_publication", "copy_from_reachable",
  ]
}

///|
/// Escape-copy check sites across `access` and `registry`.
pub fn escape_sites() -> Array[(String, String, String, String)] {
  [
    ("session", "access/session", "  self.path.copy()\n", "  self.path\n"),
    ("descend", "access/path", "let next = path.copy()\n", "let next = path\n"),
    (
      "prefix", "access/path", "let path = prefix.copy()\n", "let path = prefix\n",
    ),
    (
      "enter", "access/walker", "(visitor.enter)(value, type_ref, path.copy(), depth)",
      "(visitor.enter)(value, type_ref, path, depth)",
    ),
    (
      "leave", "access/walker", "(visitor.leave)(value, type_ref, path.copy(), depth)",
      "(visitor.leave)(value, type_ref, path, depth)",
    ),
    (
      "descriptors", "registry/registry", "  self.ordered.copy()\n", "  self.ordered\n",
    ),
  ]
}

///|
/// Runs the recursive heap isolation verifier (`verify_isolation.py` port).
pub async fn verify_isolation(runtime : String, output_dir : String) -> String {
  let src_dir = runtime + "/src"
  let coq_src = runtime + "/verification/Isolation.v"
  let sources : Array[String] = [coq_src]
  for pkg in ["core", "registry", "access"] {
    for p in @fv_bridge.production_files(src_dir + "/" + pkg) {
      sources.push(p)
    }
  }
  let run = @fv_bridge.ProofRun::new(output_dir, runtime, sources)
  let solver = @fv_bridge.solver_path()
  run.pin(solver)
  let esc_prelude = "(set-logic ALL)\n(declare-sort Contents 0)\n(declare-const heap (Array Int Contents))\n(declare-const replacement Contents)\n(declare-const original Int)\n(declare-const fresh Int)\n"
  for site in escape_sites() {
    let (name, unit, copy_expr, alias_expr) = site
    let text = @fv_bridge.read_text(src_dir + "/" + unit + ".mbt")
    let has_copy = text.contains(copy_expr)
    let has_alias = text.contains(alias_expr)
    if has_copy == has_alias {
      fail("missing escape operation " + name)
    }
    let address = if has_copy { "fresh" } else { "original" }
    let after = "(store heap " + address + " replacement)"
    ignore(
      @fv_bridge.discharge_smt(
        solver,
        run.output,
        "escape." + name,
        ["(<= 0 original)", "(< original fresh)"],
        "(and (distinct original " +
        address +
        ") (= (select " +
        after +
        " original) (select heap original)))",
        esc_prelude,
      ),
    )
  }
  let api_digests = [
    ("core", "4516e8c313d07aaf024094454b8ff1d1b6ffe3aecf3d06b2dfa1fd435a46d224"),
    (
      "access", "4e26afbeb661436ddc37d639f8e6a1aa12fe17acf02db27bd3aa3907ff4a5add",
    ),
    (
      "registry", "6d69e3b92280c1642080f3809f765d4cd5db201f67cc3895a4fba0211854edc4",
    ),
  ]
  for entry in api_digests {
    run.pin(
      src_dir + "/" + entry.0 + "/pkg.generated.mbti",
      expected=Some(entry.1),
    )
  }
  for iface in @fv_bridge.backend_interfaces() {
    for item in value_typed_digests() {
      let tree = run.typed_tree(item.0, iface.0)
      if @host.sha256(@fv_bridge.normalize_ws(tree)) != item.1 {
        fail("unreviewed typed tree for " + item.0 + " on " + iface.0)
      }
    }
  }
  run.check_coq(coq_src, isolation_theorems())
  run.finish()
  isolation_theorems().length().to_string() +
  " closed isolation theorems, escape VCs, three typed backends and kernel replay passed"
}
