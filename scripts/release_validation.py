"""Validate saved execution reports and independent M5 review receipts."""

from __future__ import annotations

from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re
import subprocess

from release_evidence import revision_digest

BACKENDS = ("wasm-gc", "js", "native")
SUITES = ("snapshot", "schema", "generator")
MODES = ("check", "test-debug", "test-release", "build-release")
FIXTURES = (
    "m1-identity", "m2-metadata", "m2-registry", "m3-value",
    "m3-value-composite", "m3-snapshot",
)
COMPARISONS = {
    "deterministic-ir", "transaction-preserve-user-file", "deterministic-generation",
}
EXPECTED_FAILURES = {
    "reject-invalid-unresolved": 2, "reject-invalid-duplicate-key": 2,
    "reject-infinite": 2, "check-drift-content": 1, "check-drift-missing": 1,
}


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_report(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError, UnicodeError):
        return {}
    return data if isinstance(data, dict) else {}


def positive(value: object) -> bool:
    return type(value) is int and value > 0


@lru_cache(maxsize=None)
def committed_digest(root: Path, revision: str) -> str:
    try:
        return revision_digest(root, revision)
    except (OSError, subprocess.CalledProcessError, UnicodeError):
        return ""


def current(data: dict, root: Path, candidate: str, contract: str) -> bool:
    revision = data.get("source_revision")
    return (
        isinstance(revision, str)
        and re.fullmatch(r"[0-9a-f]{40}", revision) is not None
        and data.get("candidate_sha256") == candidate
        and data.get("contract_revision") == contract
        and committed_digest(root, revision) == candidate
    )


def _manifest_fixture_items(fixture: str) -> list[dict]:
    try:
        data = json.loads(
            (
                Path(__file__).resolve().parents[1]
                / "spec/fixtures" / fixture / "compile-fail.json"
            ).read_text(encoding="utf-8")
        )
    except (OSError, ValueError, UnicodeError):
        return []
    return [item for item in data if isinstance(item, dict)] if isinstance(data, list) else []


COMPILE_FAILURES = {
    f"{backend}-{fixture}-{item['id']}"
    for backend in BACKENDS
    for fixture in FIXTURES
    for item in _manifest_fixture_items(fixture)
}


def expected_compile_failure(name: str) -> bool:
    return name in COMPILE_FAILURES


def indexed(data: dict) -> dict[str, dict]:
    rows = data.get("results")
    if not isinstance(rows, list) or not rows:
        return {}
    result = {}
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("scenario_id"), str):
            return {}
        name = row["scenario_id"]
        if name in result or row.get("status") != "PASS":
            return {}
        code = row.get("exit_code")
        compile_failure = row.get("expected_compile_failure", False)
        if name in COMPARISONS:
            if "exit_code" in row and code != 0:
                return {}
        elif name in COMPILE_FAILURES:
            if type(code) is not int or code <= 0:
                return {}
            if not isinstance(compile_failure, str) or not compile_failure.strip():
                return {}
        else:
            expected = EXPECTED_FAILURES.get(name, 0)
            if type(code) is not int or code != expected:
                return {}
            if row.get("expected_exit_code", expected) != expected:
                return {}
            if compile_failure is not False and compile_failure is not None:
                return {}
        count = row.get("executed_tests", 0)
        if type(count) is not int or count < 0:
            return {}
        result[name] = row
    return result


def matrix_valid(rows: dict[str, dict]) -> bool:
    for backend in BACKENDS:
        for mode in MODES:
            row = rows.get(f"{backend}-{mode}", {})
            if row.get("status") != "PASS" or row.get("exit_code") != 0:
                return False
            if mode.startswith("test-") and not positive(row.get("executed_tests")):
                return False
    return True


