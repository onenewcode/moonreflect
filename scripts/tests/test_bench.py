"""Regression checks for benchmark evidence aggregation, without running MoonBit."""

from __future__ import annotations

from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch


sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import verify_bench as bench


def output(*, total: int = 2, parsed: int = 2, failed: int = 0) -> str:
    return "".join(
        f'[module] bench benchmarks/bench_test.mbt:1 ("bench case {index}") ok\n'
        "time (mean ± σ) range (min … max)\n"
        "  1.25 µs ± 0.10 µs\n"
        for index in range(parsed)
    ) + f"Total tests: {total}, passed: {total - failed}, failed: {failed}.\n"


class BenchmarkEvidenceTests(unittest.TestCase):
    def run_bench(self, *, backend=None, timing_failure=None, version_failure=False):
        with tempfile.TemporaryDirectory(prefix="moonreflect-test-bench-") as tmp:
            root = Path(tmp)
            (root / "spec").mkdir()
            (root / "spec/contract.md").write_text("test contract", encoding="utf-8")
            evidence = root / "evidence"

            def run(command, **kwargs):
                if command[:2] == ["git", "rev-parse"]:
                    return SimpleNamespace(returncode=0, stdout="a" * 40 + "\n")
                if command[:2] == ["moon", "bench"]:
                    target = command[command.index("--target") + 1]
                    code, text = (backend or {}).get(target, (0, output()))
                    return SimpleNamespace(returncode=code, stdout=text)
                if len(command) > 1 and str(command[1]).endswith("main.py"):
                    phase = "validate" if "--validate" in command else "generate"
                    code = 7 if phase == timing_failure else 0
                    return SimpleNamespace(returncode=code, stdout="timing output\n")
                code = 1 if version_failure and command == ["moon", "version"] else 0
                return SimpleNamespace(returncode=code, stdout="tool version\n")

            with (
                patch.object(bench, "ROOT", root),
                patch.object(bench, "EVIDENCE", evidence),
                patch.object(bench, "candidate_digest", return_value="b" * 64),
                patch.object(bench.platform, "platform", return_value="test platform"),
                patch.object(bench.subprocess, "run", side_effect=run),
                redirect_stdout(StringIO()),
            ):
                code = bench.main()
            return code, json.loads((evidence / "report.json").read_text())

    def test_all_backend_and_python_measurements_pass(self):
        code, report = self.run_bench()
        self.assertEqual(code, 0)
        self.assertEqual(report["status"], "PASS")
        self.assertEqual(len(report["moon_bench"]), 3)
        for row in report["moon_bench"]:
            self.assertEqual(row["executed_tests"], len(row["benchmarks"]))
        for row in report["python_timing"].values():
            self.assertEqual(row["runs"], 5)
            self.assertEqual(len(row["samples_s"]), 5)
            self.assertEqual(row["exit_code"], 0)

    def test_first_backend_failure_survives_later_successes(self):
        code, report = self.run_bench(
            backend={"wasm-gc": (1, output(failed=1))}
        )
        self.assertEqual(code, 1)
        self.assertEqual(report["status"], "FAIL")
        self.assertEqual(report["moon_bench"][0]["status"], "FAIL")
        self.assertEqual(report["moon_bench"][-1]["status"], "PASS")
        self.assertEqual(report["python_timing"]["generate-minimal"]["status"], "PASS")

    def test_python_validation_failure_survives_generation_success(self):
        code, report = self.run_bench(timing_failure="validate")
        self.assertEqual(code, 1)
        self.assertEqual(report["status"], "FAIL")
        failed = report["python_timing"]["validate-minimal"]
        self.assertEqual(failed["exit_code"], 7)
        self.assertEqual(failed["runs"], 1)
        self.assertEqual(len(failed["samples_s"]), 1)
        self.assertEqual(report["python_timing"]["generate-minimal"]["status"], "PASS")

    def test_successful_command_without_timing_data_is_rejected(self):
        code, report = self.run_bench(backend={"js": (0, output(parsed=0))})
        self.assertEqual(code, 1)
        self.assertEqual(report["moon_bench"][1]["status"], "FAIL")

    def test_partial_timing_data_is_rejected(self):
        code, _ = self.run_bench(backend={"native": (0, output(parsed=1))})
        self.assertEqual(code, 1)

    def test_zero_executed_benchmarks_are_rejected(self):
        code, _ = self.run_bench(backend={"native": (0, output(total=0, parsed=0))})
        self.assertEqual(code, 1)

    def test_version_command_failure_survives_benchmark_success(self):
        code, report = self.run_bench(version_failure=True)
        self.assertEqual(code, 1)
        self.assertEqual(report["status"], "FAIL")

    def test_no_python_timing_runs_cannot_pass(self):
        self.assertEqual(bench.timed(["unused"], {}, runs=0)["status"], "FAIL")


if __name__ == "__main__":
    unittest.main()
