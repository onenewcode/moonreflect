#!/usr/bin/env python3
"""Verify generated packages from a separate consumer module in a workspace."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

from release_evidence import candidate_digest


ROOT = Path(__file__).resolve().parents[1]
TOOL = ROOT / "tools/moonreflect-gen/main.py"
EVIDENCE = ROOT / "_build/evidence/external-module"
TEST_TOTAL = re.compile(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def materialize(source: Path, target: Path) -> None:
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


def main() -> int:
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    toolchain = env.get("MOONREFLECT_TOOLCHAIN_BIN", "")
    if toolchain:
        env["PATH"] = toolchain + os.pathsep + env.get("PATH", "")
    report = {
        "scope": (
            "M4 external consumer module importing generated packages through "
            "a MoonBit workspace; not independent review or complete M4/M5"
        ),
        "started_utc": datetime.now(timezone.utc).isoformat(),
        "source_revision": subprocess.run(
            ["git", "rev-parse", "HEAD"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        ).stdout.strip(),
        "contract_revision": sha256(ROOT / "spec/contract.md"),
        "candidate_sha256": candidate_digest(ROOT),
        "results": [],
        "status": "FAIL",
    }

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )

    def run(
        label: str,
        command: list[str],
        *,
        cwd: Path,
        require_tests: bool = False,
        backend: str | None = None,
    ) -> bool:
        completed = subprocess.run(
            command,
            cwd=cwd,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        (EVIDENCE / f"{label}.log").write_text(
            completed.stdout,
            encoding="utf-8",
        )
        counts = [tuple(map(int, m)) for m in TEST_TOTAL.findall(completed.stdout)]
        total = sum(item[0] for item in counts)
        ok = completed.returncode == 0
        if require_tests:
            ok = ok and total > 0 and all(t == p and f == 0 for t, p, f in counts)
        report["results"].append(
            {
                "scenario_id": label,
                "command": command,
                "backend": backend,
                "exit_code": completed.returncode,
                "executed_tests": total if require_tests else 0,
                "status": "PASS" if ok else "FAIL",
                "artifact": f"{label}.log",
            }
        )
        save()
        print(f"{label}: {'PASS' if ok else 'FAIL'} (exit {completed.returncode}, tests {total})")
        return ok

    with tempfile.TemporaryDirectory(prefix="moonreflect-external-") as temporary:
        workspace = Path(temporary)
        runtime = workspace / "runtime"
        runtime.mkdir()
        shutil.copyfile(ROOT / "moon.mod", runtime / "moon.mod")
        for package in ("core", "registry", "access"):
            shutil.copytree(ROOT / package, runtime / package)
        success = True
        for fixture, package in (
            ("minimal", "generated_minimal"),
            ("enum", "generated_enum"),
            ("generic-enum", "generated_generic"),
            ("recursive", "generated_recursive"),
        ):
            completed = subprocess.run(
                [
                    sys.executable,
                    str(TOOL),
                    "--schema",
                    f"spec/fixtures/m4-schema/{fixture}.json",
                    "--out",
                    str(runtime / package),
                ],
                cwd=ROOT,
                env=env,
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
            )
            (EVIDENCE / f"generate-{fixture}.log").write_text(
                completed.stdout,
                encoding="utf-8",
            )
            report["results"].append(
                {
                    "scenario_id": f"generate-{fixture}",
                    "command": [
                        sys.executable,
                        str(TOOL),
                        "--schema",
                        f"spec/fixtures/m4-schema/{fixture}.json",
                        "--out",
                        str(runtime / package),
                    ],
                    "exit_code": completed.returncode,
                    "status": "PASS" if completed.returncode == 0 else "FAIL",
                    "artifact": f"generate-{fixture}.log",
                }
            )
            save()
            success = success and completed.returncode == 0
        consumer = workspace / "consumer"
        consumer.mkdir()
        (consumer / "moon.mod").write_text(
            'name = "example/consumer"\n\n'
            'version = "0.1.0"\n\n'
            'import {\n'
            '  "moonreflect/moonreflect@0.1.0",\n'
            '}\n',
            encoding="utf-8",
        )
        materialize(
            ROOT / "spec/fixtures/m4-generator/consumer",
            consumer / "consumer",
        )
        success = run(
            "workspace-init",
            ["moon", "work", "init", "runtime", "consumer"],
            cwd=workspace,
        ) and success
        success = run(
            "workspace-sync",
            ["moon", "work", "sync"],
            cwd=workspace,
        ) and success
        success = run(
            "format-consumer",
            ["moon", "fmt", "consumer/consumer"],
            cwd=workspace,
        ) and success
        for backend in ("wasm-gc", "js", "native"):
            success = run(
                f"{backend}-check",
                ["moon", "check", "consumer/consumer", "--target", backend, "--deny-warn"],
                cwd=workspace,
                backend=backend,
            ) and success
            success = run(
                f"{backend}-test-debug",
                [
                    "moon",
                    "test",
                    "consumer/consumer",
                    "--target",
                    backend,
                    "--deny-warn",
                ],
                cwd=workspace,
                require_tests=True,
                backend=backend,
            ) and success
            success = run(
                f"{backend}-test-release",
                [
                    "moon",
                    "test",
                    "consumer/consumer",
                    "--target",
                    backend,
                    "--release",
                    "--deny-warn",
                ],
                cwd=workspace,
                require_tests=True,
                backend=backend,
            ) and success
            success = run(
                f"{backend}-build-release",
                [
                    "moon",
                    "build",
                    "consumer/consumer",
                    "--target",
                    backend,
                    "--release",
                    "--deny-warn",
                ],
                cwd=workspace,
                backend=backend,
            ) and success
        report["workspace"] = {
            "runtime_module": "moonreflect/moonreflect@0.1.0",
            "consumer_module": "example/consumer@0.1.0",
            "members": ["runtime", "consumer"],
        }
        report["status"] = "PASS" if success else "FAIL"
    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    save()
    print(f"external-module: {report['status']}")
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