def suite_valid(name: str, data: dict, root: Path, candidate: str, contract: str) -> bool:
    if data.get("status") != "PASS" or not current(data, root, candidate, contract):
        return False
    rows = indexed(data)
    if not rows:
        return False
    if name == "schema":
        required = {
            "unit-tests", "validate-minimal", "validate-recursive", "validate-enum",
            "validate-generic-enum", "reject-invalid-unresolved",
            "reject-invalid-duplicate-key", "reject-infinite", "emit-ir-first",
            "emit-ir-second", "deterministic-ir",
        }
        return required <= rows.keys() and positive(rows["unit-tests"].get("executed_tests"))
    if not matrix_valid(rows) or data.get("toolchain_status") != "PASS":
        return False
    if name == "generator":
        required = {
            "unit-tests", "moon-version", "moonc-version", "moonrun-version",
            "node-version", "cc-version", "format-generated", "generate-minimal",
            "generate-enum", "generate-generic-enum", "generate-recursive",
            "transaction-regenerate", "transaction-preserve-user-file", "check-clean",
            "check-drift-content", "check-drift-missing", "check-unowned-extra",
            "deterministic-first", "deterministic-second", "deterministic-generation",
        }
        return required <= rows.keys() and positive(rows["unit-tests"].get("executed_tests"))
    if name != "snapshot" or data.get("api_baseline_status") != "PASS":
        return False
    if not {"format", "public-api", "moon-version", "moonc-version"} <= rows.keys():
        return False
    for backend in BACKENDS:
        for fixture in FIXTURES:
            path = root / "spec/fixtures" / fixture / "compile-fail.json"
            try:
                manifest = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, ValueError, UnicodeError):
                return False
            if not isinstance(manifest, list) or not manifest:
                return False
            for item in manifest:
                if not isinstance(item, dict) or not isinstance(item.get("id"), str):
                    return False
                scenario = f"{backend}-{fixture}-{item['id']}"
                row = rows.get(scenario, {})
                if (
                    row.get("status") != "PASS"
                    or type(row.get("exit_code")) is not int
                    or row["exit_code"] == 0
                    or not isinstance(row.get("expected_compile_failure"), str)
                    or not row["expected_compile_failure"].strip()
                ):
                    return False
    return True


def bench_valid(data: dict, root: Path, candidate: str, contract: str) -> bool:
    if data.get("status") != "PASS" or not current(data, root, candidate, contract):
        return False
    rows = data.get("moon_bench", [])
    if not isinstance(rows, list) or len(rows) != len(BACKENDS):
        return False
    if any(not isinstance(row, dict) or not isinstance(row.get("backend"), str) for row in rows):
        return False
    if {row.get("backend") for row in rows} != set(BACKENDS):
        return False
    for row in rows:
        if (
            row.get("status") != "PASS" or row.get("exit_code") != 0
            or not positive(row.get("executed_tests"))
            or not isinstance(row.get("benchmarks"), list)
            or len(row["benchmarks"]) != row["executed_tests"]
        ):
            return False
    timings = data.get("python_timing", {})
    if not isinstance(timings, dict) or not {"validate-minimal", "generate-minimal"} <= timings.keys():
        return False
    return all(
        isinstance(row, dict) and row.get("status") == "PASS"
        and row.get("exit_code") == 0 and positive(row.get("runs"))
        and isinstance(row.get("samples_s"), list)
        and len(row["samples_s"]) == row["runs"]
        for row in timings.values()
    )


def external_valid(data: dict, root: Path, candidate: str, contract: str) -> bool:
    rows = indexed(data)
    required = {
        "generate-minimal", "generate-enum", "generate-generic-enum",
        "generate-recursive", "workspace-init", "workspace-sync", "format-consumer",
    }
    return (
        data.get("status") == "PASS" and current(data, root, candidate, contract)
        and matrix_valid(rows) and required <= rows.keys()
    )


def resolve_artifact(base: Path, relative: object) -> Path | None:
    if not isinstance(relative, str) or not relative or Path(relative).is_absolute():
        return None
    if ".." in Path(relative).parts:
        return None
    path = base / relative
    try:
        if not path.resolve().is_relative_to(base.resolve()):
            return None
        cursor = path
        while cursor != base:
            if cursor.is_symlink():
                return None
            cursor = cursor.parent
        if path.is_symlink():
            return None
    except OSError:
        return None
    return path if path.is_file() else None


