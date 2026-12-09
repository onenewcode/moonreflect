#!/usr/bin/env python3
"""Record the M3/M4 performance baseline without release thresholds."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import platform
import re
import statistics
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone

from release_evidence import candidate_digest


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "_build/evidence/bench"
BACKENDS = ("wasm-gc", "js", "native")
BENCH_NAME = re.compile(r'bench .* \("([^"]+)"\) ok')
BENCH_TIME = re.compile(r"^\s*(\d+\.\d+)\s+(ns|µs|ms|s)\s+±")
TEST_TOTAL = re.compile(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_benchmarks(output: str) -> list[dict]:
    benchmarks: list[dict] = []
    pending: str | None = None
    waiting = False
    for line in output.splitlines():
        match = BENCH_NAME.search(line)
        if match:
            pending = match.group(1)
            waiting = False
            continue
        if pending is not None and "time (mean" in line:
            waiting = True
            continue
        if waiting:
            timing = BENCH_TIME.match(line)
            if timing:
                benchmarks.append(
                    {
                        "name": pending,
                        "mean": timing.group(1),
                        "unit": timing.group(2),
                        "raw": line.strip(),
                    }
                )
                pending = None
                waiting = False
    return benchmarks


def timed(command: list[str], env: dict[str, str], runs: int = 5) -> dict:
    if runs <= 0:
        return {"status": "FAIL", "runs": 0, "error": "no timing runs requested"}
    samples: list[float] = []
    last_output = ""
    for _ in range(runs):
        start = time.perf_counter()
        completed = subprocess.run(
            command,
            cwd=ROOT,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        samples.append(time.perf_counter() - start)
        last_output = completed.stdout
        if completed.returncode != 0:
            return {
                "status": "FAIL",
                "exit_code": completed.returncode,
                "runs": len(samples),
                "samples_s": samples,
                "output": last_output,
            }
    return {
        "status": "PASS",
        "exit_code": 0,
        "runs": runs,
        "min_s": min(samples),
        "median_s": statistics.median(samples),
        "max_s": max(samples),
        "samples_s": samples,
    }


def main() -> int:
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    toolchain = env.get("MOONREFLECT_TOOLCHAIN_BIN", "")
    if toolchain:
        env["PATH"] = toolchain + os.pathsep + env.get("PATH", "")
    source = subprocess.run(
        ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, capture_output=True
    )
    success = source.returncode == 0 and bool(source.stdout.strip())
    report = {
        "scope": (
            "M3/M4 performance baseline only; no release thresholds or "
            "cross-language comparison"
        ),
        "started_utc": datetime.now(timezone.utc).isoformat(),
        "source_revision": source.stdout.strip(),
        "contract_revision": sha256(ROOT / "spec/contract.md"),
        "candidate_sha256": candidate_digest(ROOT),
        "platform": platform.platform(),
        "python": sys.version,
        "toolchain": {},
        "moon_bench": [],
        "python_timing": {},
        "status": "PASS" if success else "FAIL",
    }
    for name, command in (
        ("moon", ["moon", "version"]),
        ("moonc", ["moonc", "-v"]),
        ("node", ["node", "--version"]),
        ("cc", ["cc", "--version"]),
    ):
        completed = subprocess.run(
            command,
            cwd=ROOT,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        report["toolchain"][name] = completed.stdout.strip()
        success = completed.returncode == 0 and success

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )

    for backend in BACKENDS:
        completed = subprocess.run(
            [
                "moon",
                "bench",
                "benchmarks",
                "--target",
                backend,
                "--release",
                "--deny-warn",
            ],
            cwd=ROOT,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        (EVIDENCE / f"{backend}.log").write_text(
            completed.stdout,
            encoding="utf-8",
        )
        counts = [tuple(map(int, m)) for m in TEST_TOTAL.findall(completed.stdout)]
        total = sum(item[0] for item in counts)
        benchmarks = parse_benchmarks(completed.stdout)
        ok = (
            completed.returncode == 0
            and total > 0
            and len(benchmarks) == total
            and all(t == p and f == 0 for t, p, f in counts)
        )
        report["moon_bench"].append(
            {
                "backend": backend,
                "status": "PASS" if ok else "FAIL",
                "exit_code": completed.returncode,
                "executed_tests": total,
                "benchmarks": benchmarks,
                "log": f"{backend}.log",
            }
        )
        success = ok and success
        report["status"] = "PASS" if success else "FAIL"
        save()
        print(
            f"bench-{backend}: {'PASS' if ok else 'FAIL'} "
            f"(exit {completed.returncode}, benchmarks {len(benchmarks)})"
        )

    tool = ROOT / "tools/moonreflect-gen/main.py"
    report["python_timing"]["validate-minimal"] = timed(
        [
            sys.executable,
            str(tool),
            "--schema",
            "spec/fixtures/m4-schema/minimal.json",
            "--validate",
        ],
        env,
    )
    with tempfile.TemporaryDirectory(prefix="moonreflect-bench-gen-") as temporary:
        report["python_timing"]["generate-minimal"] = timed(
            [
                sys.executable,
                str(tool),
                "--schema",
                "spec/fixtures/m4-schema/minimal.json",
                "--out",
                str(Path(temporary) / "generated"),
            ],
            env,
        )
    for name, timing in report["python_timing"].items():
        ok = (
            timing.get("status") == "PASS"
            and timing.get("exit_code") == 0
            and timing.get("runs", 0) > 0
            and len(timing.get("samples_s", [])) == timing.get("runs")
        )
        success = ok and success
        report["status"] = "PASS" if success else "FAIL"
        print(f"python-{name}: {'PASS' if ok else 'FAIL'}")
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    save()
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
