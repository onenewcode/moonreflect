#!/usr/bin/env python3
"""Verify the M4 strict schema parser/closure checkpoint."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

from release_evidence import candidate_digest


ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "tools/moonreflect-gen/main.py"
EVIDENCE = ROOT / "_build/evidence/schema"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    results: list[dict] = []
    report = {
        "scope": (
            "M4 strict schema parsing, reference/arity validation, finite closure, "
            "deterministic normalized IR and rejection fixtures only; no MoonBit "
            "source generation, drift check or complete M4/M5 acceptance"
        ),
        "started_utc": datetime.now(timezone.utc).isoformat(),
        "source_revision": subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, capture_output=True
        ).stdout.strip(),
        "contract_revision": sha256(ROOT / "spec/contract.md"),
        "candidate_sha256": candidate_digest(ROOT),
        "python": sys.version,
        "platform": platform.platform(),
        "source_sha256": {},
        "results": results,
        "not_run": [
            "MoonBit source generation",
            "--check drift comparison and atomic output transaction",
            "generated package compilation and runtime snapshot",
            "complete M1/M2/M3/M4/M5 and release acceptance",
        ],
    }
    for path in sorted((ROOT / "tools/moonreflect-gen").rglob("*.py")):
        report["source_sha256"][str(path.relative_to(ROOT))] = sha256(path)
    report["source_sha256"]["scripts/verify_schema.py"] = sha256(
        ROOT / "scripts/verify_schema.py"
    )
    for path in sorted((ROOT / "spec/fixtures/m4-schema").rglob("*")):
        if path.is_file():
            report["source_sha256"][str(path.relative_to(ROOT))] = sha256(path)

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )

    def run(label: str, command: list[str], expected: int, contains: str) -> bool:
        completed = subprocess.run(
            command,
            cwd=ROOT,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        output = completed.stdout
        (EVIDENCE / f"{label}.log").write_text(output, encoding="utf-8")
        ok = completed.returncode == expected and contains in output
        results.append(
            {
                "scenario_id": label,
                "command": command,
                "exit_code": completed.returncode,
                "expected_exit_code": expected,
                "executed_tests": sum(map(int, re.findall(r"Ran (\d+) tests? in", output))),
                "status": "PASS" if ok else "FAIL",
                "artifact": f"{label}.log",
            }
        )
        save()
        print(f"{label}: {'PASS' if ok else 'FAIL'} (exit {completed.returncode})")
        return ok

    success = run(
        "unit-tests",
        [
            sys.executable,
            "-m",
            "unittest",
            "discover",
            "-s",
            "tools/moonreflect-gen/tests",
            "-p",
            "test_*.py",
        ],
        0,
        "OK",
    )
    for name in ("minimal", "recursive", "enum", "generic-enum"):
        success = run(
            f"validate-{name}",
            [
                sys.executable,
                str(TOOL),
                "--schema",
                f"spec/fixtures/m4-schema/{name}.json",
                "--validate",
            ],
            0,
            "schema: PASS",
        ) and success
    invalid = {
        "invalid-unresolved": "UnresolvedType",
        "invalid-duplicate-key": "duplicate JSON key",
        "infinite": "LimitExceeded",
    }
    for name, expected in invalid.items():
        success = run(
            f"reject-{name}",
            [
                sys.executable,
                str(TOOL),
                "--schema",
                f"spec/fixtures/m4-schema/{name}.json",
                "--validate",
            ],
            2,
            expected,
        ) and success
    with tempfile.TemporaryDirectory(prefix="moonreflect-schema-ir-") as temp:
        first = Path(temp) / "first.json"
        second = Path(temp) / "second.json"
        command = [
            sys.executable,
            str(TOOL),
            "--schema",
            "spec/fixtures/m4-schema/minimal.json",
            "--emit-ir",
        ]
        first_ok = run(
            "emit-ir-first",
            [*command, str(first)],
            0,
            "schema: PASS",
        )
        second_ok = run(
            "emit-ir-second",
            [*command, str(second)],
            0,
            "schema: PASS",
        )
        deterministic = first_ok and second_ok and first.read_bytes() == second.read_bytes()
        results.append(
            {
                "scenario_id": "deterministic-ir",
                "status": "PASS" if deterministic else "FAIL",
                "artifact": "emit-ir-first.log / emit-ir-second.log",
            }
        )
        save()
        print(f"deterministic-ir: {'PASS' if deterministic else 'FAIL'}")
        success = success and deterministic
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    report["status"] = "PASS" if success else "FAIL"
    save()
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
