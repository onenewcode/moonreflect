#!/usr/bin/env python3
"""Aggregate M5 release evidence from the executable verification suites."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
from datetime import datetime, timezone


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "_build/evidence/release"
SUITES = (
    ("snapshot", "scripts/verify_snapshot.py"),
    ("schema", "scripts/verify_schema.py"),
    ("generator", "scripts/verify_generator.py"),
)
BACKENDS = ("wasm-gc", "js", "native")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--strict-release",
        action="store_true",
        help="return non-zero while the release status is not READY",
    )
    parser.add_argument(
        "--clean-clone-verified",
        action="store_true",
        help="the caller verified this run is from a clean clone",
    )
    parser.add_argument(
        "--independent-review-approved",
        action="store_true",
        help="an independent reviewer approved the implementation",
    )
    parser.add_argument(
        "--review-evidence",
        action="append",
        default=[],
        help="repeatable path to a signed review record (relative or absolute)",
    )
    args = parser.parse_args(argv)
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    toolchain = env.get("MOONREFLECT_TOOLCHAIN_BIN", "")
    if toolchain:
        env["PATH"] = toolchain + os.pathsep + env.get("PATH", "")
    report = {
        "scope": (
            "M5 release evidence aggregation for runtime, schema parser and "
            "generated consumers; independent review, performance baseline and "
            "clean-clone reproduction remain NOT RUN"
        ),
        "started_utc": datetime.now(timezone.utc).isoformat(),
        "source_revision": subprocess.run(
            ["git", "rev-parse", "HEAD"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        ).stdout.strip(),
        "contract_revision": sha256(ROOT / "spec/contract.md"),
        "platform": platform.platform(),
        "python": sys.version,
        "toolchain": {},
        "suites": [],
        "support_matrix": {},
        "checklist": [],
        "blockers": [],
        "release_status": "NOT READY",
        "results": [],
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

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )

    suite_reports: dict[str, dict] = {}
    success = True
    for name, script in SUITES:
        log_path = EVIDENCE / f"{name}.log"
        completed = subprocess.run(
            [sys.executable, str(ROOT / script)],
            cwd=ROOT,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        log_path.write_text(completed.stdout, encoding="utf-8")
        report_path = ROOT / "_build/evidence" / name / "report.json"
        suite_status = "FAIL"
        executed = 0
        scenarios = 0
        if report_path.exists():
            data = json.loads(report_path.read_text(encoding="utf-8"))
            suite_reports[name] = data
            suite_status = data.get("status", "FAIL")
            scenarios = len(data.get("results", []))
            executed = data.get("executed_tests") or sum(
                int(item.get("executed_tests", 0))
                for item in data.get("results", [])
            )
            if executed == 0:
                executed = None
        ok = completed.returncode == 0 and suite_status == "PASS"
        success = success and ok
        report["suites"].append(
            {
                "name": name,
                "command": [sys.executable, script],
                "exit_code": completed.returncode,
                "status": suite_status,
                "executed_tests": executed,
                "scenarios": scenarios,
                "report": f"_build/evidence/{name}/report.json",
                "report_sha256": sha256(report_path) if report_path.exists() else None,
                "log": f"_build/evidence/release/{name}.log",
            }
        )
        report["results"].append(
            {
                "scenario_id": f"suite-{name}",
                "status": "PASS" if ok else "FAIL",
                "exit_code": completed.returncode,
                "artifact": f"{name}.log",
            }
        )
        save()
        print(f"suite-{name}: {'PASS' if ok else 'FAIL'} (exit {completed.returncode})")

    snapshot = suite_reports.get("snapshot", {})
    generator = suite_reports.get("generator", {})

    def index(report_data: dict) -> dict[str, dict]:
        return {
            item["scenario_id"]: item
            for item in report_data.get("results", [])
        }

    snapshot_results = index(snapshot)
    generator_results = index(generator)
    for backend in BACKENDS:
        snapshot_ids = {
            "check": f"{backend}-check",
            "debug": f"{backend}-test-debug",
            "release": f"{backend}-test-release",
            "build": f"{backend}-build-release",
        }
        generator_ids = {
            "check": f"{backend}-check",
            "debug": f"{backend}-test-debug",
            "release": f"{backend}-test-release",
            "build": f"{backend}-build-release",
        }
        compile_fail = [
            item
            for scenario, item in snapshot_results.items()
            if scenario.startswith(f"{backend}-")
            and item.get("expected_compile_failure") is not None
        ]
        report["support_matrix"][backend] = {
            "runtime": {
                key: snapshot_results.get(scenario, {}).get("status", "NOT RUN")
                for key, scenario in snapshot_ids.items()
            },
            "generated_consumer": {
                key: generator_results.get(scenario, {}).get("status", "NOT RUN")
                for key, scenario in generator_ids.items()
            },
            "compile_fail_rejections": {
                "executed": len(compile_fail),
                "passed": sum(
                    1 for item in compile_fail if item.get("status") == "PASS"
                ),
            },
        }

    bench_path = ROOT / "_build/evidence/bench/report.json"
    bench_status = "NOT RUN"
    if bench_path.exists():
        try:
            bench = json.loads(bench_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            bench = {}
        if (
            bench.get("status") == "PASS"
            and bench.get("source_revision") == report["source_revision"]
            and bench.get("contract_revision") == report["contract_revision"]
        ):
            bench_status = "PASS"
    external_path = ROOT / "_build/evidence/external-module/report.json"
    external_status = "NOT RUN"
    if external_path.exists():
        try:
            external = json.loads(external_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            external = {}
        if (
            external.get("status") == "PASS"
            and external.get("source_revision") == report["source_revision"]
            and external.get("contract_revision") == report["contract_revision"]
        ):
            external_status = "PASS"
    checklist = [
        ("M1 public API baseline", "PASS" if snapshot.get("api_baseline_status") == "PASS" else "NOT RUN"),
        ("RF-META-01 / RF-ID-01", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("RF-REG-01", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("RF-VAL-01", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("RF-VIS-01", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("RF-ERR-01", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("RF-GEN-01", "PASS" if generator.get("status") == "PASS" else "NOT RUN"),
        ("RF-SAFE-01", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("RF-BE-01", "PASS" if snapshot.get("status") == "PASS" and generator.get("status") == "PASS" else "NOT RUN"),
        (
            "RF-AGENT-01 independent review",
            "PASS"
            if args.independent_review_approved and args.review_evidence
            else "NOT RUN",
        ),
        ("Non-serialization walker consumer", "PASS" if snapshot.get("status") == "PASS" else "NOT RUN"),
        ("External consumer module", external_status),
        (
            "Clean-directory reproduction",
            "PASS" if args.clean_clone_verified else "NOT RUN",
        ),
        ("API/schema/generator review", "NOT RUN"),
        ("Performance/resource baseline", bench_status),
        (
            "Limits and unsupported scope documented",
            "PASS"
            if all(
                (ROOT / path).exists()
                for path in (
                    "README.md",
                    "spec/contract.md",
                    "docs/delivery/m5-status.md",
                )
            )
            else "NOT RUN",
        ),
        ("M6 write/call extensions", "N/A"),
    ]
    clean_clone_path = ROOT / "_build/evidence/clean-clone/report.json"
    if clean_clone_path.exists():
        try:
            clean_clone = json.loads(clean_clone_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            clean_clone = {}
        if clean_clone.get("status") == "PASS":
            checklist = [
                (item, "PASS" if item == "Clean-directory reproduction" else status)
                for item, status in checklist
            ]
    report["checklist"] = [
        {"item": item, "status": status} for item, status in checklist
    ]
    report["review_evidence"] = []
    for value in args.review_evidence:
        path = Path(value)
        if not path.is_absolute():
            path = ROOT / path
        record = {
            "path": str(path.relative_to(ROOT)) if path.is_relative_to(ROOT) else str(path),
            "exists": path.exists(),
            "sha256": sha256(path) if path.exists() and path.is_file() else None,
        }
        report["review_evidence"].append(record)
    report["blockers"] = [
        item
        for item, status in checklist
        if status in ("NOT RUN", "FAIL")
    ]
    report["release_status"] = "READY" if not report["blockers"] else "NOT READY"
    report["status"] = "PASS" if success else "FAIL"
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    save()
    print(f"release_status: {report['release_status']}")
    if report["blockers"]:
        print("blockers: " + ", ".join(report["blockers"]))
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    if not success:
        return 1
    if args.strict_release and report["release_status"] != "READY":
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
