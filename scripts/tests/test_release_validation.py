"""Release evidence must fail closed when any binding or required row is absent."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import release_validation as gate


REVISION = "a" * 40
CANDIDATE = "b" * 64
CONTRACT = hashlib.sha256(b"contract").hexdigest()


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
            record = root / "review.md"
            record.write_text("independent review\n", encoding="utf-8")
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
                "record": {"path": "review.md", "sha256": gate.sha256(record)},
                "reviewed_files": {
                    "core/value.mbt": gate.sha256(reviewed),
                    **{
                        relative: gate.sha256(root / relative)
                        for relative in required
                    },
                },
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

    def test_empty_or_failed_result_sets_are_rejected(self):
        self.assertEqual(gate.indexed({"results": []}), {})
        self.assertEqual(gate.indexed({"results": [{"scenario_id": "x", "status": "FAIL"}]}), {})
        self.assertEqual(gate.indexed({"results": [
            {"scenario_id": "x", "status": "PASS", "exit_code": 3},
        ]}), {})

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
            base = root / "_build/evidence/clean-clone"
            base.mkdir(parents=True)
            binding = {"source_revision": REVISION, "candidate_sha256": CANDIDATE, "contract_revision": CONTRACT}
            (base / "report.json").write_text(json.dumps({"status": "PASS", **binding}), encoding="utf-8")
            with patch.object(gate, "committed_digest", return_value=CANDIDATE):
                valid, _, reports = gate.clean_bundle(root, CANDIDATE, CONTRACT)
            self.assertFalse(valid)
            self.assertEqual(reports, {})


if __name__ == "__main__":
    unittest.main()