def artifact_report(base: Path, reference: object) -> dict:
    if not isinstance(reference, dict):
        return {}
    path = resolve_artifact(base, reference.get("path"))
    if path is None or sha256(path) != reference.get("sha256"):
        return {}
    return load_report(path)


def required_logs(data: dict, folder: str) -> set[str] | None:
    """Enumerate every command log, including pure comparisons' input logs."""
    result = set()
    rows = data.get("results")
    if not isinstance(rows, list) or not rows:
        return None
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("artifact"), str):
            return None
        for name in row["artifact"].split(" / "):
            if not name or Path(name).name != name or not name.endswith(".log"):
                return None
            result.add(f"artifacts/{folder}/{name}")
    return result


def clean_bundle(root: Path, candidate: str, contract: str) -> tuple[bool, dict, dict[str, dict]]:
    base = root / "_build/evidence/clean-clone"
    clean = load_report(base / "report.json")
    if not (
        clean.get("status") == "PASS" and current(clean, root, candidate, contract)
        and clean.get("clone_head") == clean.get("source_revision")
        and clean.get("clone_clean_before") is True
        and clean.get("clone_clean_after") is True
        and clean.get("clone_exit_code") == 0
        and clean.get("clone_candidate_sha256") == candidate
        and clean.get("clone_contract_revision") == contract
        and clean.get("bench_exit_code") == 0 and clean.get("external_exit_code") == 0
        and clean.get("release_exit_code") == 0
    ):
        return False, clean, {}
    entries = clean.get("artifacts")
    if not isinstance(entries, list) or not entries:
        return False, clean, {}
    artifacts = {}
    for entry in entries:
        if not isinstance(entry, dict) or not isinstance(entry.get("path"), str):
            return False, clean, {}
        relative = entry["path"]
        if relative in artifacts or not relative.startswith("artifacts/"):
            return False, clean, {}
        artifacts[relative] = entry.get("sha256")
    for relative, digest in artifacts.items():
        path = resolve_artifact(base, relative)
        if path is None or sha256(path) != digest:
            return False, clean, {}
    actual = {
        path.relative_to(base).as_posix()
        for path in (base / "artifacts").rglob("*") if path.is_file()
    }
    if actual != artifacts.keys():
        return False, clean, {}
    required = {
        f"artifacts/{name}/report.json"
        for name in (*SUITES, "release", "bench", "external-module")
    }
    release = artifact_report(base, clean.get("release_report"))
    bench = artifact_report(base, clean.get("bench_report"))
    external = artifact_report(base, clean.get("external_report"))
    if not (
        current(release, root, candidate, contract) and release.get("status") == "PASS"
        and bench_valid(bench, root, candidate, contract)
        and external_valid(external, root, candidate, contract)
    ):
        return False, clean, {}
    for key, folder in (
        ("release_report", "release"), ("bench_report", "bench"),
        ("external_report", "external-module"),
    ):
        reference = clean.get(key, {})
        expected = f"artifacts/{folder}/report.json"
        if reference.get("path") != expected or reference.get("sha256") != artifacts.get(expected):
            return False, clean, {}
    external_logs = required_logs(external, "external-module")
    if external_logs is None:
        return False, clean, {}
    required.update(external_logs)
    for row in bench["moon_bench"]:
        log = row.get("log")
        if not isinstance(log, str) or Path(log).name != log or not log.endswith(".log"):
            return False, clean, {}
        required.add(f"artifacts/bench/{log}")
    suites = release.get("suites", [])
    if not isinstance(suites, list) or len(suites) != len(SUITES):
        return False, clean, {}
    reports = {}
    for summary in suites:
        if not isinstance(summary, dict):
            return False, clean, {}
        name = summary.get("name")
        if name not in SUITES or name in reports:
            return False, clean, {}
        data = artifact_report(base, {
            "path": f"artifacts/{name}/report.json",
            "sha256": summary.get("report_sha256"),
        })
        if (
            summary.get("exit_code") != 0 or summary.get("status") != "PASS"
            or not positive(summary.get("scenarios"))
            or not suite_valid(name, data, root, candidate, contract)
            or summary.get("scenarios") != len(data.get("results", []))
            or summary.get("executed_tests") != sum(
                row.get("executed_tests", 0) for row in data.get("results", [])
            )
        ):
            return False, clean, {}
        logs = required_logs(data, name)
        if logs is None:
            return False, clean, {}
        required.update(logs)
        required.add(f"artifacts/release/{name}.log")
        reports[name] = data
    if not required <= artifacts.keys():
        return False, clean, {}
    reports["bench"] = bench
    reports["external-module"] = external
    return len(reports) == 5, clean, reports


