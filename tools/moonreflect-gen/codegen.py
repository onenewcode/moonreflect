"""Deterministic MoonBit code generation for the M4 checkpoint."""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from typing import Any
import uuid

from schema_model import (
    BUILTIN_ARITY,
    Case,
    Declaration,
    Field,
    Instance,
    SchemaError,
    SchemaSet,
    TypeExpr,
    TypeRef,
    _ref_sort_key,
    diagnostic_source,
)


GENERATOR_NAME = "moonreflect-gen"
GENERATOR_VERSION = "m4-codegen-checkpoint"
MANIFEST_NAME = "moonreflect-manifest.json"
MOON_PKG_NAME = "moon.pkg"
TYPES_FILE = "types.generated.mbt"
REFLECT_FILE = "reflect.generated.mbt"

RESERVED_TYPE_NAMES = {
    *BUILTIN_ARITY.keys(),
    "Value",
    "TypeRef",
    "TypeDesc",
    "FieldDesc",
    "CaseDesc",
    "CasePayload",
    "TypeKey",
    "TypeKind",
    "ErrorCode",
    "PathSegment",
    "ReflectError",
    "Adapter",
    "SnapshotSession",
    "SnapshotLimits",
    "Registry",
    "RegistryBuilder",
    "GraphLimits",
}


class GenerationError(Exception):
    """A deterministic generation or formatting failure."""


def _error(code: str, path: str, message: str) -> SchemaError:
    return SchemaError(code, path, message)


def _sanitize(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9_]", "_", value)


def mangle_ref(ref: TypeRef) -> str:
    if ref.form == "builtin":
        parts = ["B", ref.tag]
    else:
        assert ref.key is not None
        parts = [
            "N",
            _sanitize(ref.key.namespace),
            _sanitize(ref.key.name),
            str(ref.key.schema_version),
        ]
    parts.extend(mangle_ref(arg) for arg in ref.args)
    return "_".join(parts)


def _type_params(declaration: Declaration) -> str:
    if not declaration.parameters:
        return ""
    return "[" + ", ".join(declaration.parameters) + "]"


def _source_builtin(tag: str, args: list[str]) -> str:
    if tag == "Unit":
        return "Unit"
    if tag == "Bool":
        return "Bool"
    if tag == "Int":
        return "Int32"
    if tag == "Int64":
        return "Int64"
    if tag == "Double":
        return "Double"
    if tag == "String":
        return "String"
    if tag == "Array":
        return f"Array[{args[0]}]"
    if tag == "Option":
        return f"Option[{args[0]}]"
    if tag == "Result":
        return f"Result[{args[0]}, {args[1]}]"
    raise _error("UnsupportedType", "", f"unsupported builtin tag {tag!r}")


def source_type_expr(expr: TypeExpr) -> str:
    if expr.form == "param":
        return expr.parameter
    args = [source_type_expr(arg) for arg in expr.args]
    if expr.form == "builtin":
        return _source_builtin(expr.tag, args)
    assert expr.key is not None
    name = expr.key.name
    if args:
        return f"{name}[{', '.join(args)}]"
    return name


def source_type_ref(ref: TypeRef) -> str:
    if ref.form == "builtin":
        return _source_builtin(ref.tag, [source_type_ref(arg) for arg in ref.args])
    assert ref.key is not None
    name = ref.key.name
    if ref.args:
        return f"{name}[{', '.join(source_type_ref(arg) for arg in ref.args)}]"
    return name


def _ref_fn(ref: TypeRef) -> str:
    return "ref_" + mangle_ref(ref)


def _desc_fn(ref: TypeRef) -> str:
    return "desc_" + mangle_ref(ref)


def _encode_fn(ref: TypeRef) -> str:
    return "encode_" + mangle_ref(ref)


def _adapter_fn(ref: TypeRef) -> str:
    return "adapter_" + mangle_ref(ref)


def _field_desc_expr(field: Field) -> str:
    return (
        f'@core.FieldDesc::new({field.id}, "{field.name}", '
        f"{_ref_fn(field.type)}()).unwrap()"
    )


