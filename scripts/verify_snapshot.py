#!/usr/bin/env python3
"""Verify the M3 typed adapter, detached snapshot and walker boundary."""

from verify_identity import main

if __name__ == "__main__":
    raise SystemExit(main(
        scope=(
            "M3 typed Adapter, detached snapshot, session budgets, frozen-registry "
            "validation and generic walker plus all prior tested subsets; not the "
            "generator, write/call extensions or complete M1/M2/M3/M4/M5 acceptance"
        ),
        fixture_directories=(
            "spec/fixtures/m1-identity",
            "spec/fixtures/m2-metadata",
            "spec/fixtures/m2-registry",
            "spec/fixtures/m3-value",
            "spec/fixtures/m3-value-composite",
            "spec/fixtures/m3-snapshot",
        ),
        requirement_ids=(
            "RF-ID-01", "RF-META-01", "RF-REG-01", "RF-VAL-01",
            "RF-VIS-01", "RF-ERR-01", "RF-SAFE-01", "RF-BE-01", "RF-AGENT-01",
        ),
        evidence_name="snapshot",
        extra_source_paths=(
            "access",
            "registry",
            "spec/fixtures/m2-metadata",
            "spec/fixtures/m2-registry",
            "spec/fixtures/m3-value",
            "spec/fixtures/m3-value-composite",
            "spec/fixtures/m3-snapshot",
        ),
        isolated_packages=("core", "registry", "access"),
    ))
