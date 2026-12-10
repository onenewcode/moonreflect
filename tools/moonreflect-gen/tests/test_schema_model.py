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

from schema_model import SchemaError, load_schema_set  # noqa: E402


def named(name: str, namespace: str = "example.test", version: int = 1, args=None):
    value = {
        "named": {
            "namespace": namespace,
            "name": name,
            "schema_version": version,
        }
    }
    if args is not None:
        value["args"] = args
    return value


def builtin(tag: str, args=None):
    value = {"builtin": tag}
    if args is not None:
        value["args"] = args
    return value


def field(field_id: int, name: str, type_expr, reflect=None):
    value = {"id": field_id, "name": name, "type": type_expr}
    if reflect is not None:
        value["reflect"] = reflect
    return value


class SchemaModelTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="moonreflect-schema-test-")
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.counter = 0

    def write(self, text: str, name: str | None = None) -> Path:
        self.counter += 1
        path = self.directory / (name or f"schema-{self.counter}.json")
        path.write_text(text, encoding="utf-8")
        return path

    def load(self, text: str):
        return load_schema_set([self.write(text)])

    def schema(
        self,
        declarations,
        roots,
        namespace: str = "example.test",
        **extra,
    ) -> str:
        data = {
            "format_version": 1,
            "namespace": namespace,
            "declarations": declarations,
            "roots": roots,
        }
        data.update(extra)
        return json.dumps(data)

    def assert_error(self, code: str, text: str):
        with self.assertRaises(SchemaError) as context:
            self.load(text)
        self.assertEqual(context.exception.code, code)

    def assert_relative_source(self, error: SchemaError, path: Path):
        expected = Path(os.path.relpath(path.resolve(), Path.cwd().resolve())).as_posix()
        self.assertEqual(error.source, expected)
        self.assertFalse(Path(error.source).is_absolute())
        self.assertNotIn(f" at {path.resolve()}", str(error))

    def test_minimal_fixture_normalizes_deterministically(self):
        path = ROOT / "spec/fixtures/m4-schema/minimal.json"
        schema = load_schema_set([path])
        self.assertEqual(len(schema.declarations), 2)
        self.assertEqual(len(schema.roots), 2)
        self.assertEqual(len(schema.closed_instances()), 2)
        first = schema.normalized()
        second = schema.normalized()
        self.assertEqual(first, second)
        self.assertEqual(
            [item["name"] for item in first["declarations"]],
            ["Box", "User"],
        )
        user = next(item for item in first["declarations"] if item["name"] == "User")
        self.assertEqual(user["fields"][2]["reflect"], False)
        self.assertEqual(user["fields"][0]["reflect"], True)
        self.assertEqual(first["roots"], first["roots"])
        self.assertEqual(len(first["instances"]), 2)

    def test_enum_payloads_and_hidden_branch(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/enum.json"])
        declaration = next(iter(schema.declarations.values()))
        self.assertEqual(declaration.kind, "enum")
        self.assertEqual([case.payload_kind for case in declaration.cases], [
            "unit",
            "tuple",
            "named",
            "tuple",
        ])
        self.assertEqual(declaration.cases[3].reflect, False)
        self.assertEqual(declaration.cases[2].fields[0].reflect, True)

    def test_recursive_fixture_closes_finite_cycle(self):
        schema = load_schema_set([ROOT / "spec/fixtures/m4-schema/recursive.json"])
        instances = schema.closed_instances()
        self.assertEqual(len(instances), 1)
        instance = next(iter(instances.values()))
        self.assertEqual(instance.fields[1].type.form, "builtin")
        self.assertEqual(instance.fields[1].type.tag, "Option")
        self.assertEqual(instance.fields[1].type.args[0].form, "named")

    def test_duplicate_json_key_and_nan_rejected(self):
        self.assert_error(
            "InvalidSchema",
            '{"format_version":1,"format_version":1,"namespace":"example.test",'
            '"declarations":[],"roots":[{"builtin":"Int"}]}',
        )
        self.assert_error(
            "InvalidSchema",
            '{"format_version":1,"namespace":"example.test","declarations":[],'
            '"roots":[{"builtin":"Int","args":[NaN]}]}',
        )

    def test_unknown_keys_and_bool_integers_rejected(self):
        self.assert_error(
            "InvalidSchema",
            self.schema([], [builtin("Int")], extra=True),
        )
        self.assert_error(
            "InvalidSchema",
            self.schema(
                [
                    {
                        "name": "User",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [
                            {
                                "id": True,
                                "name": "id",
                                "type": builtin("Int"),
                            }
                        ],
                    }
                ],
                [named("User")],
            ),
        )

    def test_type_expression_forms_and_arity(self):
        schema = self.load(
            self.schema(
                [
                    {
                        "name": "Box",
                        "schema_version": 1,
                        "parameters": ["T"],
                        "kind": "struct",
                        "fields": [field(1, "value", {"param": "T"}, True)],
                    }
                ],
                [named("Box", args=[builtin("Int")])],
            )
        )
        self.assertEqual(len(schema.closed_instances()), 1)
        self.assert_error(
            "InvalidSchema",
            self.schema(
                [
                    {
                        "name": "Bad",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [
                            field(
                                1,
                                "value",
                                {"builtin": "Int", "param": "T"},
                            )
                        ],
                    }
                ],
                [named("Bad")],
            ),
        )
        self.assert_error(
            "UnsupportedType",
            self.schema(
                [
                    {
                        "name": "Bad",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [field(1, "value", builtin("Map"))],
                    }
                ],
                [named("Bad")],
            ),
        )
        self.assert_error(
            "InvalidArity",
            self.schema(
                [
                    {
                        "name": "Bad",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [field(1, "value", builtin("Array"))],
                    }
                ],
                [named("Bad")],
            ),
        )

    def test_member_validation_and_payload_shapes(self):
        duplicate = self.schema(
            [
                {
                    "name": "Bad",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "struct",
                    "fields": [
                        field(1, "value", builtin("Int")),
                        field(1, "other", builtin("Int")),
                    ],
                }
            ],
            [named("Bad")],
        )
        self.assert_error("DuplicateMember", duplicate)
        empty_tuple = self.schema(
            [
                {
                    "name": "Bad",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "enum",
                    "cases": [
                        {
                            "id": 1,
                            "name": "Empty",
                            "payload": {"kind": "tuple", "items": []},
                        }
                    ],
                }
            ],
            [named("Bad")],
        )
        self.assert_error("InvalidSchema", empty_tuple)
        unit_extra = self.schema(
            [
                {
                    "name": "Bad",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "enum",
                    "cases": [
                        {
                            "id": 1,
                            "name": "Ready",
                            "payload": {"kind": "unit", "items": []},
                        }
                    ],
                }
            ],
            [named("Bad")],
        )
        self.assert_error("InvalidSchema", unit_extra)
        keyword = self.schema(
            [
                {
                    "name": "Bad",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "struct",
                    "fields": [field(1, "match", builtin("Int"))],
                }
            ],
            [named("Bad")],
        )
        self.assert_error("InvalidSchema", keyword)

    def test_unresolved_arity_and_unbound_parameter(self):
        self.assert_error(
            "UnresolvedType",
            self.schema(
                [
                    {
                        "name": "Bad",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [field(1, "value", named("Missing"))],
                    }
                ],
                [named("Bad")],
            ),
        )
        self.assert_error(
            "InvalidArity",
            self.schema(
                [
                    {
                        "name": "Box",
                        "schema_version": 1,
                        "parameters": ["T"],
                        "kind": "struct",
                        "fields": [field(1, "value", {"param": "T"})],
                    }
                ],
                [named("Box")],
            ),
        )
        self.assert_error(
            "InvalidSchema",
            self.schema(
                [
                    {
                        "name": "Bad",
                        "schema_version": 1,
                        "parameters": ["T"],
                        "kind": "struct",
                        "fields": [field(1, "value", {"param": "U"})],
                    }
                ],
                [named("Bad", args=[builtin("Int")])],
            ),
        )

    def test_errors_include_input_source_path(self):
        invalid = self.write(
            self.schema([], [builtin("Array")]),
            "with-source.json",
        )
        with self.assertRaises(SchemaError) as context:
            load_schema_set([invalid])
        message = str(context.exception)
        self.assertIn("with-source.json", message)
        self.assertIn("roots[0].args", message)

    def test_diagnostic_sources_are_relative_and_do_not_leak_host_paths(self):
        invalid = self.write(self.schema([], [builtin("Array")]), "absolute.json")
        with patch("pathlib.Path.cwd", return_value=self.directory):
            with self.assertRaises(SchemaError) as context:
                load_schema_set([invalid.resolve()])
        self.assertEqual(context.exception.source, "absolute.json")
        self.assertNotIn(str(self.directory), str(context.exception))
        with self.assertRaises(SchemaError) as context:
            load_schema_set([invalid.resolve()])
        self.assert_relative_source(context.exception, invalid)
        with self.assertRaises(SchemaError) as context:
            load_schema_set([self.directory / "missing.json"])
        self.assert_relative_source(context.exception, self.directory / "missing.json")

    def test_multiple_input_diagnostics_keep_local_root_and_declaration_paths(self):
        first = self.write(self.schema([], [builtin("Int")]), "first.json")
        bad_root = self.write(self.schema([], [named("Missing")]), "bad-root.json")
        with self.assertRaises(SchemaError) as context:
            load_schema_set([first, bad_root])
        self.assert_relative_source(context.exception, bad_root)
        self.assertEqual(context.exception.path, "roots[0]")
        bad_declaration = self.write(self.schema([{
            "name": "Holder", "schema_version": 1, "parameters": [],
            "kind": "struct", "fields": [field(1, "missing", named("Missing"))],
        }], []), "bad-declaration.json")
        with self.assertRaises(SchemaError) as context:
            load_schema_set([first, bad_declaration])
        self.assert_relative_source(context.exception, bad_declaration)
        self.assertEqual(context.exception.path, "declarations[0].fields[0].type")

    def test_external_inputs_with_same_basename_keep_distinct_sources(self):
        inputs = []
        for name in ("one", "two"):
            directory = self.directory / name
            directory.mkdir()
            path = directory / "same.json"
            path.write_text(self.schema([], [named("Missing")]), encoding="utf-8")
            inputs.append(path)
        sources = []
        for order in (inputs, list(reversed(inputs))):
            with self.assertRaises(SchemaError) as context:
                load_schema_set(order)
            self.assert_relative_source(context.exception, order[0])
            self.assertEqual(context.exception.path, "roots[0]")
            sources.append(context.exception.source)
        self.assertNotEqual(sources[0], sources[1])
        self.assertTrue(sources[0].endswith("/one/same.json"))
        self.assertTrue(sources[1].endswith("/two/same.json"))

    def test_json_failures_preserve_source_without_absolute_path(self):
        for text in (
            '{"format_version":1,"format_version":1}',
            '{"value":NaN}',
            '{',
            '[' * 2000 + '0' + ']' * 2000,
        ):
            with self.subTest(text=text[:40]):
                path = self.write(text, "invalid-json.json")
                with self.assertRaises(SchemaError) as context:
                    load_schema_set([path])
                self.assert_relative_source(context.exception, path)

    def test_expansion_failure_uses_the_expanding_declaration_source(self):
        first = self.write(self.schema([], [builtin("Int")]), "first.json")
        infinite = ROOT / "spec/fixtures/m4-schema/infinite.json"
        second = self.write(infinite.read_text(encoding="utf-8"), "growing.json")
        with self.assertRaises(SchemaError) as context:
            load_schema_set([first, second])
        self.assertEqual(context.exception.code, "LimitExceeded")
        self.assert_relative_source(context.exception, second)
        self.assertTrue(context.exception.path.startswith("declarations[0]."))

    def test_duplicate_declarations_and_roots(self):
        duplicate = self.schema(
            [
                {
                    "name": "User",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "struct",
                    "fields": [],
                },
                {
                    "name": "User",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "struct",
                    "fields": [],
                },
            ],
            [named("User")],
        )
        self.assert_error("DescriptorConflict", duplicate)
        roots = self.load(
            self.schema(
                [
                    {
                        "name": "User",
                        "schema_version": 1,
                        "parameters": [],
                        "kind": "struct",
                        "fields": [],
                    }
                ],
                [named("User"), named("User")],
            )
        )
        self.assertEqual(len(roots.normalized()["roots"]), 1)

    def test_infinite_generic_expansion_hits_budget(self):
        with self.assertRaises(SchemaError) as context:
            load_schema_set([ROOT / "spec/fixtures/m4-schema/infinite.json"])
        self.assertEqual(context.exception.code, "LimitExceeded")
        self.assertLess(len(str(context.exception)), 500)

    def test_multiple_files_merge_and_duplicate_key(self):
        user = self.schema(
            [
                {
                    "name": "User",
                    "schema_version": 1,
                    "parameters": [],
                    "kind": "struct",
                    "fields": [field(1, "id", builtin("Int"), True)],
                }
            ],
            [],
        )
        roots = self.schema([], [named("User")])
        schema = load_schema_set([self.write(user), self.write(roots)])
        self.assertEqual(len(schema.declarations), 1)
        self.assertEqual(len(schema.closed_instances()), 1)
        duplicate = self.write(user, "duplicate.json")
        with self.assertRaises(SchemaError) as context:
            load_schema_set([self.write(user), duplicate])
        self.assertEqual(context.exception.code, "DescriptorConflict")

    def test_input_order_does_not_change_normalized_ir(self):
        user = {
            "name": "User",
            "schema_version": 1,
            "parameters": [],
            "kind": "struct",
            "fields": [field(1, "id", builtin("Int"), True)],
        }
        box = {
            "name": "Box",
            "schema_version": 1,
            "parameters": ["T"],
            "kind": "struct",
            "fields": [field(1, "value", {"param": "T"}, True)],
        }
        first = self.load(
            self.schema(
                [user, box],
                [named("User"), named("Box", args=[builtin("Int")])],
            )
        ).normalized()
        second = self.load(
            self.schema(
                [box, user],
                [named("Box", args=[builtin("Int")]), named("User")],
            )
        ).normalized()
        self.assertEqual(first, second)

    def test_input_size_and_type_depth_boundaries(self):
        valid = self.schema([], [builtin("Int")])
        oversized = self.write(" " * (8 * 1024 * 1024) + valid)
        with self.assertRaises(SchemaError) as context:
            load_schema_set([oversized])
        self.assertEqual(context.exception.code, "LimitExceeded")
        nested = builtin("Int")
        for _ in range(63):
            nested = builtin("Array", [nested])
        self.load(self.schema([], [nested]))
        too_deep = builtin("Array", [nested])
        with self.assertRaises(SchemaError) as context:
            self.load(self.schema([], [too_deep]))
        self.assertEqual(context.exception.code, "LimitExceeded")

    def test_declaration_limit_exact(self):
        def empty(name: str):
            return {
                "name": name,
                "schema_version": 1,
                "parameters": [],
                "kind": "struct",
                "fields": [],
            }

        declarations = [empty(f"Type{index}") for index in range(10000)]
        roots = [named(f"Type{index}") for index in range(10000)]
        schema = self.load(self.schema(declarations, roots))
        self.assertEqual(len(schema.declarations), 10000)
        self.assertEqual(len(schema.closed_instances()), 10000)
        with self.assertRaises(SchemaError) as context:
            self.load(self.schema(declarations + [empty("Extra")], roots))
        self.assertEqual(context.exception.code, "LimitExceeded")

    def test_instance_limit_exact_and_exceeded(self):
        def empty(name: str):
            return {
                "name": name,
                "schema_version": 1,
                "parameters": [],
                "kind": "struct",
                "fields": [],
            }

        declarations = [empty(f"Type{index}") for index in range(9999)]
        declarations.append(
            {
                "name": "Box",
                "schema_version": 1,
                "parameters": ["T"],
                "kind": "struct",
                "fields": [field(1, "value", {"param": "T"})],
            }
        )
        roots = [named(f"Type{index}") for index in range(9999)]
        exact = self.load(
            self.schema(declarations, roots + [named("Box", args=[builtin("Int")])])
        )
        self.assertEqual(len(exact.closed_instances()), 10000)
        with self.assertRaises(SchemaError) as context:
            self.load(
                self.schema(
                    declarations,
                    roots
                    + [
                        named("Box", args=[builtin("Int")]),
                        named("Box", args=[builtin("String")]),
                    ],
                )
            )
        self.assertEqual(context.exception.code, "LimitExceeded")

    def test_cli_validate_and_emit_ir(self):
        valid = ROOT / "spec/fixtures/m4-schema/minimal.json"
        completed = subprocess.run(
            [sys.executable, str(TOOL_DIR / "main.py"), "--schema", str(valid), "--validate"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertIn("schema: PASS", completed.stdout)
        invalid = ROOT / "spec/fixtures/m4-schema/invalid-unresolved.json"
        completed = subprocess.run(
            [sys.executable, str(TOOL_DIR / "main.py"), "--schema", str(invalid), "--validate"],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        self.assertEqual(completed.returncode, 2)
        self.assertIn("UnresolvedType", completed.stderr)
        output = self.directory / "ir.json"
        completed = subprocess.run(
            [
                sys.executable,
                str(TOOL_DIR / "main.py"),
                "--schema",
                str(valid),
                "--emit-ir",
                str(output),
            ],
            cwd=ROOT,
            text=True,
            capture_output=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        data = json.loads(output.read_text(encoding="utf-8"))
        self.assertEqual(data["format_version"], 1)
        self.assertEqual(len(data["instances"]), 2)


if __name__ == "__main__":
    unittest.main()
