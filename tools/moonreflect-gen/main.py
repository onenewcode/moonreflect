#!/usr/bin/env python3
"""M4 strict schema validation and deterministic MoonBit generation."""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import sys
import tempfile

from codegen import (
    GenerationError,
    Generator,
    check_output,
    format_generated,
    write_output,
)
from schema_model import SchemaError, load_schema_set


def _write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        "w",
        encoding="utf-8",
        dir=path.parent,
        delete=False,
    ) as handle:
        json.dump(value, handle, indent=2, ensure_ascii=False, sort_keys=False)
        handle.write("\n")
        temporary = Path(handle.name)
    os.replace(temporary, path)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Strictly parse and validate moonreflect schema files, emit a "
            "normalized IR, or generate deterministic MoonBit packages."
        )
    )
    parser.add_argument(
        "--schema",
        action="append",
        required=True,
        type=Path,
        help="explicit schema input; repeat for multiple files",
    )
    parser.add_argument(
        "--validate",
        action="store_true",
        help="validate inputs and print a deterministic summary",
    )
    parser.add_argument(
        "--emit-ir",
        type=Path,
        help="write the normalized declaration/instance IR to this path",
    )
    parser.add_argument(
        "--out",
        type=Path,
        help="generate MoonBit source into this directory",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="with --out, compare generated files without writing",
    )
    args = parser.parse_args(argv)
    modes = sum(
        [
            bool(args.validate),
            args.emit_ir is not None,
            args.out is not None,
        ]
    )
    if modes != 1:
        parser.error("choose exactly one of --validate, --emit-ir or --out")
    if args.check and args.out is None:
        parser.error("--check requires --out")
    try:
        schema = load_schema_set(args.schema)
        instances = schema.closed_instances()
        if args.emit_ir is not None:
            _write_json(args.emit_ir, schema.normalized())
        if args.out is not None:
            generator = Generator(schema)
            files = format_generated(generator.files())
            if args.check:
                drift = check_output(args.out, files)
                if drift:
                    print("drift: " + ", ".join(drift), file=sys.stderr)
                    return 1
                print(
                    f"check: PASS files={len(files)} "
                    f"digest={generator.schema_digest}"
                )
                return 0
            write_output(args.out, files)
            print(
                f"generate: PASS files={len(files)} "
                f"digest={generator.schema_digest}"
            )
            return 0
        print(
            f"schema: PASS declarations={len(schema.declarations)} "
            f"roots={len(schema.roots)} instances={len(instances)}"
        )
        return 0
    except (SchemaError, GenerationError) as error:
        print(str(error), file=sys.stderr)
        return 2
    except OSError as error:
        print(f"generation I/O failed: {error.strerror}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
