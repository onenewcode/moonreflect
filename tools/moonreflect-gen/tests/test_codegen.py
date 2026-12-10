from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


TOOL_DIR = Path(__file__).resolve().parents[1]
ROOT = TOOL_DIR.parents[1]
sys.path.insert(0, str(TOOL_DIR))

from codegen import (  # noqa: E402
    GenerationError,
    Generator,
    check_output,
    write_output,
    TYPES_FILE,
    MANIFEST_NAME,
)
from schema_model import SchemaError, load_schema_set  # noqa: E402


class CodegenTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="moonreflect-codegen-test-")
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)

    def write_schema(self, value, name="schema.json") -> Path:
        path = self.directory / name
        path.write_text(json.dumps(value), encoding="utf-8")
        return path

    def test_minimal_generation_is_deterministic_and_complete(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        first = Generator(schema).files()
        second = Generator(schema).files()
        self.assertEqual(first, second)
        self.assertEqual(
            sorted(first),
            [
                "moon.pkg",
                "moonreflect-manifest.json",
                "reflect.generated.mbt",
                "types.generated.mbt",
            ],
        )
        self.assertIn("pub struct User", first["types.generated.mbt"])
        self.assertIn("pub fn[T] Box::new", first["types.generated.mbt"])
        self.assertIn(
            "pub fn adapter_N_example_model_User_1",
            first["reflect.generated.mbt"],
        )
        self.assertIn(
            "builder.add_batch([",
            first["reflect.generated.mbt"],
        )
        self.assertIn(
            "ctx.descend(@core.PathSegment::Field(1))",
            first["reflect.generated.mbt"],
        )
        manifest = json.loads(first["moonreflect-manifest.json"])
        self.assertEqual(manifest["generator"], "moonreflect-gen")
        self.assertEqual(
            manifest["files"],
            ["moon.pkg", "reflect.generated.mbt", "types.generated.mbt"],
        )
        self.assertEqual(len(manifest["schema_digest"]), 64)

    def test_hidden_only_named_type_stays_out_of_public_reflection(self):
        schema = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.hidden",
                "declarations": [
                    {
                        "name": "Secret",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [
                            {
                                "id": 1,
                                "name": "value",
                                "type": {"builtin": "String"},
                                "reflect": True,
                            }
                        ],
                    },
                    {
                        "name": "Public",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [
                            {
                                "id": 1,
                                "name": "name",
                                "type": {"builtin": "String"},
                                "reflect": True,
                            },
                            {
                                "id": 2,
                                "name": "secret",
                                "type": {
                                    "named": {
                                        "namespace": "example.hidden",
                                        "name": "Secret",
                                        "schema_version": 1,
                                    }
                                },
                                "reflect": False,
                            },
                        ],
                    },
                ],
                "roots": [
                    {
                        "named": {
                            "namespace": "example.hidden",
                            "name": "Public",
                            "schema_version": 1,
                        }
                    }
                ],
            }
        )
        schema_set = load_schema_set([schema])
        generator = Generator(schema_set)
        self.assertEqual(len(generator.source_instances), 2)
        self.assertEqual(len(generator.public_instances), 1)
        files = generator.files()
        self.assertIn("pub struct Secret", files["types.generated.mbt"])
        self.assertNotIn("desc_N_example_hidden_Secret_1", files["reflect.generated.mbt"])
        self.assertNotIn("adapter_N_example_hidden_Secret_1", files["reflect.generated.mbt"])
        self.assertIn("ignore(value.secret)", files["reflect.generated.mbt"])

    def test_name_collisions_are_rejected(self):
        first = self.write_schema(
            {
                "format_version": 1,
                "namespace": "one.model",
                "declarations": [
                    {
                        "name": "User",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [
                    {
                        "named": {
                            "namespace": "one.model",
                            "name": "User",
                            "schema_version": 1,
                        }
                    }
                ],
            },
            "one.json",
        )
        second = self.write_schema(
            {
                "format_version": 1,
                "namespace": "two.model",
                "declarations": [
                    {
                        "name": "User",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [],
            },
            "two.json",
        )
        with self.assertRaises(SchemaError) as context:
            Generator(load_schema_set([first, second]))
        self.assertEqual(context.exception.code, "DescriptorConflict")
        reserved = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.reserved",
                "declarations": [
                    {
                        "name": "Value",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [
                    {
                        "named": {
                            "namespace": "example.reserved",
                            "name": "Value",
                            "schema_version": 1,
                        }
                    }
                ],
            },
            "reserved.json",
        )
        with self.assertRaises(SchemaError) as context:
            Generator(load_schema_set([reserved]))
        self.assertEqual(context.exception.code, "InvalidSchema")

    def test_unicode_and_cross_version_name_matrix(self):
        unicode_field = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.unicode",
                "declarations": [
                    {
                        "name": "User",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [
                            {
                                "id": 1,
                                "name": "名字",
                                "type": {"builtin": "String"},
                            }
                        ],
                    }
                ],
                "roots": [
                    {
                        "named": {
                            "namespace": "example.unicode",
                            "name": "User",
                            "schema_version": 1,
                        }
                    }
                ],
            },
            "unicode-field.json",
        )
        with self.assertRaises(SchemaError) as context:
            load_schema_set([unicode_field])
        self.assertEqual(context.exception.code, "InvalidSchema")
        unicode_name = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.unicode",
                "declarations": [
                    {
                        "name": "用户",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [],
            },
            "unicode-name.json",
        )
        with self.assertRaises(SchemaError) as context:
            load_schema_set([unicode_name])
        self.assertEqual(context.exception.code, "InvalidTypeKey")
        version_one = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.version",
                "declarations": [
                    {
                        "name": "User",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [
                    {
                        "named": {
                            "namespace": "example.version",
                            "name": "User",
                            "schema_version": 1,
                        }
                    }
                ],
            },
            "version-one.json",
        )
        version_two = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.version",
                "declarations": [
                    {
                        "name": "User",
                        "schema_version": 2,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [
                    {
                        "named": {
                            "namespace": "example.version",
                            "name": "User",
                            "schema_version": 2,
                        }
                    }
                ],
            },
            "version-two.json",
        )
        with self.assertRaises(SchemaError) as context:
            Generator(load_schema_set([version_one, version_two]))
        self.assertEqual(context.exception.code, "DescriptorConflict")

    def test_declaration_and_parameter_keywords_rejected(self):
        declaration = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.keyword",
                "declarations": [
                    {
                        "name": "Self",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [],
            },
            "declaration-keyword.json",
        )
        with self.assertRaises(SchemaError) as context:
            load_schema_set([declaration])
        self.assertEqual(context.exception.code, "InvalidSchema")
        parameter = self.write_schema(
            {
                "format_version": 1,
                "namespace": "example.keyword",
                "declarations": [
                    {
                        "name": "Box",
                        "schema_version": 1,
                        "parameters": ["Self"],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                "roots": [],
            },
            "parameter-keyword.json",
        )
        with self.assertRaises(SchemaError) as context:
            load_schema_set([parameter])
        self.assertEqual(context.exception.code, "InvalidSchema")

    def test_write_and_check_drift(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        write_output(output, files)
        self.assertEqual(check_output(output, files), [])
        (output / "types.generated.mbt").write_text("changed\n", encoding="utf-8")
        self.assertEqual(check_output(output, files), ["types.generated.mbt"])
        write_output(output, files)
        (output / "extra.generated.mbt").write_text("extra\n", encoding="utf-8")
        self.assertEqual(check_output(output, files), [])
        (output / "extra.generated.mbt").unlink()
        (output / "moonreflect-manifest.json").write_text(
            json.dumps(
                {
                    "files": [
                        "moon.pkg",
                        "reflect.generated.mbt",
                        "types.generated.mbt",
                        "legacy.generated.mbt",
                    ]
                }
            ),
            encoding="utf-8",
        )
        drift = check_output(output, files)
        self.assertIn("legacy.generated.mbt", drift)
        self.assertIn("moonreflect-manifest.json", drift)
        write_output(output, files)
        (output / "moon.pkg").unlink()
        self.assertEqual(check_output(output, files), ["moon.pkg"])

    def test_check_detects_byte_drift_without_rewriting(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        write_output(output, files)
        changed = files[TYPES_FILE].replace("\n", "\r\n").encode("utf-8")
        (output / TYPES_FILE).write_bytes(changed)
        self.assertEqual(check_output(output, files), [TYPES_FILE])
        self.assertEqual((output / TYPES_FILE).read_bytes(), changed)
        (output / TYPES_FILE).write_bytes(b"\xff")
        self.assertEqual(check_output(output, files), [TYPES_FILE])

    def test_check_rejects_symlink_files_directories_and_dangling_links(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        write_output(output, files)
        external = self.directory / "outside.mbt"
        external.write_text(files[TYPES_FILE], encoding="utf-8")
        for name, target in (
            (TYPES_FILE, external),
            (TYPES_FILE, self.directory / "absent"),
            (MANIFEST_NAME, external),
        ):
            with self.subTest(name=name, target=target.name):
                (output / name).unlink()
                (output / name).symlink_to(target)
                with self.assertRaises(GenerationError):
                    check_output(output, files)
                self.assertTrue((output / name).is_symlink())
                (output / name).unlink()
                (output / name).write_text(files[name], encoding="utf-8")
        link = self.directory / "directory-link"
        link.symlink_to(output)
        with self.assertRaises(GenerationError):
            check_output(link, files)
        dangling = self.directory / "dangling-link"
        dangling.symlink_to(self.directory / "absent-directory")
        with self.assertRaises(GenerationError):
            write_output(dangling, files)

    def test_invalid_manifest_is_rejected_before_directory_mutation(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        write_output(output, files)
        for manifest in (
            [], {}, {"files": "types.generated.mbt"}, {"files": [1]},
            {"files": ["../outside.mbt"]}, {"files": ["/outside.mbt"]},
            {"files": ["nested/file.mbt"]}, {"files": [".."]},
            {"files": ["types.generated.mbt", "types.generated.mbt"]},
        ):
            with self.subTest(manifest=manifest):
                (output / MANIFEST_NAME).write_text(json.dumps(manifest), encoding="utf-8")
                before = {path.name: path.read_bytes() for path in output.iterdir()}
                with self.assertRaises(GenerationError):
                    check_output(output, files)
                with self.assertRaises(GenerationError):
                    write_output(output, files)
                self.assertEqual(before, {
                    path.name: path.read_bytes() for path in output.iterdir()
                })
                self.assertEqual(list(self.directory.glob(".moonreflect-*")), [])

    def test_generated_collection_preflight_precedes_struct_and_enum_children(self):
        minimal = Generator(load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"]))
        for ref, instance in minimal.public_instances.items():
            encoded = minimal._encode_struct(ref, instance)
            check = encoded.index("ctx.check_children(")
            self.assertLess(check, encoded.index("ctx.descend("))
        enums = Generator(load_schema_set([ROOT / "spec/fixtures/m4-schema/enum.json"]))
        for ref, instance in enums.public_instances.items():
            encoded = enums._encode_enum(ref, instance)
            for case in instance.cases:
                if not case.reflect:
                    continue
                count = len(case.items) if case.payload_kind == "tuple" else sum(
                    field.reflect for field in case.fields
                )
                branch = encoded.index(f"{instance.declaration.key.name}Repr::{case.name}")
                check = encoded.index(f"ctx.check_children({count})", branch)
                child = f"ctx.case({case.id}).descend("
                if child in encoded:
                    self.assertLess(check, encoded.index(child))

    def test_generated_name_errors_keep_actual_input_source(self):
        first = self.write_schema({
            "format_version": 1, "namespace": "example.first", "declarations": [],
            "roots": [{"builtin": "Int"}],
        }, "first.json")
        second = self.write_schema({
            "format_version": 1, "namespace": "example.second", "declarations": [{
                "name": "Value", "schema_version": 1, "parameters": [],
                "kind": "struct", "fields": [],
            }], "roots": [],
        }, "reserved.json")
        with self.assertRaises(SchemaError) as context:
            Generator(load_schema_set([first, second]))
        expected = Path(os.path.relpath(second.resolve(), Path.cwd().resolve())).as_posix()
        self.assertEqual(context.exception.source, expected)
        self.assertEqual(context.exception.path, "declarations[0]")
        self.assertFalse(Path(context.exception.source).is_absolute())
        self.assertNotIn(f" at {second.resolve()}", str(context.exception))

    def test_write_output_preserves_user_files_and_cleans_stale_generated(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        output.mkdir()
        (output / "notes.txt").write_text("keep", encoding="utf-8")
        (output / "business.generated.mbt").write_text("business", encoding="utf-8")
        nested = output / "nested"
        nested.mkdir()
        (nested / "keep.txt").write_text("keep", encoding="utf-8")
        (output / "old.generated.mbt").write_text("old", encoding="utf-8")
        (output / "moonreflect-manifest.json").write_text(
            json.dumps({"files": ["old.generated.mbt"]}),
            encoding="utf-8",
        )
        write_output(output, files)
        self.assertEqual((output / "notes.txt").read_text(encoding="utf-8"), "keep")
        self.assertEqual(
            (output / "business.generated.mbt").read_text(encoding="utf-8"),
            "business",
        )
        self.assertEqual(
            (nested / "keep.txt").read_text(encoding="utf-8"),
            "keep",
        )
        self.assertFalse((output / "old.generated.mbt").exists())
        for name in files:
            self.assertTrue((output / name).exists(), name)
        manifest = json.loads(
            (output / "moonreflect-manifest.json").read_text(encoding="utf-8")
        )
        self.assertNotIn("old.generated.mbt", manifest["files"])

    def test_write_output_rejects_symlink_directory(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        target = self.directory / "target"
        target.mkdir()
        link = self.directory / "link"
        link.symlink_to(target)
        with self.assertRaises(GenerationError):
            write_output(link, files)

    def test_write_output_rejects_symlink_output_file(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        output.mkdir()
        outside = self.directory / "outside.mbt"
        outside.write_text("protected\n", encoding="utf-8")
        (output / TYPES_FILE).symlink_to(outside)
        with self.assertRaises(GenerationError):
            write_output(output, files)
        self.assertEqual(outside.read_text(encoding="utf-8"), "protected\n")
        self.assertTrue((output / TYPES_FILE).is_symlink())

    def test_write_output_rolls_back_on_swap_failure(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        output.mkdir()
        (output / "notes.txt").write_text("keep", encoding="utf-8")
        real_replace = __import__("codegen").os.replace
        calls = []

        def failing_replace(source, destination):
            calls.append((Path(source), Path(destination)))
            if len(calls) == 2:
                raise OSError("injected swap failure")
            return real_replace(source, destination)

        with patch("codegen.os.replace", side_effect=failing_replace):
            with self.assertRaises(OSError):
                write_output(output, files)
        self.assertEqual((output / "notes.txt").read_text(encoding="utf-8"), "keep")
        self.assertEqual(list(self.directory.glob(".moonreflect-*")), [])
        self.assertEqual(len(calls), 3)

    def test_double_swap_failure_preserves_recoverable_original_backup(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/minimal.json"])
        files = Generator(schema).files()
        output = self.directory / "generated"
        write_output(output, files)
        (output / "notes.txt").write_text("keep business notes", encoding="utf-8")
        before = {path.name: path.read_bytes() for path in output.iterdir()}
        real_replace = __import__("codegen").os.replace
        calls = []

        def failing_replace(source, destination):
            calls.append((Path(source), Path(destination)))
            if len(calls) in (2, 3):
                raise OSError("injected replacement and rollback failure")
            return real_replace(source, destination)

        with patch("codegen.os.replace", side_effect=failing_replace):
            with self.assertRaises(GenerationError) as context:
                write_output(output, files)
        self.assertFalse(output.exists())
        backups = list(self.directory.glob(".moonreflect-backup-*"))
        self.assertEqual(len(backups), 1)
        backup = backups[0]
        self.assertEqual(before, {
            path.name: path.read_bytes() for path in backup.iterdir()
        })
        self.assertIn(backup.name, str(context.exception))
        self.assertNotIn(f"preserved at {backup}", str(context.exception))
        self.assertEqual(list(self.directory.glob(".moonreflect-staging-*")), [])
        self.assertEqual(len(calls), 3)
        real_replace(backup, output)
        self.assertEqual((output / "notes.txt").read_text(encoding="utf-8"), "keep business notes")

    def test_cli_out_and_check_exit_codes(self):
        output = self.directory / "generated"
        valid = ROOT / "spec/fixtures/m4-schema/minimal.json"
        command = [
            sys.executable,
            str(TOOL_DIR / "main.py"),
            "--schema",
            str(valid),
            "--out",
            str(output),
        ]
        completed = subprocess.run(
            command,
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertIn("generate: PASS", completed.stdout)
        completed = subprocess.run(
            [*command, "--check"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertIn("check: PASS", completed.stdout)
        (output / "reflect.generated.mbt").write_text("drift\n", encoding="utf-8")
        completed = subprocess.run(
            [*command, "--check"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        self.assertEqual(completed.returncode, 1)
        self.assertIn("reflect.generated.mbt", completed.stderr)


if __name__ == "__main__":
    unittest.main()
