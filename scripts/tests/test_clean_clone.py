"""Verify clean-clone evidence gates with isolated command/report fixtures."""

from __future__ import annotations

from contextlib import redirect_stdout
import hashlib
from io import StringIO
import json
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import verify_clean_clone as clean


REVISION = "a" * 40
CANDIDATE = "b" * 64
CONTRACT = "test contract\n"
FOLDERS = (
    "m1-identity", "m2-metadata", "m2-registry", "m3-value",
    "m3-value-composite", "m3-snapshot",
)
BINDING = {
    "source_revision": REVISION,
    "candidate_sha256": CANDIDATE,
    "contract_revision": hashlib.sha256(CONTRACT.encode()).hexdigest(),
}


def bound(**values):
    return {**BINDING, "status": "PASS", **values}


def backend_rows():
    return [
        {
            "scenario_id": f"{backend}-{mode}", "status": "PASS", "exit_code": 0,
            "executed_tests": 2 if mode.startswith("test-") else 0,
        }
        for backend in clean.BACKENDS for mode in clean.MODES
    ]


def suite_reports():
    schema_names = (
        "validate-minimal", "validate-recursive", "validate-enum", "validate-generic-enum",
        "reject-invalid-unresolved", "reject-invalid-duplicate-key", "reject-infinite",
        "emit-ir-first", "emit-ir-second", "deterministic-ir",
    )
    schema_rows = [{
        "scenario_id": name, "status": "PASS", "executed_tests": 0,
        "exit_code": 2 if name.startswith("reject-") else 0,
        "expected_exit_code": 2 if name.startswith("reject-") else 0,
    } for name in schema_names]
    unit = {"scenario_id": "unit-tests", "status": "PASS", "exit_code": 0, "executed_tests": 3}
    failures = [{
        "scenario_id": f"{backend}-{folder}-private", "status": "PASS",
        "exit_code": 1, "executed_tests": 0, "expected_compile_failure": "E4028",
    } for backend in clean.BACKENDS for folder in FOLDERS]
    return {
        "snapshot": bound(results=backend_rows() + failures, api_baseline_status="PASS", toolchain_status="PASS"),
        "schema": bound(results=[dict(unit), *schema_rows]),
        "generator": bound(results=[dict(unit), *backend_rows()], toolchain_status="PASS"),
    }


def bench_report():
    timing = {"status": "PASS", "exit_code": 0, "runs": 2, "samples_s": [0.1, 0.2]}
    return bound(
        moon_bench=[{
            "backend": backend, "status": "PASS", "exit_code": 0,
            "executed_tests": 2, "benchmarks": [{"name": "first"}, {"name": "second"}],
        } for backend in clean.BACKENDS],
        python_timing={"validate-minimal": dict(timing), "generate-minimal": dict(timing)},
    )


def external_report():
    names = (
        "generate-minimal", "generate-enum", "generate-generic-enum", "generate-recursive",
        "workspace-init", "workspace-sync", "format-consumer",
    )
    return bound(results=backend_rows() + [{
        "scenario_id": name, "status": "PASS", "exit_code": 0, "executed_tests": 0,
    } for name in names])