def _case_payload_expr(case: Case) -> str:
    if case.payload_kind == "unit":
        return "@core.CasePayload::unit()"
    if case.payload_kind == "tuple":
        args = ", ".join(f"{_ref_fn(item)}()" for item in case.items)
        return f"@core.CasePayload::tuple([{args}]).unwrap()"
    fields = ", ".join(
        _field_desc_expr(field) for field in case.fields if field.reflect
    )
    return f"@core.CasePayload::named([{fields}]).unwrap()"


class Generator:
    def __init__(self, schema: SchemaSet):
        self.schema = schema
        self.declarations = schema.declarations
        self.public_instances = schema.public_instances()
        self.source_instances = schema.closed_instances()
        self.root_refs = tuple(dict.fromkeys(schema.root_refs()))
        self.refs = self._collect_public_refs()
        self._validate_names()
        canonical = json.dumps(
            schema.normalized(),
            ensure_ascii=False,
            sort_keys=True,
            separators=(",", ":"),
        )
        self.schema_digest = hashlib.sha256(canonical.encode("utf-8")).hexdigest()

    def _collect_public_refs(self) -> set[TypeRef]:
        refs: set[TypeRef] = set()

        def add(ref: TypeRef) -> None:
            if ref in refs:
                return
            refs.add(ref)
            for arg in ref.args:
                add(arg)

        for ref in self.root_refs:
            add(ref)
        for instance in self.public_instances.values():
            for field in instance.fields:
                if field.reflect:
                    add(field.type)
            for case in instance.cases:
                if case.reflect:
                    for item in case.items:
                        add(item)
                    for field in case.fields:
                        if field.reflect:
                            add(field.type)
        return refs

    def _validate_names(self) -> None:
        names: dict[str, Any] = {}
        for key, declaration in self.declarations.items():
            if declaration.key.name in RESERVED_TYPE_NAMES:
                raise self.schema.declaration_error(
                    key,
                    "InvalidSchema",
                    f"declaration name {declaration.key.name!r} is reserved",
                )
            if declaration.key.name in names:
                raise self.schema.declaration_error(
                    key,
                    "DescriptorConflict",
                    f"source type name collision for {declaration.key.name!r}",
                )
            names[declaration.key.name] = key
            for parameter in declaration.parameters:
                if parameter in RESERVED_TYPE_NAMES:
                    raise self.schema.declaration_error(
                        key,
                        "InvalidSchema",
                        f"type parameter {parameter!r} is reserved",
                    )
        for declaration in self.declarations.values():
            if declaration.kind != "enum":
                continue
            repr_name = declaration.key.name + "Repr"
            if repr_name in names or repr_name in RESERVED_TYPE_NAMES:
                raise self.schema.declaration_error(
                    declaration.key,
                    "InvalidSchema",
                    f"generated enum representation name {repr_name!r} collides",
                )

    def _header(self) -> str:
        return (
            "// Generated by moonreflect-gen M4 checkpoint. DO NOT EDIT.\n"
            "// format_version: 1\n"
            f"// schema_digest: {self.schema_digest}\n\n"
        )

    def _case_source_types(self, case: Case) -> list[str]:
        if case.payload_kind == "unit":
            return []
        if case.payload_kind == "tuple":
            return [source_type_expr(item) for item in case.items]
        return [source_type_expr(field.type) for field in case.fields]

    def _case_arguments(self, case: Case) -> list[tuple[str, str]]:
        if case.payload_kind == "unit":
            return []
        if case.payload_kind == "tuple":
            return [
                (f"item_{index}", source_type_expr(item))
                for index, item in enumerate(case.items)
            ]
        return [
            (field.name, source_type_expr(field.type)) for field in case.fields
        ]

    def _source_declaration(self, declaration: Declaration) -> str:
        params = _type_params(declaration)
        if declaration.kind == "struct":
            fields = "".join(
                f"  priv {field.name} : {source_type_expr(field.type)}\n"
                for field in declaration.fields
            )
            body = f"pub struct {declaration.key.name}{params} {{\n{fields}}}\n"
            arguments = ", ".join(
                f"{field.name} : {source_type_expr(field.type)}"
                for field in declaration.fields
            )
            values = ", ".join(field.name for field in declaration.fields)
            literal = (
                f"{declaration.key.name}::{{ {values}, }}"
                if values
                else f"{declaration.key.name}::{{ }}"
            )
            return (
                body
                + "\n"
                + f"pub fn{params} {declaration.key.name}::new({arguments}) "
                + f"-> {declaration.key.name}{params} {{\n"
                + f"  {literal}\n"
                + "}\n"
            )
        repr_name = declaration.key.name + "Repr"
        repr_variants = "".join(
            f"  {case.name}"
            + (
                ""
                if not self._case_source_types(case)
                else "(" + ", ".join(self._case_source_types(case)) + ")"
            )
            + "\n"
            for case in declaration.cases
        )
        wrapper = (
            f"priv enum {repr_name}{params} {{\n{repr_variants}}}\n\n"
            + f"pub struct {declaration.key.name}{params} {{\n"
            + f"  priv repr : {repr_name}{params}\n"
            + "}\n"
        )
        factories: list[str] = []
        for case in declaration.cases:
            arguments = self._case_arguments(case)
            values = ", ".join(name for name, _ in arguments)
            payload = (
                f"{repr_name}::{case.name}({values})"
                if values
                else f"{repr_name}::{case.name}"
            )
            factories.append(
                f"pub fn{params} {declaration.key.name}::new_{case.name}"
                f"({', '.join(f'{name} : {type_name}' for name, type_name in arguments)}) "
                f"-> {declaration.key.name}{params} {{\n"
                f"  {declaration.key.name}::{{ repr: {payload}, }}\n"
                "}\n"
            )
        return wrapper + "\n" + "\n".join(factories)

    def _source_types(self) -> str:
        blocks = [
            self._source_declaration(declaration)
            for declaration in sorted(
                self.declarations.values(),
                key=lambda item: item.key,
            )
        ]
        return self._header() + "\n".join(blocks)

    def _ref_functions(self) -> str:
        blocks: list[str] = []
        for ref in sorted(self.refs, key=_ref_sort_key):
            args = ", ".join(f"{_ref_fn(arg)}()" for arg in ref.args)
            if ref.form == "builtin":
                expression = (
                    f"@core.TypeRef::builtin(@core.BuiltinTag::{ref.tag}, "
                    f"[{args}]).unwrap()"
                )
            else:
                assert ref.key is not None
                expression = (
                    f'@core.TypeRef::named(@core.TypeKey::new('
                    f'"{ref.key.namespace}", "{ref.key.name}", '
                    f"{ref.key.schema_version}).unwrap(), [{args}]).unwrap()"
                )
            blocks.append(
                f"///|\nfn {_ref_fn(ref)}() -> @core.TypeRef {{\n"
                f"  {expression}\n"
                "}\n"
            )
        return "\n".join(blocks)

    def _descriptor_functions(self) -> str:
        blocks: list[str] = []
        for ref in sorted(self.public_instances, key=_ref_sort_key):
            instance = self.public_instances[ref]
            declaration = instance.declaration
            arity = len(declaration.parameters)
            if declaration.kind == "struct":
                fields = ", ".join(
                    _field_desc_expr(field)
                    for field in instance.fields
                    if field.reflect
                )
                expression = (
                    f"@core.TypeDesc::structure({_ref_fn(ref)}(), {arity}, "
                    f"[{fields}]).unwrap()"
                )
            else:
                cases = ", ".join(
                    f"@core.CaseDesc::new({case.id}, \"{case.name}\", "
                    f"{_case_payload_expr(case)}).unwrap()"
                    for case in instance.cases
                    if case.reflect
                )
                expression = (
                    f"@core.TypeDesc::enumeration({_ref_fn(ref)}(), {arity}, "
                    f"[{cases}]).unwrap()"
                )
            blocks.append(
                f"///|\nfn {_desc_fn(ref)}() -> @core.TypeDesc {{\n"
                f"  {expression}\n"
                "}\n"
            )
        return "\n".join(blocks)

    def _encode_builtin(self, ref: TypeRef) -> str:
        assert ref.form == "builtin"
        tag = ref.tag
        if tag == "Unit":
            body = "  ignore(value)\n  ctx.unit()"
            value_name = "value"
        elif tag == "Bool":
            body = "  ctx.bool(value)"
            value_name = "value"
        elif tag == "Int":
            body = "  ctx.int(value)"
            value_name = "value"
        elif tag == "Int64":
            body = "  ctx.int64(value)"
            value_name = "value"
        elif tag == "Double":
            body = "  ctx.double(value)"
            value_name = "value"
        elif tag == "String":
            body = "  ctx.string(value)"
            value_name = "value"
        elif tag == "Array":
            item = ref.args[0]
            body = (
                "  match ctx.check_children(value.length()) {\n"
                "    Err(error) => return Err(error)\n"
                "    Ok(_) => ()\n"
                "  }\n"
                "  let items : Array[@core.Value] = []\n"
                "  for i, item in value {\n"
                "    let child_ctx = match ctx.descend(@core.PathSegment::Index(i)) {\n"
                "      Ok(value) => value\n"
                "      Err(error) => return Err(error)\n"
                "    }\n"
                f"    let encoded = match {_encode_fn(item)}(item, child_ctx) {{\n"
                "      Ok(value) => value\n"
                "      Err(error) => return Err(error)\n"
                "    }\n"
                "    items.push(encoded)\n"
                "  }\n"
                f"  ctx.array({_ref_fn(ref)}(), items)"
            )
            value_name = "value"
        elif tag == "Option":
            item = ref.args[0]
            body = (
                "  match value {\n"
                f"    None => ctx.none({_ref_fn(ref)}())\n"
                "    Some(item) => {\n"
                "      let child_ctx = match ctx.descend(@core.PathSegment::Index(0)) {\n"
                "        Ok(value) => value\n"
                "        Err(error) => return Err(error)\n"
                "      }\n"
                f"      let encoded = match {_encode_fn(item)}(item, child_ctx) {{\n"
                "        Ok(value) => value\n"
                "        Err(error) => return Err(error)\n"
                "      }\n"
                f"      ctx.some({_ref_fn(ref)}(), encoded)\n"
                "    }\n"
                "  }"
            )
            value_name = "value"
        elif tag == "Result":
            ok_item, err_item = ref.args
            body = (
                "  match value {\n"
                "    Ok(item) => {\n"
                "      let child_ctx = match ctx.descend(@core.PathSegment::Index(0)) {\n"
                "        Ok(value) => value\n"
                "        Err(error) => return Err(error)\n"
                "      }\n"
                f"      let encoded = match {_encode_fn(ok_item)}(item, child_ctx) {{\n"
                "        Ok(value) => value\n"
                "        Err(error) => return Err(error)\n"
                "      }\n"
                f"      ctx.ok({_ref_fn(ref)}(), encoded)\n"
                "    }\n"
                "    Err(item) => {\n"
                "      let child_ctx = match ctx.descend(@core.PathSegment::Index(0)) {\n"
                "        Ok(value) => value\n"
                "        Err(error) => return Err(error)\n"
                "      }\n"
                f"      let encoded = match {_encode_fn(err_item)}(item, child_ctx) {{\n"
                "        Ok(value) => value\n"
                "        Err(error) => return Err(error)\n"
                "      }\n"
                f"      ctx.err({_ref_fn(ref)}(), encoded)\n"
                "    }\n"
                "  }"
            )
            value_name = "value"
        else:
            raise _error("UnsupportedType", "", f"unsupported builtin tag {tag!r}")
        return (
            f"///|\nfn {_encode_fn(ref)}(value : {source_type_ref(ref)}, "
            "ctx : @access.SnapshotSession) "
            "-> Result[@core.Value, @core.ReflectError] {\n"
            f"{body}\n"
            "}\n"
        )

    def _encode_struct(self, ref: TypeRef, instance: Instance) -> str:
        child_count = sum(field.reflect for field in instance.fields)
        lines = [
            f"///|\nfn {_encode_fn(ref)}(value : {source_type_ref(ref)}, "
            "ctx : @access.SnapshotSession) "
            "-> Result[@core.Value, @core.ReflectError] {",
            f"  match ctx.check_children({child_count}) {{",
            "    Err(error) => return Err(error)",
            "    Ok(_) => ()",
            "  }",
        ]
        for field in instance.fields:
            if not field.reflect:
                lines.append(f"  ignore(value.{field.name})")
        for field in instance.fields:
            if not field.reflect:
                continue
            lines.extend(
                [
                    f"  let field_ctx_{field.id} = match "
                    f"ctx.descend(@core.PathSegment::Field({field.id})) {{",
                    "    Ok(value) => value",
                    "    Err(error) => return Err(error)",
                    "  }",
                    f"  let field_{field.id} = match "
                    f"{_encode_fn(field.type)}(value.{field.name}, "
                    f"field_ctx_{field.id}) {{",
                    "    Ok(value) => value",
                    "    Err(error) => return Err(error)",
                    "  }",
                ]
            )
        fields = ", ".join(
            f"({field.id}, field_{field.id})"
            for field in instance.fields
            if field.reflect
        )
        lines.append(f"  ctx.structure({_desc_fn(ref)}(), [{fields}])")
        lines.append("}")
        return "\n".join(lines) + "\n"

    def _case_pattern(self, case: Case, hidden: bool) -> tuple[str, list[str]]:
        if case.payload_kind == "unit":
            return case.name, []
        count = len(case.items) if case.payload_kind == "tuple" else len(case.fields)
        names = ["_" for _ in range(count)] if hidden else [
            f"v{index}" for index in range(count)
        ]
        return f"{case.name}({', '.join(names)})", names

    def _encode_enum(self, ref: TypeRef, instance: Instance) -> str:
        repr_name = instance.declaration.key.name + "Repr"
        lines = [
            f"///|\nfn {_encode_fn(ref)}(value : {source_type_ref(ref)}, "
            "ctx : @access.SnapshotSession) "
            "-> Result[@core.Value, @core.ReflectError] {",
            "  match value.repr {",
        ]
        for case in instance.cases:
            if not case.reflect:
                pattern, names = self._case_pattern(case, hidden=False)
                lines.append(f"    {repr_name}::{pattern} => {{")
                for name in names:
                    lines.append(f"      ignore({name})")
                lines.append("      ctx.projection_unavailable()")
                lines.append("    }")
                continue
            pattern, names = self._case_pattern(case, hidden=False)
            lines.append(f"    {repr_name}::{pattern} => {{")
            child_count = (
                len(case.items)
                if case.payload_kind == "tuple"
                else sum(field.reflect for field in case.fields)
            )
            lines.extend([
                f"      match ctx.check_children({child_count}) {{",
                "        Err(error) => return Err(error)",
                "        Ok(_) => ()",
                "      }",
            ])
            if case.payload_kind == "unit":
                lines.append(f"      ctx.enum_unit({_desc_fn(ref)}(), {case.id})")
            elif case.payload_kind == "tuple":
                for index, item in enumerate(case.items):
                    lines.extend(
                        [
                            f"      let child_ctx_{index} = match "
                            f"ctx.case({case.id}).descend("
                            f"@core.PathSegment::Index({index})) {{",
                            "        Ok(value) => value",
                            "        Err(error) => return Err(error)",
                            "      }",
                            f"      let child_{index} = match "
                            f"{_encode_fn(item)}({names[index]}, "
                            f"child_ctx_{index}) {{",
                            "        Ok(value) => value",
                            "        Err(error) => return Err(error)",
                            "      }",
                        ]
                    )
                children = ", ".join(
                    f"child_{index}" for index in range(len(case.items))
                )
                lines.append(
                    f"      ctx.enum_tuple({_desc_fn(ref)}(), {case.id}, "
                    f"[{children}])"
                )
            else:
                reflected: list[Field] = []
                for index, field in enumerate(case.fields):
                    if not field.reflect:
                        lines.append(f"      ignore({names[index]})")
                        continue
                    reflected.append(field)
                    lines.extend(
                        [
                            f"      let child_ctx_{index} = match "
                            f"ctx.case({case.id}).descend("
                            f"@core.PathSegment::Field({field.id})) {{",
                            "        Ok(value) => value",
                            "        Err(error) => return Err(error)",
                            "      }",
                            f"      let child_{index} = match "
                            f"{_encode_fn(field.type)}({names[index]}, "
                            f"child_ctx_{index}) {{",
                            "        Ok(value) => value",
                            "        Err(error) => return Err(error)",
                            "      }",
                        ]
                    )
                fields = ", ".join(
                    f"({field.id}, child_{index})"
                    for index, field in enumerate(case.fields)
                    if field.reflect
                )
                lines.append(
                    f"      ctx.enum_named({_desc_fn(ref)}(), {case.id}, "
                    f"[{fields}])"
                )
            lines.append("    }")
        lines.extend(["  }", "}"])
        return "\n".join(lines) + "\n"

    def _encode_functions(self) -> str:
        blocks: list[str] = []
        for ref in sorted(self.refs, key=_ref_sort_key):
            if ref.form == "builtin":
                blocks.append(self._encode_builtin(ref))
                continue
            instance = self.public_instances.get(ref)
            if instance is None:
                raise _error(
                    "UnresolvedType",
                    "",
                    f"public reference {ref} is not a closed instance",
                )
            if instance.declaration.kind == "struct":
                blocks.append(self._encode_struct(ref, instance))
            else:
                blocks.append(self._encode_enum(ref, instance))
        return "\n".join(blocks)

    def _adapter_functions(self) -> str:
        blocks: list[str] = []
        for ref in sorted(self.root_refs, key=_ref_sort_key):
            blocks.append(
                f"///|\npub fn {_adapter_fn(ref)}() "
                f"-> @access.Adapter[{source_type_ref(ref)}] {{\n"
                f"  @access.Adapter::new({_ref_fn(ref)}(), {_encode_fn(ref)})\n"
                "}\n"
            )
        return "\n".join(blocks)

    def _register_function(self) -> str:
        descriptors = ", ".join(
            f"{_desc_fn(ref)}()"
            for ref in sorted(self.public_instances, key=_ref_sort_key)
        )
        return (
            "///|\n"
            "pub fn register(builder : @registry.RegistryBuilder) "
            "-> Result[Unit, @core.ReflectError] {\n"
            f"  builder.add_batch([{descriptors}])\n"
            "}\n"
        )

    def _reflect_source(self) -> str:
        blocks = [
            self._ref_functions(),
            self._descriptor_functions(),
            self._encode_functions(),
            self._adapter_functions(),
            self._register_function(),
        ]
        return self._header() + "\n".join(blocks)

    def files(self) -> dict[str, str]:
        manifest_files = sorted([MOON_PKG_NAME, REFLECT_FILE, TYPES_FILE])
        manifest = {
            "generator": GENERATOR_NAME,
            "version": GENERATOR_VERSION,
            "format_version": 1,
            "schema_digest": self.schema_digest,
            "files": manifest_files,
        }
        return {
            MOON_PKG_NAME: (
                "import {\n"
                '  "moonreflect/moonreflect/core",\n'
                '  "moonreflect/moonreflect/registry",\n'
                '  "moonreflect/moonreflect/access",\n'
                "}\n"
            ),
            TYPES_FILE: self._source_types(),
            REFLECT_FILE: self._reflect_source(),
            MANIFEST_NAME: json.dumps(
                manifest,
                ensure_ascii=False,
                indent=2,
                sort_keys=True,
            )
            + "\n",
        }


