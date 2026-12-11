///|
async fn child_report_tests(data : @json.Json, directory : String) -> Int32? {
  if get_string(data, "status") != "PASS" || !logs_valid(data, directory) {
    return None
  }
  let rows = match indexed_rows(data) {
    Some(rows) => rows
    None => return None
  }
  let mut total = 0
  for _, row in rows {
    let count = get_int(row, "executed_tests").unwrap_or(-1)
    if count < 0 || total > 2147483647 - count {
      return None
    }
    let output = @fs.read_text(directory + "/" + get_string(row, "artifact")) catch {
      _ => return None
    }
    let (observed, valid) = test_counts(output)
    if count != observed || (count > 0 && !valid) {
      return None
    }
    total = total + count
  }
  if total > 0 && get_int(data, "executed_tests") == Some(total) {
    Some(total)
  } else {
    None
  }
}

///|
/// Aggregates the individually executed native suites and fails if any required
/// report is missing, malformed, stale, or marked FAIL. Independent review
/// receipts are separate; their absence keeps strict release NOT READY and does
/// not turn executable evidence into a release approval.
/// Counts are summed only from matching child reports with verified test logs.
async fn release_suite(report : Report) -> Unit {
  let suites = [
    "identity", "metadata", "registry", "value", "value-composite", "snapshot", "schema",
    "generator", "external-module", "bench",
  ]
  let mut ready = true
  for suite in suites {
    let directory = report.root + "/_build/evidence/" + suite
    let data = load_report(directory + "/report.json")
    let tests = child_report_tests(data, directory)
    let valid = report_binding_valid(data, report.data(), committed=true) &&
      get_string(data, "scope") == suite &&
      tests is Some(_)
    ready = ready && valid
    report.compare(
      "release-" + suite,
      valid,
      "aggregated " + suite,
      tests=if valid { tests.unwrap_or(0) } else { 0 },
    )
  }
  report.compare("release-executable-evidence", ready, "all executable suites")
}

///|
/// Reproduces the executable chain from a fresh clone of the exact HEAD, so
/// uncommitted worktree files cannot be mistaken for candidate evidence.
/// Retains each child report and log, and sums their verified executed tests.
async fn clean_clone_suite(report : Report) -> Unit {
  let workspace = @fs.tmpdir(prefix="moonreflect-clean-clone ")
  let clone = workspace + "/source"
  let cloned = report.run("clone-git", [
    "git",
    "clone",
    "--no-checkout",
    "--no-hardlinks",
    "--quiet",
    report.root,
    clone,
  ])
  if cloned.code == 0 {
    let checkout = report.run(
      "clone-head",
      ["git", "checkout", "--quiet", "--detach", report.revision],
      cwd=clone,
    )
    if checkout.code != 0 {
      @fs.remove(workspace, recursive=true, allow_missing=true)
      return
    }
    for suite in ["schema", "generator", "external-module", "bench"] {
      let result = report.run(
        "clean-" + suite,
        [
          "moon", "-C", "tools/moonreflect-dev", "run", "src", "--target", "native",
          "--", suite,
        ],
        cwd=clone,
        overrides=Map([("MOONREFLECT_DEV", ""), ("MOONREFLECT_GENERATOR", "")]),
      )
      let directory = clone + "/_build/evidence/" + suite
      let data = load_report(directory + "/report.json")
      let tests = child_report_tests(data, directory)
      let valid = result.code == 0 &&
        get_string(data, "scope") == suite &&
        report_binding_valid(data, report.data(), committed=true) &&
        tests is Some(_)
      if @fs.exists(directory) {
        copy_tree(directory, report.evidence + "/children/" + suite)
      }
      let bytes = @fs.read_binary(directory + "/report.json") catch { _ => b"" }
      report.compare(
        "clean-" + suite + "-evidence",
        valid,
        json_object([
          ("report_sha256", json_string(sha256_hex(bytes))),
          (
            "candidate_sha256",
            json_string(get_string(data, "candidate_sha256")),
          ),
          ("source_revision", json_string(get_string(data, "source_revision"))),
        ]).stringify(indent=2),
        tests=if valid { tests.unwrap_or(0) } else { 0 },
      )
    }
  }
  @fs.remove(workspace, recursive=true, allow_missing=true)
}
