"""Release evidence must fail closed when any binding or required row is absent."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import release_validation as gate


REVISION = "a" * 40
CANDIDATE = "b" * 64
CONTRACT = hashlib.sha256(b"contract").hexdigest()
ROOT = Path(__file__).resolve().parents[2]
BACKEND_MODES = ("check", "test-debug", "test-release", "build-release")


def evidence_row(
    scenario_id: str,
    *,
    exit_code: int = 0,
    expected_exit_code: int = 0,
    executed_tests: int = 0,
    expected_compile_failure: bool | None = None,
    artifact: str | None = None,
) -> dict:
    row = {
        "scenario_id": scenario_id,
        "status": "PASS",
        "exit_code": exit_code,
        "expected_exit_code": expected_exit_code,
        "executed_tests": executed_tests,
        "artifact": artifact or f"{scenario_id}.log",
    }
    if expected_compile_failure is not None:
        row["expected_compile_failure"] = expected_compile_failure
    return row


def bound_report(**values) -> dict:
    return {
        "status": "PASS",
        "source_revision": REVISION,
        "candidate_sha256": CANDIDATE,
        "contract_revision": CONTRACT,
        **values,
    }


def matrix_rows() -> list[dict]:
    return [
        evidence_row(
            f"{backend}-{mode}",
            executed_tests=2 if mode.startswith("test-") else 0,
        )
        for backend in gate.BACKENDS for mode in BACKEND_MODES
    ]


def suite_reports() -> dict[str, dict]:
    snapshot_rows = [
        evidence_row(name) for name in ("format", "public-api", "moon-version", "moonc-version")
    ]
    snapshot_rows.extend(matrix_rows())
    for backend in gate.BACKENDS:
        for fixture in gate.FIXTURES:
            manifest = json.loads(
                (ROOT / "spec/fixtures" / fixture / "compile-fail.json").read_text()
            )
            snapshot_rows.extend(
                evidence_row(
                    f"{backend}-{fixture}-{item['id']}",
                    exit_code=1,
                    expected_compile_failure=item.get("diagnostic", "unexpected failure"),
                )
                for item in manifest
            )
    schema_rows = []
    for name in (
        "unit-tests", "validate-minimal", "validate-recursive", "validate-enum",
        "validate-generic-enum", "reject-invalid-unresolved",
        "reject-invalid-duplicate-key", "reject-infinite", "emit-ir-first",
        "emit-ir-second",
    ):
        expected = gate.EXPECTED_FAILURES.get(name, 0)
        schema_rows.append(evidence_row(
            name,
            exit_code=expected,
            expected_exit_code=expected,
            executed_tests=1 if name == "unit-tests" else 0,
        ))
    schema_rows.append(evidence_row(
        "deterministic-ir",
        artifact="emit-ir-first.log / emit-ir-second.log",
    ))
    generator_rows = [evidence_row("unit-tests", executed_tests=3)]
    generator_rows.extend(matrix_rows())
    for name in (
        "moon-version", "moonc-version", "moonrun-version", "node-version", "cc-version",
        "format-generated", "generate-minimal", "generate-enum", "generate-generic-enum",
        "generate-recursive", "transaction-regenerate", "check-clean",
        "check-unowned-extra", "deterministic-first", "deterministic-second",
    ):
        generator_rows.append(evidence_row(name))
    for name, expected in gate.EXPECTED_FAILURES.items():
        if name.startswith("check-"):
            generator_rows.append(evidence_row(
                name, exit_code=expected, expected_exit_code=expected,
            ))
    generator_rows.extend([
        evidence_row(
            "transaction-preserve-user-file",
            artifact="transaction-regenerate.log",
        ),
        evidence_row(
            "deterministic-generation",
            artifact="deterministic-first.log / deterministic-second.log",
        ),
    ])
    return {
        "snapshot": bound_report(
            results=snapshot_rows, api_baseline_status="PASS", toolchain_status="PASS",
        ),
        "schema": bound_report(results=schema_rows),
        "generator": bound_report(results=generator_rows, toolchain_status="PASS"),
    }


def benchmark_report() -> dict:
    timing = {"status": "PASS", "exit_code": 0, "runs": 2, "samples_s": [0.1, 0.2]}
    return bound_report(
        moon_bench=[{
            "backend": backend,
            "status": "PASS",
            "exit_code": 0,
            "executed_tests": 2,
            "benchmarks": [{"name": "first"}, {"name": "second"}],
            "log": f"{backend}.log",
        } for backend in gate.BACKENDS],
        python_timing={"validate-minimal": dict(timing), "generate-minimal": dict(timing)},
    )


def external_report() -> dict:
    names = (
        "generate-minimal", "generate-enum", "generate-generic-enum",
        "generate-recursive", "workspace-init", "workspace-sync", "format-consumer",
    )
    return bound_report(results=[
        *matrix_rows(), *(evidence_row(name) for name in names),
    ])


class ReleaseValidationTests(unittest.TestCase):
    def test_current_evidence_binds_candidate_contract_and_revision_tree(self):
        data = {
            "source_revision": REVISION,
            "candidate_sha256": CANDIDATE,
            "contract_revision": CONTRACT,
        }
        with patch.object(gate, "committed_digest", return_value=CANDIDATE):
            self.assertTrue(gate.current(data, Path("."), CANDIDATE, CONTRACT))
            self.assertFalse(gate.current({**data, "candidate_sha256": "c" * 64}, Path("."), CANDIDATE, CONTRACT))
            self.assertFalse(gate.current({**data, "contract_revision": "old"}, Path("."), CANDIDATE, CONTRACT))
            with patch.object(gate, "committed_digest", return_value="old"):
                self.assertFalse(gate.current(data, Path("."), CANDIDATE, CONTRACT))

    def test_missing_review_file_cannot_satisfy_review_gate(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(
                gate.review_receipt(Path(tmp) / "missing.json", Path(tmp), CANDIDATE, CONTRACT)["status"],
                "FAIL",
            )

    def test_review_receipt_requires_independence_scope_and_current_file_hashes(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            record = root / "docs/delivery/reviews/review.json"
            record.parent.mkdir(parents=True)
            reviewed = root / "core/value.mbt"
            reviewed.parent.mkdir()
            reviewed.write_text("value\n", encoding="utf-8")
            required = [
                "access/access.mbt", "access/limits.mbt", "access/walker.mbt",
                "registry/registry.mbt",
            ]
            for relative in required:
                path_value = root / relative
                path_value.parent.mkdir(parents=True, exist_ok=True)
                path_value.write_text(relative + "\n", encoding="utf-8")
            path = root / "review.json"
            receipt = {
                "format_version": 1,
                "scope": "implementation",
                "decision": "APPROVE WITH FOLLOW-UPS",
                "reviewer": "independent-runtime-review",
                "independent": True,
                "blocking_findings": [],
                "source_revision": REVISION,
                "candidate_sha256": CANDIDATE,
                "contract_revision": CONTRACT,
                "reviewed_files": {
                    "core/value.mbt": gate.sha256(reviewed),
                    **{
                        relative: gate.sha256(root / relative)
                        for relative in required
                    },
                },
            }
            record.write_text(json.dumps({
                **receipt,
                "findings": [],
                "validation": [{"command": "unit tests", "exit_code": 0}],
                "limitations": [],
            }), encoding="utf-8")
            receipt["record"] = {
                "path": "docs/delivery/reviews/review.json",
                "sha256": gate.sha256(record),
            }
            path.write_text(json.dumps(receipt), encoding="utf-8")
            with patch.object(gate, "committed_digest", return_value=CANDIDATE):
                self.assertEqual(gate.review_receipt(path, root, CANDIDATE, CONTRACT)["status"], "PASS")
                receipt["independent"] = False
                path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(gate.review_receipt(path, root, CANDIDATE, CONTRACT)["status"], "FAIL")
                receipt["independent"] = True
                receipt["reviewed_files"]["core/value.mbt"] = "stale"
                path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(gate.review_receipt(path, root, CANDIDATE, CONTRACT)["status"], "FAIL")

    def test_review_receipt_requires_bound_json_record_in_reviews_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            reviewed = root / "core/value.mbt"
            reviewed.parent.mkdir()
            reviewed.write_text("value\n", encoding="utf-8")
            required = [
                "access/access.mbt", "access/limits.mbt", "access/walker.mbt",
                "registry/registry.mbt",
            ]
            for relative in required:
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(relative + "\n", encoding="utf-8")
            receipt = {
                "format_version": 1,
                "scope": "implementation",
                "decision": "APPROVE",
                "reviewer": "independent-review",
                "independent": True,
                "blocking_findings": [],
                "source_revision": REVISION,
                "candidate_sha256": CANDIDATE,
                "contract_revision": CONTRACT,
                "reviewed_files": {
                    relative: gate.sha256(root / relative)
                    for relative in ["core/value.mbt", *required]
                },
            }
            record = {
                **receipt,
                "findings": [],
                "validation": [{"command": "tests", "exit_code": 0}],
                "limitations": [],
            }
            record_path = root / "docs/delivery/reviews/review.json"
            record_path.parent.mkdir(parents=True)
            record_path.write_text(json.dumps(record), encoding="utf-8")
            receipt["record"] = {
                "path": "docs/delivery/reviews/review.json",
                "sha256": gate.sha256(record_path),
            }
            receipt_path = root / "review.json"
            receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
            with patch.object(gate, "committed_digest", return_value=CANDIDATE):
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "PASS",
                )

                record["decision"] = "REJECT"
                record_path.write_text(json.dumps(record), encoding="utf-8")
                receipt["record"]["sha256"] = gate.sha256(record_path)
                receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "FAIL",
                )

                record["decision"] = "APPROVE"
                record["validation"] = []
                record_path.write_text(json.dumps(record), encoding="utf-8")
                receipt["record"]["sha256"] = gate.sha256(record_path)
                receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "FAIL",
                )

                record["validation"] = [{"command": "tests", "exit_code": 0}]
                record["findings"] = [{
                    "severity": "P1", "title": "blocking", "resolved": "false",
                }]
                record_path.write_text(json.dumps(record), encoding="utf-8")
                receipt["record"]["sha256"] = gate.sha256(record_path)
                receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "FAIL",
                )

                for severity, resolved in (("P1 ", True), ("PX", True), ("P0", True)):
                    record["findings"] = [{
                        "severity": severity, "resolved": resolved,
                    }]
                    record_path.write_text(json.dumps(record), encoding="utf-8")
                    receipt["record"]["sha256"] = gate.sha256(record_path)
                    receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                    self.assertEqual(
                        gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                        "FAIL",
                    )

                record["findings"] = []
                record["validation"] = [{"command": "tests", "exit_code": 1}]
                record_path.write_text(json.dumps(record), encoding="utf-8")
                receipt["record"]["sha256"] = gate.sha256(record_path)
                receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "FAIL",
                )

                for exit_code in (False, 0.0, "0"):
                    record["validation"] = [{"command": "tests", "exit_code": exit_code}]
                    record_path.write_text(json.dumps(record), encoding="utf-8")
                    receipt["record"]["sha256"] = gate.sha256(record_path)
                    receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                    self.assertEqual(
                        gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                        "FAIL",
                    )

                record["validation"] = [{"command": "tests", "exit_code": 0}]
                receipt["record"] = {
                    "path": "review.json",
                    "sha256": gate.sha256(receipt_path),
                }
                receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "FAIL",
                )

                record_path.write_text(json.dumps(record), encoding="utf-8")
                receipt["record"] = {
                    "path": "docs/delivery/reviews/review.json",
                    "sha256": gate.sha256(record_path),
                }
                outside = root / "review.json.record"
                outside.write_text(json.dumps(record), encoding="utf-8")
                receipt["record"] = {
                    "path": "review.json.record",
                    "sha256": gate.sha256(outside),
                }
                receipt_path.write_text(json.dumps(receipt), encoding="utf-8")
                self.assertEqual(
                    gate.review_receipt(receipt_path, root, CANDIDATE, CONTRACT)["status"],
                    "FAIL",
                )

    def test_empty_or_failed_result_sets_are_rejected(self):
        self.assertEqual(gate.indexed({"results": []}), {})
        self.assertEqual(gate.indexed({"results": [{"scenario_id": "x", "status": "FAIL"}]}), {})
        self.assertEqual(gate.indexed({"results": [
            {"scenario_id": "x", "status": "PASS", "exit_code": 3},
        ]}), {})

    def test_indexed_enforces_expected_exit_codes_and_comparison_rows(self):
        data = {"results": [
            {"scenario_id": "version", "status": "PASS", "exit_code": 0},
            {
                "scenario_id": "reject-invalid-unresolved", "status": "PASS",
                "exit_code": 2, "expected_exit_code": 2,
            },
            {
                "scenario_id": "deterministic-ir", "status": "PASS",
                "artifact": "first.log / second.log",
            },
        ]}
        self.assertEqual(set(gate.indexed(data)), {
            "version", "reject-invalid-unresolved", "deterministic-ir",
        })
        data["results"][1]["exit_code"] = 0
        self.assertEqual(gate.indexed(data), {})
        data["results"][1]["exit_code"] = 2
        data["results"][2]["exit_code"] = 1
        self.assertEqual(gate.indexed(data), {})
        data["results"][2]["exit_code"] = 0
        data["results"][0]["executed_tests"] = True
        self.assertEqual(gate.indexed(data), {})

    def test_only_registered_compile_fail_scenarios_can_expect_nonzero_exit(self):
        scenario = next(iter(gate.COMPILE_FAILURES))
        compile_row = evidence_row(
            scenario, exit_code=1, expected_compile_failure="expected diagnostic",
        )
        self.assertIn(scenario, gate.indexed({"results": [compile_row]}))

        ordinary = evidence_row("unit-tests")
        ordinary_null = evidence_row("unit-tests", expected_compile_failure=None)
        self.assertEqual(gate.indexed({
            "results": [evidence_row(
                "unit-tests", exit_code=9, expected_compile_failure=True,
                executed_tests=1,
            )],
        }), {})
        self.assertEqual(gate.indexed({
            "results": [evidence_row(
                scenario, exit_code=1, expected_compile_failure="fake",
            )],
        }).keys(), {scenario})
        self.assertEqual(gate.indexed({"results": [ordinary]}), {
            "unit-tests": ordinary,
        })
        self.assertEqual(gate.indexed({"results": [ordinary_null]}), {
            "unit-tests": ordinary_null,
        })

    def test_required_logs_enumerates_split_comparison_inputs(self):
        data = {"results": [
            {"artifact": "first.log / second.log"},
            {"artifact": "third.log"},
        ]}
        self.assertEqual(gate.required_logs(data, "schema"), {
            "artifacts/schema/first.log",
            "artifacts/schema/second.log",
            "artifacts/schema/third.log",
        })
        self.assertIsNone(gate.required_logs({"results": [{}]}, "schema"))
        self.assertIsNone(gate.required_logs({
            "results": [{"artifact": "../outside.log"}],
        }, "schema"))

    def test_backend_matrix_requires_all_modes_and_positive_tests(self):
        rows = {
            f"{backend}-{mode}": {
                "status": "PASS", "exit_code": 0,
                "executed_tests": 1 if mode.startswith("test-") else 0,
            }
            for backend in gate.BACKENDS for mode in gate.MODES
        }
        self.assertTrue(gate.matrix_valid(rows))
        del rows["js-test-release"]
        self.assertFalse(gate.matrix_valid(rows))
        rows["js-test-release"] = {"status": "PASS", "exit_code": 0, "executed_tests": 0}
        self.assertFalse(gate.matrix_valid(rows))

    def test_benchmark_gate_rejects_missing_and_mismatched_measurements(self):
        report = {
            "status": "PASS", "candidate_sha256": CANDIDATE,
            "contract_revision": CONTRACT, "source_revision": REVISION,
            "moon_bench": [{
                "backend": backend, "status": "PASS", "exit_code": 0,
                "executed_tests": 1, "benchmarks": [{"name": "bench"}],
            } for backend in gate.BACKENDS],
            "python_timing": {name: {
                "status": "PASS", "exit_code": 0, "runs": 1, "samples_s": [0.1],
            } for name in ("validate-minimal", "generate-minimal")},
        }
        with tempfile.TemporaryDirectory() as tmp, patch.object(
            gate, "committed_digest", return_value=CANDIDATE
        ):
            self.assertTrue(gate.bench_valid(report, Path(tmp), CANDIDATE, CONTRACT))
            report["moon_bench"][0]["benchmarks"] = []
            self.assertFalse(gate.bench_valid(report, Path(tmp), CANDIDATE, CONTRACT))

    def test_artifact_paths_cannot_escape_or_follow_symlinks(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            outside = root.parent / (root.name + "-outside")
            outside.write_text("outside", encoding="utf-8")
            self.addCleanup(lambda: outside.unlink(missing_ok=True))
            self.assertIsNone(gate.resolve_artifact(root, "../" + outside.name))
            link = root / "link"
            link.symlink_to(outside)
            self.assertIsNone(gate.resolve_artifact(root, "link"))

    def test_empty_or_mismatched_clean_clone_bundle_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for fixture in gate.FIXTURES:
                relative = Path("spec/fixtures") / fixture / "compile-fail.json"
                target = root / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / relative, target)
            base = root / "_build/evidence/clean-clone"
            base.mkdir(parents=True)
            binding = {"source_revision": REVISION, "candidate_sha256": CANDIDATE, "contract_revision": CONTRACT}
            (base / "report.json").write_text(json.dumps({"status": "PASS", **binding}), encoding="utf-8")
            with patch.object(gate, "committed_digest", return_value=CANDIDATE):
                valid, _, reports = gate.clean_bundle(root, CANDIDATE, CONTRACT)
            self.assertFalse(valid)
            self.assertEqual(reports, {})

    def test_clean_clone_bundle_requires_complete_bound_reports_and_logs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for fixture in gate.FIXTURES:
                relative = Path("spec/fixtures") / fixture / "compile-fail.json"
                target = root / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ROOT / relative, target)
            base = root / "_build/evidence/clean-clone"
            artifacts = base / "artifacts"
            reports = suite_reports()
            bench = benchmark_report()
            external = external_report()
            payloads = {
                **{f"{name}/report.json": data for name, data in reports.items()},
                "bench/report.json": bench,
                "external-module/report.json": external,
            }
            for relative, data in payloads.items():
                path = artifacts / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(json.dumps(data), encoding="utf-8")
                for row in data.get("results", []):
                    for log in row.get("artifact", "").split(" / "):
                        log_path = path.parent / log
                        log_path.parent.mkdir(parents=True, exist_ok=True)
                        log_path.write_text(f"{row['scenario_id']}\n", encoding="utf-8")
                for row in data.get("moon_bench", []):
                    (path.parent / row["log"]).write_text(row["backend"] + "\n", encoding="utf-8")
            summaries = []
            for name, data in reports.items():
                path = artifacts / name / "report.json"
                summaries.append({
                    "name": name,
                    "status": "PASS",
                    "exit_code": 0,
                    "executed_tests": sum(row["executed_tests"] for row in data["results"]),
                    "scenarios": len(data["results"]),
                    "report_sha256": gate.sha256(path),
                })
            release = bound_report(suites=summaries)
            release_path = artifacts / "release/report.json"
            release_path.parent.mkdir(parents=True, exist_ok=True)
            release_path.write_text(json.dumps(release), encoding="utf-8")
            for name in gate.SUITES:
                (artifacts / "release" / f"{name}.log").write_text(name + "\n", encoding="utf-8")
            clean = bound_report(
                clone_head=REVISION,
                clone_clean_before=True,
                clone_clean_after=True,
                clone_exit_code=0,
                clone_candidate_sha256=CANDIDATE,
                clone_contract_revision=CONTRACT,
                bench_exit_code=0,
                external_exit_code=0,
                release_exit_code=0,
                release_report={
                    "path": "artifacts/release/report.json",
                    "sha256": gate.sha256(release_path),
                },
                bench_report={
                    "path": "artifacts/bench/report.json",
                    "sha256": gate.sha256(artifacts / "bench/report.json"),
                },
                external_report={
                    "path": "artifacts/external-module/report.json",
                    "sha256": gate.sha256(artifacts / "external-module/report.json"),
                },
            )
            clean_path = base / "report.json"
            clean_path.write_text(json.dumps(clean), encoding="utf-8")

            clean["artifacts"] = [
                {"path": path.relative_to(base).as_posix(), "sha256": gate.sha256(path)}
                for path in sorted(artifacts.rglob("*")) if path.is_file()
            ]
            clean_path.write_text(json.dumps(clean), encoding="utf-8")
            with patch.object(gate, "committed_digest", return_value=CANDIDATE):
                valid, _, loaded = gate.clean_bundle(root, CANDIDATE, CONTRACT)
                self.assertTrue(valid)
                self.assertEqual(set(loaded), {*gate.SUITES, "bench", "external-module"})

                missing = artifacts / "generator/check-clean.log"
                missing.unlink()
                clean["artifacts"] = [
                    row for row in clean["artifacts"] if row["path"] != "artifacts/generator/check-clean.log"
                ]
                clean_path.write_text(json.dumps(clean), encoding="utf-8")
                self.assertFalse(gate.clean_bundle(root, CANDIDATE, CONTRACT)[0])
                missing.write_text("check-clean\n", encoding="utf-8")
                clean["artifacts"].append({
                    "path": "artifacts/generator/check-clean.log",
                    "sha256": gate.sha256(missing),
                })
                clean_path.write_text(json.dumps(clean), encoding="utf-8")
                self.assertTrue(gate.clean_bundle(root, CANDIDATE, CONTRACT)[0])

                reports["schema"]["results"][0]["executed_tests"] = 0
                schema_path = artifacts / "schema/report.json"
                schema_path.write_text(json.dumps(reports["schema"]), encoding="utf-8")
                summary = next(row for row in release["suites"] if row["name"] == "schema")
                summary["report_sha256"] = gate.sha256(schema_path)
                summary["executed_tests"] -= 1
                release_path.write_text(json.dumps(release), encoding="utf-8")
                clean["release_report"]["sha256"] = gate.sha256(release_path)
                for row in clean["artifacts"]:
                    if row["path"] == "artifacts/release/report.json":
                        row["sha256"] = gate.sha256(release_path)
                    elif row["path"] == "artifacts/schema/report.json":
                        row["sha256"] = gate.sha256(schema_path)
                clean_path.write_text(json.dumps(clean), encoding="utf-8")
                self.assertFalse(gate.clean_bundle(root, CANDIDATE, CONTRACT)[0])


if __name__ == "__main__":
    unittest.main()
