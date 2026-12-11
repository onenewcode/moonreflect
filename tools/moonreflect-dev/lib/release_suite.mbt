///|
/// Aggregates the individually executed native suites and fails if any required
/// report is missing, malformed, stale, or marked FAIL. Independent review
/// receipts are separate; their absence keeps strict release NOT READY and does
/// not turn executable evidence into a release approval.
async fn release_suite(report : Report) -> Unit {
  let suites = [
    "identity", "metadata", "registry", "value", "value-composite", "snapshot", "schema",
    "generator", "external-module", "bench",
  ]
  let mut ready = true
  for suite in suites {
    let path = report.root + "/_build/evidence/" + suite + "/report.json"
    let data = load_report(path)
    let valid = report_binding_valid(data, data, committed=true) &&
      get_string(data, "status") == "PASS" &&
      !get_array(data, "results").is_empty()
    ready = ready && valid
    report.compare("release-" + suite, valid, "aggregated " + suite)
  }
  report.compare("release-executable-evidence", ready, "all executable suites")
}

///|
/// Reproduces the executable chain from a fresh clone of the exact HEAD, so
/// uncommitted worktree files cannot be mistaken for candidate evidence.
async fn clean_clone_suite(report : Report) -> Unit {
  let workspace = @fs.tmpdir(prefix="moonreflect-clean-clone ")
  let clone = workspace + "/source"
  let cloned = command(report.root, [
    "git",
    "clone",
    "--no-hardlinks",
    "--quiet",
    report.root,
    clone,
  ])
  report.compare("clone-git", cloned.code == 0, cloned.output)
  if cloned.code == 0 {
    for suite in ["schema", "generator", "external-module", "bench"] {
      let result = command(clone, [
        "moon", "run", "tools/moonreflect-dev/cli", "--target", "native", "--", suite,
      ])
      let valid = result.code == 0
      report.compare("clean-" + suite, valid, result.output)
    }
  }
  @fs.remove(workspace, recursive=true, allow_missing=true)
}
