#!/usr/bin/env python3
"""Verify the release suites from a clean clone of the current commit."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from datetime import datetime, timezone


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "_build/evidence/clean-clone"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    toolchain = env.get("MOONREFLECT_TOOLCHAIN_BIN", "")
    if toolchain:
        env["PATH"] = toolchain + os.pathsep + env.get("PATH", "")
    source_revision = subprocess.run(
        ["git", "rev-parse", "HEAD"],
        cwd=ROOT,
        text=True,
        capture_output=True,
    ).stdout.strip()
    report = {
        "scope": (
            "Clean-clone reproduction of the executable M5 release suites; "
            "does not provide independent review or performance baseline"
        ),
        "started_utc": datetime.now(timezone.utc).isoformat(),
        "source_revision": source_revision,
        "status": "FAIL",
    }
    with tempfile.TemporaryDirectory(prefix="moonreflect-clean-clone-") as temporary:
        clone = Path(temporary) / "moonreflect"
        clone_result = subprocess.run(
            [
                "git",
                "clone",
                "--no-hardlinks",
                "--quiet",
                str(ROOT),
                str(clone),
            ],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        (EVIDENCE / "clone.log").write_text(
            clone_result.stdout,
            encoding="utf-8",
        )
        if clone_result.returncode != 0:
            report["error"] = "git clone failed"
            (EVIDENCE / "report.json").write_text(
                json.dumps(report, indent=2, ensure_ascii=False) + "\n",
                encoding="utf-8",
            )
            print("clean-clone: FAIL (git clone)")
            return 1
        clone_head = subprocess.run(
            ["git", "rev-parse", "HEAD"],
            cwd=clone,
            text=True,
            capture_output=True,
        ).stdout.strip()
        clone_status = subprocess.run(
            ["git", "status", "--porcelain"],
            cwd=clone,
            text=True,
            capture_output=True,
        ).stdout.strip()
        report["clone_head"] = clone_head
        report["clone_clean_before"] = clone_status == ""
        bench_completed = subprocess.run(
            [sys.executable, "scripts/verify_bench.py"],
            cwd=clone,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        (EVIDENCE / "bench.log").write_text(
            bench_completed.stdout,
            encoding="utf-8",
        )
        bench_report_path = clone / "_build/evidence/bench/report.json"
        bench_ok = False
        if bench_report_path.exists():
            bench_report = json.loads(bench_report_path.read_text(encoding="utf-8"))
            bench_ok = bench_report.get("status") == "PASS"
            report["bench"] = {
                "status": bench_report.get("status"),
                "report_sha256": sha256(bench_report_path),
                "backends": [
                    {
                        "backend": item.get("backend"),
                        "status": item.get("status"),
                        "executed_tests": item.get("executed_tests"),
                    }
                    for item in bench_report.get("moon_bench", [])
                ],
            }
        else:
            report["bench"] = {"status": "FAIL", "error": "bench report missing"}
        external_completed = subprocess.run(
            [sys.executable, "scripts/verify_external_module.py"],
            cwd=clone,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        (EVIDENCE / "external.log").write_text(
            external_completed.stdout,
            encoding="utf-8",
        )
        external_report_path = clone / "_build/evidence/external-module/report.json"
        external_ok = False
        if external_report_path.exists():
            external_report = json.loads(
                external_report_path.read_text(encoding="utf-8")
            )
            external_ok = external_report.get("status") == "PASS"
            report["external_module"] = {
                "status": external_report.get("status"),
                "report_sha256": sha256(external_report_path),
            }
        else:
            report["external_module"] = {
                "status": "FAIL",
                "error": "external module report missing",
            }
        completed = subprocess.run(
            [
                sys.executable,
                "scripts/verify_release.py",
                "--clean-clone-verified",
            ],
            cwd=clone,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        (EVIDENCE / "release.log").write_text(
            completed.stdout,
            encoding="utf-8",
        )
        clone_report_path = clone / "_build/evidence/release/report.json"
        if not clone_report_path.exists():
            report["error"] = "clone release report missing"
            (EVIDENCE / "report.json").write_text(
                json.dumps(report, indent=2, ensure_ascii=False) + "\n",
                encoding="utf-8",
            )
            print("clean-clone: FAIL (release report missing)")
            return 1
        clone_report = json.loads(clone_report_path.read_text(encoding="utf-8"))
        suites = [
            {
                "name": item["name"],
                "status": item["status"],
                "executed_tests": item.get("executed_tests"),
                "scenarios": item.get("scenarios"),
            }
            for item in clone_report.get("suites", [])
        ]
        clone_clean_after = (
            subprocess.run(
                ["git", "status", "--porcelain"],
                cwd=clone,
                text=True,
                capture_output=True,
            ).stdout.strip()
            == ""
        )
        success = (
            completed.returncode == 0
            and clone_head == source_revision
            and clone_status == ""
            and clone_clean_after
            and bench_ok
            and external_ok
            and clone_report.get("status") == "PASS"
            and all(item["status"] == "PASS" for item in suites)
        )
        report.update(
            {
                "clone_clean_after": clone_clean_after,
                "release_exit_code": completed.returncode,
                "release_status": clone_report.get("release_status"),
                "suites": suites,
                "release_report_sha256": sha256(clone_report_path),
                "status": "PASS" if success else "FAIL",
            }
        )
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    (EVIDENCE / "report.json").write_text(
        json.dumps(report, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"clean-clone: {report['status']}")
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
