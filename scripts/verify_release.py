#!/usr/bin/env python3
"""Aggregate executable M5 evidence and independently reviewed receipts."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

from release_evidence import candidate_digest
from release_validation import (
    BACKENDS,
    bench_valid,
    clean_bundle,
    external_valid,
    indexed,
    load_report,
    review_receipt,
    sha256,
    suite_valid,
)

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "_build/evidence/release"
SUITES = (
    ("snapshot", "scripts/verify_snapshot.py"),
    ("schema", "scripts/verify_schema.py"),
    ("generator", "scripts/verify_generator.py"),
)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict-release", action="store_true")
    parser.add_argument(
        "--evidence-only",
        action="store_true",
        help="run executable suites without claiming release approval",
    )
    parser.add_argument(
        "--use-clean-clone-evidence",
        action="store_true",
        help="validate the saved clean-clone bundle instead of rerunning suites",
    )
    # Kept for command compatibility. These flags never establish evidence.
    parser.add_argument("--clean-clone-verified", action="store_true")
    parser.add_argument("--independent-review-approved", action="store_true")
    parser.add_argument("--review-evidence", action="append", default=[])
    args = parser.parse_args(argv)
    if args.evidence_only and (args.strict_release or args.use_clean_clone_evidence):
        parser.error("--evidence-only cannot be combined with release validation")
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    toolchain = env.get("MOONREFLECT_TOOLCHAIN_BIN", "")
    if toolchain:
        env["PATH"] = toolchain + os.pathsep + env.get("PATH", "")
    source = subprocess.run(
        ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, capture_output=True
    )
    binding = {
        "source_revision": source.stdout.strip(),
        "contract_revision": sha256(ROOT / "spec/contract.md"),
        "candidate_sha256": candidate_digest(ROOT),
    }
    report: dict = {
        "scope": "M5 executable evidence aggregation",
        "started_utc": datetime.now(timezone.utc).isoformat(),
        **binding,
        "platform": platform.platform(),
        "python": sys.version,
        "toolchain": {},
        "suites": [],
        "support_matrix": {},
        "checklist": [],
        "review_evidence": [],
        "blockers": [],
        "release_status": "NOT READY",
        "status": "FAIL",
    }

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )

    for name, command in (
        ("moon", ["moon", "version"]),
        ("moonc", ["moonc", "-v"]),
        ("node", ["node", "--version"]),
        ("cc", ["cc", "--version"]),
    ):
        completed = subprocess.run(
            command, cwd=ROOT, env=env, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
        report["toolchain"][name] = {
            "exit_code": completed.returncode,
            "output": completed.stdout.strip(),
        }

    suite_reports: dict[str, dict] = {}
    suite_ok: dict[str, bool] = {}
    bundle_reports: dict[str, dict] = {}
    success = source.returncode == 0 and bool(binding["source_revision"])
    if args.use_clean_clone_evidence:
        bundle_ok, clean, bundle_reports = clean_bundle(
            ROOT, binding["candidate_sha256"], binding["contract_revision"]
        )
        report["clean_clone"] = {
            "status": "PASS" if bundle_ok else "FAIL",
            "source_revision": clean.get("source_revision"),
            "report": "_build/evidence/clean-clone/report.json",
        }
        success = success and bundle_ok
        for name in ("snapshot", "schema", "generator"):
            suite_reports[name] = bundle_reports.get(name, {})
            suite_ok[name] = bundle_ok
            data = suite_reports[name]
            path = ROOT / "_build/evidence/clean-clone/artifacts" / name / "report.json"
            rows = data.get("results", [])
            report["suites"].append({
                "name": name, "status": "PASS" if bundle_ok else "FAIL",
                "exit_code": 0 if bundle_ok else 1,
                "executed_tests": sum(int(item.get("executed_tests", 0) or 0) for item in rows),
                "scenarios": len(rows),
                "report": str(path.relative_to(ROOT)),
                "report_sha256": sha256(path) if path.is_file() else None,
            })
    else:
        for name, script in SUITES:
            completed = subprocess.run(
                [sys.executable, str(ROOT / script)], cwd=ROOT, env=env,
                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            log = EVIDENCE / f"{name}.log"
            log.write_text(completed.stdout, encoding="utf-8")
            path = ROOT / "_build/evidence" / name / "report.json"
            data = load_report(path)
            suite_reports[name] = data
            valid = (
                completed.returncode == 0
                and suite_valid(name, data, ROOT, binding["candidate_sha256"], binding["contract_revision"])
            )
            success = success and valid
            suite_ok[name] = valid
            rows = data.get("results", [])
            report["suites"].append({
                "name": name,
                "exit_code": completed.returncode,
                "status": "PASS" if valid else "FAIL",
                "executed_tests": sum(
                    item.get("executed_tests", 0) or 0
                    for item in rows if isinstance(item, dict)
                    and type(item.get("executed_tests", 0) or 0) is int
                ) if isinstance(rows, list) else 0,
                "scenarios": len(data.get("results", [])) if isinstance(data.get("results"), list) else 0,
                "report": f"_build/evidence/{name}/report.json",
                "report_sha256": sha256(path) if path.is_file() else None,
            })
            save()

    snapshot = suite_reports.get("snapshot", {})
    generator = suite_reports.get("generator", {})
    snapshot_rows = indexed(snapshot)
    generator_rows = indexed(generator)
    for backend in BACKENDS:
        report["support_matrix"][backend] = {
            "runtime": {
                mode: snapshot_rows.get(f"{backend}-{mode}", {}).get("status", "NOT RUN")
                for mode in ("check", "test-debug", "test-release", "build-release")
            },
            "generated_consumer": {
                mode: generator_rows.get(f"{backend}-{mode}", {}).get("status", "NOT RUN")
                for mode in ("check", "test-debug", "test-release", "build-release")
            },
        }

    bench_path = ROOT / "_build/evidence/bench/report.json"
    external_path = ROOT / "_build/evidence/external-module/report.json"
    bench = bundle_reports.get("bench", {}) if args.use_clean_clone_evidence else load_report(bench_path)
    external = bundle_reports.get("external-module", {}) if args.use_clean_clone_evidence else load_report(external_path)
    bench_ok = bench_valid(bench, ROOT, binding["candidate_sha256"], binding["contract_revision"])
    external_ok = external_valid(external, ROOT, binding["candidate_sha256"], binding["contract_revision"])
    reviews = []
    for value in args.review_evidence:
        path = Path(value)
        if not path.is_absolute():
            path = ROOT / path
        receipt = review_receipt(path, ROOT, binding["candidate_sha256"], binding["contract_revision"])
        reviews.append(receipt)
    report["review_evidence"] = reviews
    implementation_review = any(item.get("scope") == "implementation" and item.get("status") == "PASS" for item in reviews)
    api_review = any(item.get("scope") == "api-schema-generator" and item.get("status") == "PASS" for item in reviews)
    clean_ok = args.use_clean_clone_evidence and report.get("clean_clone", {}).get("status") == "PASS"
    snapshot_ok = suite_ok.get("snapshot", False)
    generator_ok = suite_ok.get("generator", False)
    schema_ok = suite_ok.get("schema", False)
    checklist = [
        ("M1 public API baseline", snapshot_ok),
        ("RF-META-01 / RF-ID-01", snapshot_ok),
        ("RF-REG-01", snapshot_ok),
        ("RF-VAL-01", snapshot_ok),
        ("RF-VIS-01", snapshot_ok),
        ("RF-ERR-01", snapshot_ok and schema_ok),
        ("RF-GEN-01", generator_ok and schema_ok),
        ("RF-SAFE-01", snapshot_ok),
        ("RF-BE-01", snapshot_ok and generator_ok),
        ("RF-AGENT-01 independent review", implementation_review),
        ("Non-serialization walker consumer", snapshot_ok),
        ("External consumer module", external_ok),
        ("Clean-directory reproduction", clean_ok),
        ("API/schema/generator review", api_review),
        ("Performance/resource baseline", bench_ok),
        ("Limits and unsupported scope documented", all((ROOT / p).exists() for p in ("README.md", "spec/contract.md", "docs/delivery/m5-status.md"))),
        ("M6 write/call extensions", True),
    ]
    report["checklist"] = [{"item": name, "status": "PASS" if value else "NOT RUN"} for name, value in checklist]
    report["checklist"][-1]["status"] = "N/A"
    report["blockers"] = [name for name, value in checklist if not value]
    report["release_status"] = "READY" if success and not report["blockers"] and not args.evidence_only else "NOT READY"
    report["status"] = "PASS" if success else "FAIL"
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    save()
    print(f"release_status: {report['release_status']}")
    if report["blockers"]:
        print("blockers: " + ", ".join(report["blockers"]))
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    if not success or (args.strict_release and report["release_status"] != "READY"):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
