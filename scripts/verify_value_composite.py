#!/usr/bin/env python3
"""Verify the approved composite Value boundary and prior tested subsets."""

from verify_identity import main

if __name__ == "__main__":
    raise SystemExit(main(
        scope=(
            "M1 composite Value construction/query boundary plus identity, metadata, "
            "registry inspector and scalar Value subsets only; not snapshot/Adapter/walker, "
            "complete M1/M2/M3, generator or MVP acceptance"
        ),
        fixture_directories=(
            "spec/fixtures/m1-identity",
            "spec/fixtures/m2-metadata",
            "spec/fixtures/m2-registry",
            "spec/fixtures/m3-value",
            "spec/fixtures/m3-value-composite",
        ),
        requirement_ids=(
            "RF-ID-01", "RF-META-01", "RF-REG-01", "RF-VAL-01",
            "RF-VIS-01", "RF-ERR-01", "RF-SAFE-01", "RF-BE-01", "RF-AGENT-01",
        ),
        evidence_name="value-composite",
        extra_source_paths=(
            "registry",
            "spec/fixtures/m2-metadata",
            "spec/fixtures/m2-registry",
            "spec/fixtures/m3-value",
            "spec/fixtures/m3-value-composite",
        ),
        isolated_packages=("core", "registry"),
    ))