def _atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        "w",
        encoding="utf-8",
        dir=path.parent,
        delete=False,
    ) as handle:
        handle.write(text)
        temporary = Path(handle.name)
    os.replace(temporary, path)


def _output_directory(out_dir: Path) -> None:
    if out_dir.is_symlink():
        raise GenerationError(
            f"refusing symlink output directory {diagnostic_source(out_dir)}"
        )
    if out_dir.exists() and not out_dir.is_dir():
        raise GenerationError(
            f"output path is not a directory: {diagnostic_source(out_dir)}"
        )


def _output_file(path: Path) -> None:
    if path.is_symlink():
        raise GenerationError(
            f"refusing symlink output file {path.name}"
        )
    if path.exists() and not path.is_file():
        raise GenerationError(f"output file is not a regular file: {path.name}")


def _manifest_files(out_dir: Path) -> set[str]:
    """Validate ownership before looking up any path supplied by a manifest."""
    manifest_path = out_dir / MANIFEST_NAME
    _output_file(manifest_path)
    if not manifest_path.exists():
        return set()
    try:
        manifest = json.loads(manifest_path.read_bytes())
    except (OSError, ValueError, UnicodeError) as exc:
        raise GenerationError("invalid output manifest JSON") from exc
    if not isinstance(manifest, dict) or not isinstance(manifest.get("files"), list):
        raise GenerationError("output manifest must contain a files array")
    names: set[str] = set()
    for name in manifest["files"]:
        if (
            not isinstance(name, str)
            or not re.fullmatch(r"[A-Za-z0-9_.-]+", name)
            or name in (".", "..", MANIFEST_NAME)
            or name in names
        ):
            raise GenerationError("output manifest has an invalid owned file name")
        names.add(name)
    for name in names:
        _output_file(out_dir / name)
    return names