def review_receipt(path: Path, root: Path, candidate: str, contract: str) -> dict:
    data = load_report(path)
    valid = (
        data.get("format_version") == 1
        and data.get("scope") in {"implementation", "api-schema-generator"}
        and data.get("decision") in {"APPROVE", "APPROVE WITH FOLLOW-UPS"}
        and isinstance(data.get("reviewer"), str) and bool(data["reviewer"].strip())
        and data.get("independent") is True and data.get("blocking_findings") == []
        and current(data, root, candidate, contract)
    )
    record = data.get("record", {})
    record_path = resolve_artifact(root, record.get("path")) if isinstance(record, dict) else None
    if record_path is None or sha256(record_path) != record.get("sha256"):
        valid = False
    else:
        recorded = load_report(record_path)
        header = (
            "format_version", "scope", "reviewer", "decision", "source_revision",
            "contract_revision", "candidate_sha256", "independent", "blocking_findings",
            "reviewed_files",
        )
        findings = recorded.get("findings")
        validations = recorded.get("validation")
        known_severities = {"P0", "P1", "P2", "P3"}
        findings_valid = isinstance(findings, list) and all(
            isinstance(finding, dict)
            and isinstance(finding.get("severity"), str)
            and finding["severity"].upper() in known_severities
            and type(finding.get("resolved")) is bool
            and (finding["severity"].upper() not in {"P0", "P1", "P2"} or finding["resolved"] is False)
            for finding in findings
        )
        if not (
            record_path.suffix == ".json"
            and record_path.is_relative_to(root / "docs/delivery/reviews")
            and record_path.resolve() != path.resolve()
            and all(key in recorded and recorded[key] == data.get(key) for key in header)
            and findings_valid
            and isinstance(validations, list) and validations
            and all(
                isinstance(entry, dict)
                and isinstance(entry.get("command"), str) and entry["command"].strip()
                and type(entry.get("exit_code")) is int and entry["exit_code"] == 0
                for entry in validations
            )
            and isinstance(recorded.get("limitations"), list)
        ):
            valid = False
    files = data.get("reviewed_files")
    if not isinstance(files, dict) or not files:
        valid = False
    else:
        if data.get("scope") == "implementation":
            required = {"access/access.mbt", "access/limits.mbt", "access/walker.mbt", "core/value.mbt", "registry/registry.mbt"}
        else:
            required = {"core/pkg.generated.mbti", "access/pkg.generated.mbti", "registry/pkg.generated.mbti", "tools/moonreflect-gen/codegen.py", "tools/moonreflect-gen/schema_model.py", "spec/schema-format.md"}
        if not required <= files.keys():
            valid = False
        for relative, digest in files.items():
            reviewed = resolve_artifact(root, relative)
            if reviewed is None or sha256(reviewed) != digest:
                valid = False
    return {
        "path": str(path.relative_to(root)) if path.is_relative_to(root) else str(path),
        "sha256": sha256(path) if path.is_file() else None,
        "scope": data.get("scope"), "reviewer": data.get("reviewer"),
        "source_revision": data.get("source_revision"),
        "status": "PASS" if valid else "FAIL",
    }
