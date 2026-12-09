#!/usr/bin/env python3
"""Verify M4 generated MoonBit packages through a public consumer."""

from __future__ import annotations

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
TOOL = ROOT / "tools/moonreflect-gen/main.py"
EVIDENCE = ROOT / "_build/evidence/generator"
MOON_VERSION = "moon 0.1.20261207 (454d7df 2026-12-07)"
MOONC_VERSION = "v1.0.0-rc2+ca74ebe6d (2026-12-04)"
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
    toolchain_bin = Path(
        env.get("MOONREFLECT_TOOLCHAIN_BIN", "/home/onenewcode/.moon/bin")
    )
    env["PATH"] = str(toolchain_bin) + os.pathsep + env.get("PATH", "")
    results: list[dict] = []
    report = {
        "scope": (
            "M4 deterministic source generation for structs, generic structs, "
            "enums and recursive types, plus generated-package consumer tests and "
            "--check drift; not full transaction rollback, independent review or "
            "complete M4/M5 acceptance"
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
            "multi-file transaction rollback / directory swap",
            "historical generated-file cleanup beyond the current manifest",
            "generated package across an independently published external module",
            "independent implementation review",
            "complete M1/M2/M3/M4/M5 and release acceptance",
        ],
    }
    for folder in (
        "tools/moonreflect-gen",
        "spec/fixtures/m4-schema",
        "spec/fixtures/m4-generator",
    ):
        for path in sorted((ROOT / folder).rglob("*")):
            if path.is_file() and "__pycache__" not in path.parts:
                report["source_sha256"][str(path.relative_to(ROOT))] = sha256(path)
    report["source_sha256"]["scripts/verify_generator.py"] = sha256(Path(__file__))
    report["source_sha256"]["moon.mod"] = sha256(ROOT / "moon.mod")

    def save() -> None:
        (EVIDENCE / "report.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )

    def run(
        label: str,
        command: list[str],
        *,
        cwd: Path = ROOT,
        expected: int = 0,
        require_tests: bool = False,
        backend: str | None = None,
    ) -> tuple[bool, str]:
        completed = subprocess.run(
            command,
            cwd=cwd,
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        output = completed.stdout
        if cwd != ROOT:
            output = output.replace(str(cwd), "<generated-module>")
        (EVIDENCE / f"{label}.log").write_text(output, encoding="utf-8")
        counts = [tuple(map(int, match)) for match in TEST_TOTAL.findall(output)]
        total = sum(item[0] for item in counts)
        unit_counts = re.findall(r"Ran (\d+) tests? in", output)
        if label == "unit-tests" and unit_counts:
            total = sum(map(int, unit_counts))
        ok = completed.returncode == expected
        if require_tests:
            ok = ok and total > 0 and all(t == p and f == 0 for t, p, f in counts)
        results.append(
            {
                "scenario_id": label,
                "command": command,
                "working_directory": "." if cwd == ROOT else "<generated-module>",
                "backend": backend,
                "exit_code": completed.returncode,
                "expected_exit_code": expected,
                "executed_tests": total if require_tests or label == "unit-tests" else 0,
                "status": "PASS" if ok else "FAIL",
                "artifact": f"{label}.log",
            }
        )
        save()
        print(f"{label}: {'PASS' if ok else 'FAIL'} (exit {completed.returncode}, tests {total})")
        return ok, output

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
    )[0]
    moon_ok, moon_output = run("moon-version", ["moon", "version"])
    compiler_ok, compiler_output = run("moonc-version", ["moonc", "-v"])
    if not (
        moon_ok
        and compiler_ok
        and moon_output.strip() == MOON_VERSION
        and compiler_output.strip() == MOONC_VERSION
    ):
        report["toolchain_status"] = "FAIL: installed CLI does not match locked versions"
        report["status"] = "FAIL"
        save()
        return 1
    report["toolchain_status"] = "PASS"
    for label, command in (
        ("moonrun-version", ["moonrun", "--version"]),
        ("node-version", ["node", "--version"]),
        ("cc-version", ["cc", "--version"]),
    ):
        success = run(label, command)[0] and success

    with tempfile.TemporaryDirectory(prefix="moonreflect-generator-") as temporary:
        module = Path(temporary)
        shutil.copyfile(ROOT / "moon.mod", module / "moon.mod")
        for package in ("core", "registry", "access"):
            shutil.copytree(ROOT / package, module / package)
        for fixture, package in (
            ("minimal", "generated_minimal"),
            ("enum", "generated_enum"),
            ("generic-enum", "generated_generic"),
            ("recursive", "generated_recursive"),
        ):
            success = run(
                f"generate-{fixture}",
                [
                    sys.executable,
                    str(TOOL),
                    "--schema",
                    f"spec/fixtures/m4-schema/{fixture}.json",
                    "--out",
                    str(module / package),
                ],
            )[0] and success
        materialize(
            ROOT / "spec/fixtures/m4-generator/consumer",
            module / "consumer",
        )
        success = run(
            "format-generated",
            [
                "moon",
                "fmt",
                "--check",
                "generated_minimal",
                "generated_enum",
                "generated_generic",
                "generated_recursive",
            ],
            cwd=module,
        )[0] and success
        for backend in ("wasm-gc", "js", "native"):
            success = run(
                f"{backend}-check",
                ["moon", "check", "--target", backend, "--deny-warn"],
                cwd=module,
                backend=backend,
            )[0] and success
            success = run(
                f"{backend}-test-debug",
                [
                    "moon",
                    "test",
                    "consumer",
                    "--target",
                    backend,
                    "--deny-warn",
                ],
                cwd=module,
                require_tests=True,
                backend=backend,
            )[0] and success
            success = run(
                f"{backend}-test-release",
                [
                    "moon",
                    "test",
                    "consumer",
                    "--target",
                    backend,
                    "--release",
                    "--deny-warn",
                ],
                cwd=module,
                require_tests=True,
                backend=backend,
            )[0] and success
            success = run(
                f"{backend}-build-release",
                ["moon", "build", "--target", backend, "--release", "--deny-warn"],
                cwd=module,
                backend=backend,
            )[0] and success

        generated = module / "generated_minimal"
        user_file = generated / "notes.txt"
        stale = generated / "stale.generated.mbt"
        unowned = generated / "business.generated.mbt"
        user_file.write_text("keep\n", encoding="utf-8")
        stale.write_text("stale\n", encoding="utf-8")
        unowned.write_text("business\n", encoding="utf-8")
        manifest_path = generated / "moonreflect-manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["files"] = sorted([*manifest["files"], "stale.generated.mbt"])
        manifest_path.write_text(
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        regenerate_ok = run(
            "transaction-regenerate",
            [
                sys.executable,
                str(TOOL),
                "--schema",
                "spec/fixtures/m4-schema/minimal.json",
                "--out",
                str(generated),
            ],
        )[0]
        transaction_ok = (
            regenerate_ok
            and user_file.read_text(encoding="utf-8") == "keep\n"
            and not stale.exists()
            and unowned.read_text(encoding="utf-8") == "business\n"
        )
        results.append(
            {
                "scenario_id": "transaction-preserve-user-file",
                "status": "PASS" if transaction_ok else "FAIL",
                "artifact": "transaction-regenerate.log",
            }
        )
        save()
        print(
            f"transaction-preserve-user-file: "
            f"{'PASS' if transaction_ok else 'FAIL'}"
        )
        success = success and transaction_ok
        check_command = [
            sys.executable,
            str(TOOL),
            "--schema",
            "spec/fixtures/m4-schema/minimal.json",
            "--out",
            str(generated),
            "--check",
        ]
        success = run(
            "check-clean",
            check_command,
            cwd=ROOT,
        )[0] and success
        reflect = generated / "reflect.generated.mbt"
        original_reflect = reflect.read_text(encoding="utf-8")
        reflect.write_text(original_reflect + "// drift\n", encoding="utf-8")
        drift_ok = run("check-drift-content", check_command, expected=1)[0]
        success = drift_ok and success
        reflect.write_text(original_reflect, encoding="utf-8")
        moon_pkg = generated / "moon.pkg"
        original_moon_pkg = moon_pkg.read_text(encoding="utf-8")
        moon_pkg.unlink()
        drift_ok = run("check-drift-missing", check_command, expected=1)[0]
        success = drift_ok and success
        moon_pkg.write_text(original_moon_pkg, encoding="utf-8")
        extra = generated / "extra.generated.mbt"
        extra.write_text("// extra\n", encoding="utf-8")
        drift_ok = run("check-unowned-extra", check_command, expected=0)[0]
        success = drift_ok and extra.exists() and success
        extra.unlink()

        first = module / "deterministic-a"
        second = module / "deterministic-b"
        generate_command = [
            sys.executable,
            str(TOOL),
            "--schema",
            "spec/fixtures/m4-schema/enum.json",
            "--out",
        ]
        first_ok = run(
            "deterministic-first",
            [*generate_command, str(first)],
        )[0]
        second_ok = run(
            "deterministic-second",
            [*generate_command, str(second)],
        )[0]
        names = sorted(path.name for path in first.iterdir())
        deterministic = (
            first_ok
            and second_ok
            and names == sorted(path.name for path in second.iterdir())
            and all((first / name).read_bytes() == (second / name).read_bytes() for name in names)
        )
        results.append(
            {
                "scenario_id": "deterministic-generation",
                "status": "PASS" if deterministic else "FAIL",
                "artifact": "deterministic-first.log / deterministic-second.log",
            }
        )
        save()
        print(f"deterministic-generation: {'PASS' if deterministic else 'FAIL'}")
        success = success and deterministic

    report["finished_utc"] = datetime.now(timezone.utc).isoformat()
    report["status"] = "PASS" if success else "FAIL"
    save()
    print(f"Evidence: {EVIDENCE / 'report.json'}")
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