def write_output(out_dir: Path, files: dict[str, str]) -> None:
    _output_directory(out_dir)
    for name in files:
        _output_file(out_dir / name)
    old_manifest_files = _manifest_files(out_dir)
    out_dir.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(
        tempfile.mkdtemp(
            prefix=".moonreflect-staging-",
            dir=out_dir.parent,
        )
    )
    backup: Path | None = None
    try:
        if out_dir.exists():
            for entry in out_dir.iterdir():
                if entry.name == MANIFEST_NAME:
                    continue
                if entry.name == MOON_PKG_NAME:
                    continue
                if entry.name in old_manifest_files:
                    continue
                destination = staging / entry.name
                if entry.is_symlink():
                    destination.symlink_to(os.readlink(entry))
                elif entry.is_dir():
                    shutil.copytree(entry, destination, symlinks=True)
                else:
                    shutil.copy2(entry, destination, follow_symlinks=False)
        for name in sorted(files):
            if name == MANIFEST_NAME:
                continue
            (staging / name).write_text(files[name], encoding="utf-8")
        (staging / MANIFEST_NAME).write_text(
            files[MANIFEST_NAME],
            encoding="utf-8",
        )
        if out_dir.exists():
            backup = out_dir.parent / (
                ".moonreflect-backup-" + uuid.uuid4().hex
            )
            os.replace(out_dir, backup)
            try:
                os.replace(staging, out_dir)
            except Exception:
                try:
                    os.replace(backup, out_dir)
                except Exception as error:
                    raise GenerationError(
                        "output replacement and rollback failed; original files "
                        f"preserved at {diagnostic_source(backup)}"
                    ) from error
                backup = None
                raise
            shutil.rmtree(backup)
            backup = None
        else:
            os.replace(staging, out_dir)
    finally:
        if staging.exists():
            shutil.rmtree(staging, ignore_errors=True)


