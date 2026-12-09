#!/usr/bin/env python3
"""Verify executable release evidence in a clean clone and preserve its bundle."""

from __future__ import annotations

from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from release_evidence import candidate_digest


ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "_build/evidence/clean-clone"
BACKENDS = ("wasm-gc", "js", "native")
SUITES = ("snapshot", "schema", "generator")
MODES = ("check", "test-debug", "test-release", "build-release")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_report(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def positive(value: object) -> bool:
    return type(value) is int and value > 0


def bound_report(data: dict, binding: dict) -> bool:
    return data.get("status") == "PASS" and all(
        data.get(key) == value for key, value in binding.items()
    )


def result_index(data: dict) -> dict[str, dict]:
    rows = data.get("results")
    if not isinstance(rows, list) or not rows:
        return {}
    index: dict[str, dict] = {}
    for row in rows:
        if not isinstance(row, dict) or row.get("status") != "PASS":
            return {}
        executed = row.get("executed_tests", 0)
        if executed is not None and (type(executed) is not int or executed < 0):
            return {}
        scenario = row.get("scenario_id")
        if not isinstance(scenario, str) or not scenario or scenario in index:
            return {}
        index[scenario] = row
    return index


def summary_rows(data: dict, key: str) -> list[dict]:
    rows = data.get(key)
    return [row for row in rows if isinstance(row, dict)] if isinstance(rows, list) else []


def backend_results(index: dict[str, dict]) -> bool:
    for backend in BACKENDS:
        for mode in MODES:
            row = index.get(f"{backend}-{mode}", {})
            if row.get("status") != "PASS" or row.get("exit_code") != 0:
                return False
            if mode.startswith("test-") and not positive(row.get("executed_tests")):
                return False
    return True


def valid_bench(data: dict, binding: dict) -> bool:
    rows = data.get("moon_bench")
    if not bound_report(data, binding) or not isinstance(rows, list):
        return False
    if len(rows) != len(BACKENDS) or any(not isinstance(row, dict) for row in rows):
        return False
    if any(not isinstance(row.get("backend"), str) for row in rows):
        return False
    if {row.get("backend") for row in rows} != set(BACKENDS):
        return False
    for row in rows:
        measurements = row.get("benchmarks")
        if (
            row.get("status") != "PASS"
            or row.get("exit_code") != 0
            or not positive(row.get("executed_tests"))
            or not isinstance(measurements, list)
            or len(measurements) != row["executed_tests"]
        ):
            return False
    timings = data.get("python_timing")
    if not isinstance(timings, dict):
        return False
    for name in ("validate-minimal", "generate-minimal"):
        row = timings.get(name, {})
        if (
            not isinstance(row, dict)
            or row.get("status") != "PASS"
            or row.get("exit_code") != 0
            or not positive(row.get("runs"))
            or not isinstance(row.get("samples_s"), list)
            or len(row["samples_s"]) != row["runs"]
        ):
            return False
    return True


def valid_external(data: dict, binding: dict) -> bool:
    index = result_index(data)
    required = {
        "generate-minimal", "generate-enum", "generate-generic-enum",
        "generate-recursive", "workspace-init", "workspace-sync", "format-consumer",
    }
    return (
        bound_report(data, binding)
        and required <= index.keys()
        and all(row.get("exit_code") == 0 for row in index.values())
        and backend_results(index)
    )


def valid_suite(name: str, data: dict, binding: dict, source_root: Path) -> bool:
    if not bound_report(data, binding):
        return False
    index = result_index(data)
    if not index:
        return False
    if name == "schema":
        required = {
            "unit-tests", "validate-minimal", "validate-recursive", "validate-enum",
            "validate-generic-enum", "reject-invalid-unresolved",
            "reject-invalid-duplicate-key", "reject-infinite", "emit-ir-first",
            "emit-ir-second", "deterministic-ir",
        }
        return (
            required <= index.keys()
            and all(
                row.get("exit_code") == row.get("expected_exit_code", 0)
                for scenario, row in index.items() if scenario != "deterministic-ir"
            )
            and positive(
                index.get("unit-tests", {}).get("executed_tests")
            )
        )
    if not backend_results(index) or data.get("toolchain_status") != "PASS":
        return False
    if name == "generator":
        return positive(index.get("unit-tests", {}).get("executed_tests"))
    if data.get("api_baseline_status") != "PASS":
        return False
    expected: set[str] = set()
    for folder in (
        "m1-identity", "m2-metadata", "m2-registry", "m3-value",
        "m3-value-composite", "m3-snapshot",
    ):
        try:
            fixtures = json.loads(
                (source_root / "spec/fixtures" / folder / "compile-fail.json").read_text()
            )
            expected.update(f"{folder}-{fixture['id']}" for fixture in fixtures)
        except (OSError, ValueError, TypeError, KeyError):
            return False
    if not expected:
        return False
    for backend in BACKENDS:
        failures = {
            scenario[len(backend) + 1:]: row for scenario, row in index.items()
            if scenario.startswith(backend + "-")
            and row.get("expected_compile_failure") is not None
        }
        if set(failures) != expected or any(
            row.get("exit_code") == 0 for row in failures.values()
        ):
            return False
    return True


def valid_release(data: dict, binding: dict, evidence: Path, source_root: Path) -> bool:
    if not bound_report(data, binding):
        return False
    rows = data.get("suites")
    if (
        not isinstance(rows, list)
        or len(rows) != len(SUITES)
        or any(not isinstance(row, dict) for row in rows)
        or any(not isinstance(row.get("name"), str) for row in rows)
        or {row.get("name") for row in rows} != set(SUITES)
    ):
        return False
    for row in rows:
        name = row["name"]
        path = evidence / name / "report.json"
        child = load_report(path)
        index = result_index(child)
        if (
            row.get("status") != "PASS"
            or row.get("exit_code") != 0
            or row.get("scenarios") != len(index)
            or not index
            or not path.is_file()
            or row.get("report_sha256") != sha256(path)
            or not valid_suite(name, child, binding, source_root)
        ):
            return False
        executed = sum(item.get("executed_tests", 0) or 0 for item in index.values())
        if not positive(executed) or row.get("executed_tests") != executed:
            return False
    return True


def preserve_bundle(source: Path, target: Path) -> list[dict[str, str]]:
    """Copy all child reports/logs before deleting the temporary clone."""
    if any(path.is_symlink() for path in source.rglob("*")):
        raise ValueError("evidence bundle contains a symbolic link")
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(source, target)
    return [
        {"path": path.relative_to(EVIDENCE).as_posix(), "sha256": sha256(path)}
        for path in sorted(target.rglob("*")) if path.is_file()
    ]


def main() -> int:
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
    report = {
        "scope": (
            "Clean-clone reproduction of executable M5 suites, external consumer "
            "and performance baseline; independent review and release approval "
            "are separate gates"
        ),
        "started_utc": datetime.now(timezone.utc).isoformat(),
        **binding,
        "status": "FAIL",
        "artifacts": [],
    }

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )

    save()
    if source.returncode != 0 or not binding["source_revision"]:
        report["error"] = "source revision unavailable"
        save()
        return 1

    with tempfile.TemporaryDirectory(prefix="moonreflect-clean-clone-") as temporary:
        clone = Path(temporary) / "moonreflect"
        cloned = subprocess.run(
            ["git", "clone", "--no-hardlinks", "--quiet", str(ROOT), str(clone)],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
        (EVIDENCE / "clone.log").write_text(cloned.stdout, encoding="utf-8")
        report["clone_exit_code"] = cloned.returncode
        if cloned.returncode != 0:
            report["error"] = "git clone failed"
            save()
            return 1
        head = subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=clone, text=True, capture_output=True
        )
        before = subprocess.run(
            ["git", "status", "--porcelain"], cwd=clone, text=True, capture_output=True
        )
        report.update({
            "clone_head": head.stdout.strip(),
            "clone_clean_before": before.returncode == 0 and not before.stdout.strip(),
            "clone_candidate_sha256": candidate_digest(clone),
            "clone_contract_revision": sha256(clone / "spec/contract.md"),
        })
        clone_matches = (
            head.returncode == 0
            and report["clone_head"] == binding["source_revision"]
            and report["clone_clean_before"]
            and report["clone_candidate_sha256"] == binding["candidate_sha256"]
            and report["clone_contract_revision"] == binding["contract_revision"]
        )
        if not clone_matches:
            report["error"] = "clone does not match the clean candidate"
            save()
            return 1

        for name, script, arguments in (
            ("bench", "scripts/verify_bench.py", []),
            ("external", "scripts/verify_external_module.py", []),
            ("release", "scripts/verify_release.py", ["--evidence-only"]),
        ):
            completed = subprocess.run(
                [sys.executable, script, *arguments], cwd=clone, env=env, text=True,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            (EVIDENCE / f"{name}.log").write_text(completed.stdout, encoding="utf-8")
            report[f"{name}_exit_code"] = completed.returncode
            save()

        after = subprocess.run(
            ["git", "status", "--porcelain"], cwd=clone, text=True, capture_output=True
        )
        report["clone_clean_after"] = after.returncode == 0 and not after.stdout.strip()
        clone_evidence = clone / "_build/evidence"
        bench = load_report(clone_evidence / "bench/report.json")
        external = load_report(clone_evidence / "external-module/report.json")
        release = load_report(clone_evidence / "release/report.json")
        report["bench"] = {
            "status": bench.get("status", "FAIL"),
            "backends": [
                {key: row.get(key) for key in ("backend", "status", "executed_tests")}
                for row in summary_rows(bench, "moon_bench")
            ],
        }
        report["external_module"] = {"status": external.get("status", "FAIL")}
        report["release_status"] = release.get("release_status", "NOT READY")
        report["suites"] = [
            {key: row.get(key) for key in ("name", "status", "exit_code", "executed_tests", "scenarios")}
            for row in summary_rows(release, "suites")
        ]
        valid = (
            report["bench_exit_code"] == 0
            and report["external_exit_code"] == 0
            and report["release_exit_code"] == 0
            and report["clone_clean_after"]
            and candidate_digest(clone) == binding["candidate_sha256"]
            and valid_bench(bench, binding)
            and valid_external(external, binding)
            and valid_release(release, binding, clone_evidence, clone)
        )
        try:
            report["artifacts"] = preserve_bundle(clone_evidence, EVIDENCE / "artifacts")
            for key, relative in (
                ("bench_report", "bench/report.json"),
                ("external_report", "external-module/report.json"),
                ("release_report", "release/report.json"),
            ):
                path = EVIDENCE / "artifacts" / relative
                report[key] = {
                    "path": "artifacts/" + relative,
                    "sha256": sha256(path) if path.is_file() else None,
                }
        except (OSError, ValueError) as error:
            valid = False
            report["error"] = str(error)
        report["status"] = "PASS" if valid else "FAIL"
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    save()
    print(f"clean-clone: {report['status']}")
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