class CleanCloneTests(unittest.TestCase):
    def run_clone(self, *, exit_codes=None, mutate=None, dirty=None, bad_status_exit=False,
                  head=REVISION, clone_candidate=CANDIDATE, malformed=None, symlink=False):
        with tempfile.TemporaryDirectory(prefix="moonreflect-clean-test-") as tmp:
            root = Path(tmp) / "root"
            root.mkdir()
            (root / "spec").mkdir()
            (root / "spec/contract.md").write_text(CONTRACT)
            for folder in FOLDERS:
                path = root / "spec/fixtures" / folder / "compile-fail.json"
                path.parent.mkdir(parents=True)
                path.write_text('[{"id":"private"}]')
            evidence = root / "_build/evidence/clean-clone"
            calls = []
            status_calls = 0
            child_root = None
            suites = suite_reports()
            bench = bench_report()
            external = external_report()
            if mutate:
                mutate(suites, bench, external)

            def save(path, data):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(data) + "\n", encoding="utf-8")

            def run(command, **kwargs):
                nonlocal status_calls, child_root
                calls.append(list(command))
                if command[:2] == ["git", "clone"]:
                    child_root = Path(command[-1])
                    shutil.copytree(root / "spec", child_root / "spec")
                    return SimpleNamespace(returncode=0, stdout="cloned\n")
                if command[:2] == ["git", "rev-parse"]:
                    value = REVISION if Path(kwargs["cwd"]) == root else head
                    return SimpleNamespace(returncode=0, stdout=value + "\n")
                if command[:2] == ["git", "status"]:
                    status_calls += 1
                    text = " M core/value.mbt\n" if dirty == status_calls else ""
                    return SimpleNamespace(returncode=1 if bad_status_exit else 0, stdout=text)
                name = Path(command[1]).stem.removeprefix("verify_")
                stage = "external" if name == "external_module" else name
                bundle = child_root / "_build/evidence"
                if stage == "bench":
                    save(bundle / "bench/report.json", bench)
                    (bundle / "bench/wasm-gc.log").write_text("actual child benchmark output\n")
                elif stage == "external":
                    save(bundle / "external-module/report.json", external)
                elif stage == "release":
                    rows = []
                    for suite, data in suites.items():
                        path = bundle / suite / "report.json"
                        save(path, data)
                        rows.append({
                            "name": suite, "status": "PASS", "exit_code": 0,
                            "executed_tests": sum(row.get("executed_tests", 0) or 0 for row in data.get("results", [])),
                            "scenarios": len(data.get("results", [])),
                            "report_sha256": clean.sha256(path),
                        })
                    save(bundle / "release/report.json", bound(suites=rows, release_status="NOT READY"))
                    if malformed:
                        (bundle / malformed / "report.json").write_text("{not valid JSON")
                    if symlink:
                        (bundle / "leak.log").symlink_to(root / "spec/contract.md")
                return SimpleNamespace(returncode=(exit_codes or {}).get(stage, 0), stdout=stage + " output\n")

            def digest(path):
                return CANDIDATE if Path(path) == root else clone_candidate

            with (
                patch.object(clean, "ROOT", root),
                patch.object(clean, "EVIDENCE", evidence),
                patch.object(clean, "candidate_digest", side_effect=digest),
                patch.object(clean.subprocess, "run", side_effect=run),
                redirect_stdout(StringIO()),
            ):
                code = clean.main()
            report = json.loads((evidence / "report.json").read_text())
            saved_files = {}
            for row in report.get("artifacts", []):
                path = evidence / row["path"]
                self.assertTrue(path.is_file(), row["path"])
                self.assertEqual(clean.sha256(path), row["sha256"])
                saved_files[row["path"]] = path.read_text()
            if report.get("release_report"):
                path = evidence / report["release_report"]["path"]
                self.assertEqual(clean.sha256(path), report["release_report"]["sha256"])
            self.assertFalse(child_root.exists(), "temporary clone was not deleted")
            return code, report, calls, saved_files

    def test_preserves_full_bundle_and_does_not_claim_release_ready(self):
        code, report, calls, files = self.run_clone()
        self.assertEqual(code, 0)
        self.assertEqual(report["status"], "PASS")
        self.assertEqual(report["release_status"], "NOT READY")
        self.assertEqual(report["contract_revision"], BINDING["contract_revision"])
        self.assertEqual(report["candidate_sha256"], CANDIDATE)
        self.assertTrue(report["clone_clean_before"])
        self.assertTrue(report["clone_clean_after"])
        self.assertIn("artifacts/bench/wasm-gc.log", files)
        self.assertIn("actual child benchmark output", files["artifacts/bench/wasm-gc.log"])
        release_command = next(command for command in calls if "scripts/verify_release.py" in command)
        self.assertIn("--evidence-only", release_command)
        self.assertNotIn("--clean-clone-verified", release_command)
        self.assertEqual([row["name"] for row in report["suites"]], list(clean.SUITES))
        self.assertTrue(all(row["executed_tests"] > 0 for row in report["suites"]))

    def test_each_child_nonzero_exit_fails_even_with_pass_report(self):
        for stage in ("bench", "external", "release"):
            with self.subTest(stage=stage):
                code, report, _, files = self.run_clone(exit_codes={stage: 9})
                self.assertEqual(code, 1)
                self.assertEqual(report[f"{stage}_exit_code"], 9)
                self.assertEqual(report["status"], "FAIL")
                self.assertTrue(files, "failure evidence should still be preserved")

    def test_each_binding_mismatch_fails(self):
        for child in ("snapshot", "schema", "generator", "bench", "external"):
            for key in BINDING:
                with self.subTest(child=child, binding=key):
                    def mutate(suites, bench, external):
                        target = bench if child == "bench" else external if child == "external" else suites[child]
                        target[key] = "old"
                    code, _, _, _ = self.run_clone(mutate=mutate)
                    self.assertEqual(code, 1)

    def test_dirty_clone_before_or_after_is_rejected(self):
        for when in (1, 2):
            with self.subTest(when=when):
                code, report, _, _ = self.run_clone(dirty=when)
                self.assertEqual(code, 1)
                self.assertFalse(report["clone_clean_before" if when == 1 else "clone_clean_after"])

    def test_failed_git_status_cannot_prove_clean_clone(self):
        code, report, _, _ = self.run_clone(bad_status_exit=True)
        self.assertEqual(code, 1)
        self.assertFalse(report["clone_clean_before"])

    def test_clone_head_or_candidate_mismatch_is_rejected(self):
        for kwargs in ({"head": "c" * 40}, {"clone_candidate": "d" * 64}):
            with self.subTest(kwargs=kwargs):
                code, _, _, _ = self.run_clone(**kwargs)
                self.assertEqual(code, 1)

    def test_empty_suites_and_results_are_rejected(self):
        for child in ("snapshot", "schema", "generator"):
            with self.subTest(child=child):
                code, _, _, _ = self.run_clone(
                    mutate=lambda suites, bench, external: suites[child].update(results=[])
                )
                self.assertEqual(code, 1)

    def test_missing_backend_test_run_and_zero_count_are_rejected(self):
        for change in ("missing", "zero"):
            with self.subTest(change=change):
                def mutate(suites, bench, external):
                    rows = suites["snapshot"]["results"]
                    if change == "missing":
                        rows[:] = [row for row in rows if row["scenario_id"] != "js-test-release"]
                    else:
                        next(row for row in rows if row["scenario_id"] == "js-test-release")["executed_tests"] = 0
                code, _, _, _ = self.run_clone(mutate=mutate)
                self.assertEqual(code, 1)

    def test_missing_compile_fail_fixture_is_rejected(self):
        def mutate(suites, bench, external):
            suites["snapshot"]["results"].pop()
        code, _, _, _ = self.run_clone(mutate=mutate)
        self.assertEqual(code, 1)

    def test_failed_benchmark_cannot_be_hidden_by_top_level_pass(self):
        def mutate(suites, bench, external):
            bench["moon_bench"][0]["status"] = "FAIL"
        code, _, _, _ = self.run_clone(mutate=mutate)
        self.assertEqual(code, 1)

    def test_missing_benchmark_timings_are_rejected(self):
        def mutate(suites, bench, external):
            bench["moon_bench"][0]["benchmarks"] = []
        code, _, _, _ = self.run_clone(mutate=mutate)
        self.assertEqual(code, 1)

    def test_invalid_report_collection_shapes_are_rejected(self):
        for value in (None, {}, "invalid", [{"backend": []}]):
            with self.subTest(value=value):
                def mutate(suites, bench, external):
                    bench["moon_bench"] = value
                code, _, _, _ = self.run_clone(mutate=mutate)
                self.assertEqual(code, 1)

    def test_external_zero_tests_are_rejected(self):
        def mutate(suites, bench, external):
            next(row for row in external["results"] if row["scenario_id"] == "native-test-debug")["executed_tests"] = 0
        code, _, _, _ = self.run_clone(mutate=mutate)
        self.assertEqual(code, 1)

    def test_corrupt_child_reports_fail_without_crashing(self):
        for child in ("bench", "external-module", "release", "schema"):
            with self.subTest(child=child):
                code, report, _, _ = self.run_clone(malformed=child)
                self.assertEqual(code, 1)
                self.assertEqual(report["status"], "FAIL")

    def test_symlink_artifact_is_rejected_without_following_it(self):
        code, report, _, files = self.run_clone(symlink=True)
        self.assertEqual(code, 1)
        self.assertEqual(report["status"], "FAIL")
        self.assertIn("symbolic link", report["error"])
        self.assertFalse(files)

    def test_empty_release_summaries_are_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertFalse(clean.valid_release(bound(suites=[]), BINDING, Path(tmp), Path(tmp)))

    def test_report_digest_mismatch_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp)
            payload = bound(results=[{"scenario_id": "unit-tests", "status": "PASS", "exit_code": 0, "executed_tests": 3}])
            rows = []
            for name in clean.SUITES:
                path = source / name / "report.json"
                path.parent.mkdir()
                path.write_text(json.dumps(payload))
                rows.append({"name": name, "status": "PASS", "exit_code": 0, "scenarios": 1, "executed_tests": 3, "report_sha256": "wrong"})
            self.assertFalse(clean.valid_release(bound(suites=rows), BINDING, source, source))


if __name__ == "__main__":
    unittest.main()