def check_output(out_dir: Path, files: dict[str, str]) -> list[str]:
    _output_directory(out_dir)
    owned_files = _manifest_files(out_dir)
    drift: set[str] = set()
    for name, expected in files.items():
        path = out_dir / name
        _output_file(path)
        if not path.exists():
            drift.add(name)
            continue
        if path.read_bytes() != expected.encode("utf-8"):
            drift.add(name)
    drift.update(name for name in owned_files if name not in files)
    return sorted(drift)


def _moon_binary() -> str:
    toolchain = os.environ.get("MOONREFLECT_TOOLCHAIN_BIN")
    if toolchain:
        candidate = Path(toolchain) / "moon"
        if candidate.exists():
            return str(candidate)
    found = shutil.which("moon")
    if found is None:
        raise GenerationError(
            "moon formatter not found; set MOONREFLECT_TOOLCHAIN_BIN or PATH"
        )
    return found


def format_generated(files: dict[str, str]) -> dict[str, str]:
    """Format generated .mbt files with the active locked MoonBit formatter."""
    with tempfile.TemporaryDirectory(prefix="moonreflect-format-") as temporary:
        root = Path(temporary)
        (root / "moon.mod").write_text(
            'name = "moonreflect/format"\n\nversion = "0.1.0"\n',
            encoding="utf-8",
        )
        package = root / "generated"
        package.mkdir()
        for name, text in files.items():
            (package / name).write_text(text, encoding="utf-8")
        completed = subprocess.run(
            [_moon_binary(), "fmt", "generated"],
            cwd=root,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        if completed.returncode != 0:
            raise GenerationError(
                "moon fmt failed: " + completed.stdout.strip()
            )
        formatted = dict(files)
        for name in (TYPES_FILE, REFLECT_FILE):
            formatted[name] = (package / name).read_text(encoding="utf-8")
        return formatted
