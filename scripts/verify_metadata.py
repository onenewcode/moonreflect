#!/usr/bin/env python3
"""Verify identity plus metadata subsets using the shared locked-toolchain matrix."""

from verify_identity import main

if __name__ == "__main__":
    raise SystemExit(main(
        scope="M1 identity + metadata subsets only; not complete M1/M2 or MVP acceptance",
        fixture_directories=("spec/fixtures/m1-identity", "spec/fixtures/m2-metadata"),
        requirement_ids=("RF-ID-01", "RF-META-01", "RF-VIS-01", "RF-ERR-01", "RF-SAFE-01", "RF-BE-01", "RF-AGENT-01"),
        evidence_name="metadata",
        extra_source_paths=("spec/fixtures/m2-metadata",),
    ))
