///|
/// Aggregates the individually executed native suites and fails if any required
/// report is missing, malformed, stale, or marked FAIL. Independent review
/// receipts are separate; their absence keeps strict release NOT READY and does
/// not turn executable evidence into a release approval.
/// Counts are summed only from matching child reports with verified test logs.
async fn release_suite(report : @evidence.Report) -> Unit {
  let suites = [
    "identity", "metadata", "registry", "value", "value-composite", "snapshot", "schema",
    "generator", "external-module", "bench",
  ]
  let mut ready = true
  for suite in suites {
    let directory = report.root() + "/_build/evidence/" + suite
    let data = @evidence.load_report(directory + "/report.json")
    let diagnostics = negative_diagnostics(report.root(), suite)
    let tests = if suite_rows_exact(suite, data, diagnostics) {
      @evidence.verified_test_total(data, directory)
    } else {
      None
    }
    let valid = @evidence.report_binding_valid(
        data,
        report.data(),
        committed=true,
      ) &&
      @host.get_string(data, "scope") == suite &&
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
async fn clean_clone_suite(report : @evidence.Report) -> Unit {
  let workspace = @fs.tmpdir(prefix="moonreflect-clean-clone ")
  let clone = workspace + "/source"
  let cloned = report.run("clone-git", [
    "git",
    "clone",
    "--no-checkout",
    "--no-hardlinks",
    "--quiet",
    report.root(),
    clone,
  ])
  if cloned.code == 0 {
    let checkout = report.run(
      "clone-head",
      ["git", "checkout", "--quiet", "--detach", report.revision()],
      cwd=clone,
    )
    if checkout.code != 0 {
      @fs.remove(workspace, recursive=true, allow_missing=true)
      return
    }
    for
      suite in [
        "identity", "metadata", "registry", "value", "value-composite", "snapshot",
        "schema", "generator", "external-module", "bench",
      ] {
      let result = report.run(
        "clean-" + suite,
        [
          "moon", "-C", "tools/dev", "run", "src/cmd/main", "--target", "native",
          "--", suite,
        ],
        cwd=clone,
        overrides=Map([("MOONREFLECT_DEV", ""), ("MOONREFLECT_GENERATOR", "")]),
      )
      let directory = clone + "/_build/evidence/" + suite
      let data = @evidence.load_report(directory + "/report.json")
      let diagnostics = negative_diagnostics(report.root(), suite)
      let tests = if suite_rows_exact(suite, data, diagnostics) {
        @evidence.verified_test_total(data, directory)
      } else {
        None
      }
      let valid = result.code == 0 &&
        @host.get_string(data, "scope") == suite &&
        @evidence.report_binding_valid(data, report.data(), committed=true) &&
        tests is Some(_)
      if @fs.exists(directory) {
        @host.copy_tree(directory, report.directory() + "/children/" + suite)
      }
      let bytes = @fs.read_binary(directory + "/report.json") catch { _ => b"" }
      report.compare(
        "clean-" + suite + "-evidence",
        valid,
        @host.json_object([
          ("report_sha256", @host.json_string(@host.sha256_hex(bytes))),
          (
            "candidate_sha256",
            @host.json_string(@host.get_string(data, "candidate_sha256")),
          ),
          (
            "source_revision",
            @host.json_string(@host.get_string(data, "source_revision")),
          ),
        ]).stringify(indent=2),
        tests=if valid { tests.unwrap_or(0) } else { 0 },
      )
    }
  }
  @fs.remove(workspace, recursive=true, allow_missing=true)
}
