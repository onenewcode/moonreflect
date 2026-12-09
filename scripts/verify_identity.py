#!/usr/bin/env python3
"""Run the M1 identity subset checks; this is not an MVP acceptance command."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

from release_evidence import candidate_digest

ROOT = Path(__file__).resolve().parents[1]
MOON_VERSION = "moon 0.1.20261207 (454d7df 2026-12-07)"
MOONC_VERSION = "v1.0.0-rc2+ca74ebe6d (2026-12-04)"
TEST_TOTAL = re.compile(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main(*, scope: str = "M1 identity/error subset only; not full M1 or MVP acceptance",
         fixture_directories: tuple[str, ...] = ("spec/fixtures/m1-identity",),
         requirement_ids: tuple[str, ...] = ("RF-ID-01", "RF-ERR-01", "RF-BE-01", "RF-AGENT-01"),
         evidence_name: str = "identity",
         extra_source_paths: tuple[str, ...] = (),
         isolated_packages: tuple[str, ...] = ("core",)) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", type=Path, default=ROOT / "_build/evidence" / evidence_name)
    args = parser.parse_args()
    evidence = args.evidence_dir.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    toolchain_bin = Path(env.get("MOONREFLECT_TOOLCHAIN_BIN", "/home/onenewcode/.moon/bin"))
    env["PATH"] = str(toolchain_bin) + os.pathsep + env.get("PATH", "")
    results: list[dict] = []
    report = {
        "scope": scope,
        "started_utc": datetime.now(timezone.utc).isoformat(),
        "contract_revision": sha256(ROOT / "spec/contract.md"),
        "candidate_sha256": candidate_digest(ROOT),
        "source_revision": subprocess.run(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, capture_output=True
        ).stdout.strip(),
        "source_sha256": {},
        "platform": platform.platform(),
        "reviewer": "PENDING independent contract_review; see delivery review record",
        "standard_library": {
            "module_manifest_sha256": sha256(toolchain_bin.parent / "lib/core/moon.mod"),
            "builtin_interface_sha256": sha256(toolchain_bin.parent / "lib/core/builtin/pkg.generated.mbti"),
        },
        "results": results,
        "not_run": [
            "M1 complete public skeleton and generator visibility prototype",
            "M2 complete descriptor/registry conformance",
            "M3 detached Value/typed adapter/walker conformance",
            "M4 schema validation/generation/drift/transaction conformance",
            "M5 complete backend/release acceptance",
        ],
    }
    for folder in ("core", "conformance", "scripts", "spec/fixtures/m1-identity", *extra_source_paths):
        for path in sorted((ROOT / folder).rglob("*")):
            if path.is_file() and "__pycache__" not in path.parts:
                report["source_sha256"][str(path.relative_to(ROOT))] = sha256(path)
    for name in ("moon.mod", "spec/contract.md"):
        report["source_sha256"][name] = sha256(ROOT / name)

    def save() -> None:
        (evidence / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
        )

    def run(label: str, command: list[str], *, cwd: Path = ROOT,
            expected_failure: str | None = None, require_tests: bool = False,
            backend: str | None = None) -> tuple[bool, str]:
        log = evidence / (label + ".log")
        try:
            completed = subprocess.run(command, cwd=cwd, env=env, text=True,
                                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            output = completed.stdout
            code = completed.returncode
        except OSError as exc:
            output, code = str(exc), 127
        # Normalize only the isolated negative module path; retain compiler diagnostics.
        if cwd != ROOT:
            output = output.replace(str(cwd), "<isolated-fixture>")
        log.write_text(output, encoding="utf-8")
        counts = [tuple(map(int, match)) for match in TEST_TOTAL.findall(output)]
        total = sum(item[0] for item in counts)
        ok = code == 0
        if expected_failure is not None:
            ok = code != 0 and re.search(expected_failure, output, re.IGNORECASE) is not None
        if require_tests:
            ok = ok and total > 0 and all(t == p and f == 0 for t, p, f in counts)
        results.append({
            "scenario_id": label,
            "requirement_ids": list(requirement_ids),
            "command": command,
            "working_directory": "." if cwd == ROOT else "<isolated-fixture>",
            "backend": backend,
            "exit_code": code,
            "executed_tests": total if require_tests else 0,
            "status": "PASS" if ok else "FAIL",
            "expected_compile_failure": expected_failure,
            "artifact": log.name,
        })
        save()
        print(f"{label}: {'PASS' if ok else 'FAIL'} (exit {code}, executed tests {total})", flush=True)
        return ok, output

    version_ok, moon_output = run("moon-version", ["moon", "version"])
    compiler_ok, compiler_output = run("moonc-version", ["moonc", "-v"])
    if not (version_ok and compiler_ok and moon_output.strip() == MOON_VERSION
            and compiler_output.strip() == MOONC_VERSION):
        report["toolchain_status"] = "FAIL: installed CLI does not match locked versions"
        save()
        print(report["toolchain_status"], file=sys.stderr)
        return 1
    report["toolchain_status"] = "PASS"
    for label, command in (("moonrun-version", ["moonrun", "--version"]),
                           ("node-version", ["node", "--version"]),
                           ("cc-version", ["cc", "--version"])):
        if not run(label, command)[0]:
            return 1

    success = run("format", ["moon", "fmt", "--check"])[0]
    baseline = {str(path.relative_to(ROOT)): path.read_bytes()
                for path in ROOT.rglob("pkg.generated.mbti")
                if "_build" not in path.parts and ".mooncakes" not in path.parts}
    success = run("public-api", ["moon", "info"])[0] and success
    current_api = {str(path.relative_to(ROOT)): path.read_bytes()
                   for path in ROOT.rglob("pkg.generated.mbti")
                   if "_build" not in path.parts and ".mooncakes" not in path.parts}
    changed = sorted(name for name in baseline.keys() | current_api.keys()
                     if baseline.get(name) != current_api.get(name))
    if not baseline or changed:
        report["api_baseline_status"] = "FAIL: missing or changed API baseline"
        report["api_baseline_changed"] = changed
        success = False
    else:
        report["api_baseline_status"] = "PASS"
    for backend in ("wasm-gc", "js", "native"):
        checks = (
            ("check", ["moon", "check", "--target", backend, "--deny-warn"], False),
            ("test-debug", ["moon", "test", "--target", backend, "--deny-warn"], True),
            ("test-release", ["moon", "test", "--target", backend, "--release", "--deny-warn"], True),
            ("build-release", ["moon", "build", "--target", backend, "--release", "--deny-warn"], False),
        )
        for mode, command, tests in checks:
            success = run(f"{backend}-{mode}", command, require_tests=tests, backend=backend)[0] and success
        for fixture_directory in fixture_directories:
            manifest = ROOT / fixture_directory / "compile-fail.json"
            for fixture in json.loads(manifest.read_text(encoding="utf-8")):
                with tempfile.TemporaryDirectory(prefix="moonreflect-identity-negative-") as temp:
                    module = Path(temp)
                    shutil.copyfile(ROOT / "moon.mod", module / "moon.mod")
                    for package in isolated_packages:
                        shutil.copytree(ROOT / package, module / package)
                    for support in fixture.get("support", []):
                        source = ROOT / support
                        target = module / source.name
                        for item in source.rglob("*"):
                            relative = item.relative_to(source)
                            destination = target / relative
                            if item.is_dir():
                                destination.mkdir(parents=True, exist_ok=True)
                                continue
                            if str(relative).endswith(".mbt.txt"):
                                destination = target / str(relative)[:-4]
                            elif str(relative).endswith("moon.pkg.txt"):
                                destination = target / "moon.pkg"
                            destination.parent.mkdir(parents=True, exist_ok=True)
                            shutil.copyfile(item, destination)
                    consumer = module / "consumer"
                    consumer.mkdir()
                    imports = fixture.get("imports", ["moonreflect/moonreflect/core"])
                    (consumer / "moon.pkg").write_text(
                        "import {\n" + "".join(f'  {json.dumps(name)},\n' for name in imports) + "}\n",
                        encoding="utf-8",
                    )
                    shutil.copyfile(ROOT / fixture["source"], consumer / "negative.mbt")
                    success = run(f"{backend}-{Path(fixture_directory).name}-{fixture['id']}",
                                  ["moon", "check", "consumer", "--target", backend], cwd=module,
                                  expected_failure=fixture["diagnostic"], backend=backend)[0] and success
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    report["status"] = "PASS" if success else "FAIL"
    report["executed_tests"] = sum(item["executed_tests"] for item in results)
    save()
    print(f"Evidence: {evidence / 'report.json'}")
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
