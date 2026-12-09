"""Strict parser, validator and normalized IR builder for moonreflect schemas."""

from __future__ import annotations

from dataclasses import dataclass
import json
from pathlib import Path
import re
from typing import Any, Iterable


MAX_INPUT_BYTES = 8 * 1024 * 1024
MAX_DECLARATIONS = 10000
MAX_INSTANCES = 10000
MAX_TYPE_DEPTH = 64
MAX_SCHEMA_VERSION = 2147483647

BUILTIN_ARITY = {
    "Unit": 0,
    "Bool": 0,
    "Int": 0,
    "Int64": 0,
    "Double": 0,
    "String": 0,
    "Array": 1,
    "Option": 1,
    "Result": 2,
}
BUILTIN_ORDER = {tag: index for index, tag in enumerate(BUILTIN_ARITY)}

NAMESPACE_RE = re.compile(r"[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*\Z")
DECLARATION_NAME_RE = re.compile(r"[A-Z][A-Za-z0-9_]*\Z")
FIELD_NAME_RE = re.compile(r"[a-z][A-Za-z0-9_]*\Z")

# Conservative MoonBit keyword set. Generated field names must not collide.
MOONBIT_KEYWORDS = {
    "as",
    "async",
    "bench",
    "break",
    "catch",
    "const",
    "continue",
    "derive",
    "else",
    "enum",
    "extern",
    "false",
    "fn",
    "for",
    "guard",
    "if",
    "impl",
    "import",
    "in",
    "init",
    "is",
    "let",
    "main",
    "match",
    "mut",
    "open",
    "package",
    "priv",
    "pub",
    "raise",
    "return",
    "self",
    "Self",
    "struct",
    "suberror",
    "test",
    "trait",
    "true",
    "try",
    "type",
    "typealias",
    "while",
    "with",
}


class SchemaError(Exception):
    """A structured schema validation failure."""

    def __init__(
        self,
        code: str,
        path: str,
        message: str,
        source: str | None = None,
    ):
        self.code = code
        self.path = path
        self.message = message
        self.source = source
        location = f"{source}: {path}" if source and path else source or path or "<root>"
        super().__init__(f"{code} at {location}: {message}")


def diagnostic_source(path: Path) -> str:
    """Name an input relative to the invocation directory without host paths."""
    try:
        return path.resolve().relative_to(Path.cwd().resolve()).as_posix()
    except ValueError:
        return path.name


@dataclass(frozen=True)
class SourceLocation:
    source: str
    path: str

    def error(self, error: SchemaError) -> SchemaError:
        return SchemaError(error.code, error.path, error.message, source=self.source)


@dataclass(frozen=True, order=True)
class TypeKey:
    namespace: str
    name: str
    schema_version: int


@dataclass(frozen=True)
class TypeExpr:
    form: str
    tag: str = ""
    key: TypeKey | None = None
    parameter: str = ""
    args: tuple["TypeExpr", ...] = ()


@dataclass(frozen=True)
class Field:
    id: int
    name: str
    type: TypeExpr
    reflect: bool


@dataclass(frozen=True)
class Case:
    id: int
    name: str
    payload_kind: str
    items: tuple[TypeExpr, ...] = ()
    fields: tuple[Field, ...] = ()
    reflect: bool = False


@dataclass(frozen=True)
class Declaration:
    key: TypeKey
    parameters: tuple[str, ...]
    kind: str
    fields: tuple[Field, ...] = ()
    cases: tuple[Case, ...] = ()


@dataclass(frozen=True, order=True)
class TypeRef:
    form: str
    tag: str = ""
    key: TypeKey | None = None
    args: tuple["TypeRef", ...] = ()


@dataclass(frozen=True)
class ParsedSchema:
    source: str
    namespace: str
    declarations: tuple[Declaration, ...]
    roots: tuple[TypeExpr, ...]


@dataclass(frozen=True)
class Instance:
    ref: TypeRef
    declaration: Declaration
    fields: tuple[Field, ...]
    cases: tuple[Case, ...]


def _error(code: str, path: str, message: str) -> SchemaError:
    return SchemaError(code, path, message)


def _object_pairs(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {}
    for key, value in pairs:
        if key in result:
            raise _error("InvalidSchema", "", f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def _reject_constant(value: str) -> None:
    raise _error("InvalidSchema", "", f"unsupported JSON constant {value!r}")


def _load_json(path: Path) -> Any:
    source = diagnostic_source(path)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise SchemaError(
            "InvalidSchema", "", f"cannot read input: {exc.strerror}", source=source
        ) from exc
    except UnicodeDecodeError as exc:
        raise SchemaError(
            "InvalidSchema", "", "input is not UTF-8", source=source
        ) from exc
    try:
        return json.loads(
            text,
            object_pairs_hook=_object_pairs,
            parse_constant=_reject_constant,
        )
    except json.JSONDecodeError as exc:
        raise SchemaError(
            "InvalidSchema",
            "",
            f"line {exc.lineno}, column {exc.colno}: {exc.msg}",
            source=source,
        ) from exc
    except RecursionError as exc:
        raise SchemaError(
            "LimitExceeded", "", "JSON nesting exceeds the parser budget", source=source
        ) from exc
    except ValueError as exc:
        raise SchemaError(
            "InvalidSchema", "", "invalid JSON number", source=source
        ) from exc
    except SchemaError as exc:
        raise SourceLocation(source, "").error(exc) from exc


def _expect_object(
    value: Any,
    path: str,
    required: Iterable[str],
    optional: Iterable[str] = (),
) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise _error("InvalidSchema", path, "expected a JSON object")
    keys = set(value)
    required_set = set(required)
    allowed = required_set | set(optional)
    missing = sorted(required_set - keys)
    unknown = sorted(keys - allowed)
    if missing:
        raise _error("InvalidSchema", path, f"missing keys: {', '.join(missing)}")
    if unknown:
        raise _error("InvalidSchema", path, f"unknown keys: {', '.join(unknown)}")
    return value


def _expect_list(value: Any, path: str) -> list[Any]:
    if not isinstance(value, list):
        raise _error("InvalidSchema", path, "expected a JSON array")
    return value


def _expect_string(value: Any, path: str) -> str:
    if not isinstance(value, str):
        raise _error("InvalidSchema", path, "expected a string")
    return value


def _expect_bool(value: Any, path: str) -> bool:
    if not isinstance(value, bool):
        raise _error("InvalidSchema", path, "expected a boolean")
    return value


def _expect_int(value: Any, path: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise _error("InvalidSchema", path, "expected an integer")
    if value < 1 or value > MAX_SCHEMA_VERSION:
        raise _error("InvalidSchema", path, "integer is outside 1..2147483647")
    return value


def _validate_namespace(value: str, path: str) -> str:
    if not NAMESPACE_RE.fullmatch(value):
        raise _error("InvalidTypeKey", path, f"invalid namespace {value!r}")
    return value


def _key_label(key: TypeKey) -> str:
    return f"{key.namespace}/{key.name}@{key.schema_version}"


def _ref_label(ref: TypeRef) -> str:
    if ref.form == "builtin":
        return f"Builtin({ref.tag})"
    assert ref.key is not None
    if ref.args:
        return f"Named({_key_label(ref.key)}, {len(ref.args)} args)"
    return f"Named({_key_label(ref.key)})"


def _validate_declaration_name(value: str, path: str) -> str:
    if not DECLARATION_NAME_RE.fullmatch(value):
        raise _error("InvalidTypeKey", path, f"invalid declaration name {value!r}")
    if value in MOONBIT_KEYWORDS:
        raise _error("InvalidSchema", path, f"declaration name {value!r} is a MoonBit keyword")
    return value


def _validate_field_name(value: str, path: str) -> str:
    if not FIELD_NAME_RE.fullmatch(value):
        raise _error("InvalidSchema", path, f"invalid field name {value!r}")
    if value in MOONBIT_KEYWORDS:
        raise _error("InvalidSchema", path, f"field name {value!r} is a MoonBit keyword")
    return value


def _parse_type_expr(
    value: Any,
    path: str,
    parameters: tuple[str, ...],
    depth: int,
) -> TypeExpr:
    if depth > MAX_TYPE_DEPTH:
        raise _error("LimitExceeded", path, "type expression depth exceeds 64")
    if not isinstance(value, dict):
        raise _error("InvalidSchema", path, "expected a type expression object")
    forms = [name for name in ("builtin", "named", "param") if name in value]
    if len(forms) != 1:
        raise _error(
            "InvalidSchema",
            path,
            "type expression must contain exactly one of builtin, named, param",
        )
    form = forms[0]
    allowed = {form} if form == "param" else {form, "args"}
    unknown = sorted(set(value) - allowed)
    if unknown:
        raise _error("InvalidSchema", path, f"unknown type keys: {', '.join(unknown)}")
    if form == "param":
        name = _expect_string(value["param"], f"{path}.param")
        if name not in parameters:
            raise _error(
                "InvalidSchema",
                f"{path}.param",
                f"unbound parameter {name!r}",
            )
        return TypeExpr(form="param", parameter=name)
    args = _expect_list(value.get("args", []), f"{path}.args")
    parsed_args = tuple(
        _parse_type_expr(item, f"{path}.args[{index}]", parameters, depth + 1)
        for index, item in enumerate(args)
    )
    if form == "builtin":
        tag = _expect_string(value["builtin"], f"{path}.builtin")
        arity = BUILTIN_ARITY.get(tag)
        if arity is None:
            raise _error(
                "UnsupportedType",
                f"{path}.builtin",
                f"unsupported builtin tag {tag!r}",
            )
        if len(parsed_args) != arity:
            raise _error(
                "InvalidArity",
                f"{path}.args",
                f"{tag} expects {arity} arguments, got {len(parsed_args)}",
            )
        return TypeExpr(form="builtin", tag=tag, args=parsed_args)
    named = _expect_object(
        value["named"],
        f"{path}.named",
        ("namespace", "name", "schema_version"),
    )
    key = TypeKey(
        namespace=_validate_namespace(
            _expect_string(named["namespace"], f"{path}.named.namespace"),
            f"{path}.named.namespace",
        ),
        name=_validate_declaration_name(
            _expect_string(named["name"], f"{path}.named.name"),
            f"{path}.named.name",
        ),
        schema_version=_expect_int(
            named["schema_version"],
            f"{path}.named.schema_version",
        ),
    )
    return TypeExpr(form="named", key=key, args=parsed_args)


def _parse_field(value: Any, path: str, parameters: tuple[str, ...]) -> Field:
    data = _expect_object(value, path, ("id", "name", "type"), ("reflect",))
    return Field(
        id=_expect_int(data["id"], f"{path}.id"),
        name=_validate_field_name(
            _expect_string(data["name"], f"{path}.name"),
            f"{path}.name",
        ),
        type=_parse_type_expr(data["type"], f"{path}.type", parameters, 1),
        reflect=_expect_bool(data["reflect"], f"{path}.reflect")
        if "reflect" in data
        else False,
    )


def _validate_members(
    fields: tuple[Field, ...],
    path: str,
) -> None:
    ids: set[int] = set()
    names: set[str] = set()
    for index, field in enumerate(fields):
        if field.id in ids:
            raise _error(
                "DuplicateMember",
                f"{path}[{index}].id",
                f"duplicate field id {field.id}",
            )
        if field.name in names:
            raise _error(
                "DuplicateMember",
                f"{path}[{index}].name",
                f"duplicate field name {field.name!r}",
            )
        ids.add(field.id)
        names.add(field.name)


def _parse_payload(
    value: Any,
    path: str,
    parameters: tuple[str, ...],
) -> tuple[str, tuple[TypeExpr, ...], tuple[Field, ...]]:
    if not isinstance(value, dict) or "kind" not in value:
        raise _error("InvalidSchema", path, "payload must contain kind")
    kind = _expect_string(value["kind"], f"{path}.kind")
    if kind == "unit":
        _expect_object(value, path, ("kind",))
        return "unit", (), ()
    if kind == "tuple":
        data = _expect_object(value, path, ("kind", "items"))
        items = _expect_list(data["items"], f"{path}.items")
        if not items:
            raise _error("InvalidSchema", f"{path}.items", "tuple payload must not be empty")
        parsed = tuple(
            _parse_type_expr(item, f"{path}.items[{index}]", parameters, 1)
            for index, item in enumerate(items)
        )
        return "tuple", parsed, ()
    if kind == "named":
        data = _expect_object(value, path, ("kind", "fields"))
        raw_fields = _expect_list(data["fields"], f"{path}.fields")
        fields = tuple(
            _parse_field(item, f"{path}.fields[{index}]", parameters)
            for index, item in enumerate(raw_fields)
        )
        _validate_members(fields, f"{path}.fields")
        return "named", (), fields
    raise _error("InvalidSchema", f"{path}.kind", f"unsupported payload kind {kind!r}")


def _parse_case(value: Any, path: str, parameters: tuple[str, ...]) -> Case:
    data = _expect_object(value, path, ("id", "name", "payload"), ("reflect",))
    payload_kind, items, fields = _parse_payload(
        data["payload"],
        f"{path}.payload",
        parameters,
    )
    return Case(
        id=_expect_int(data["id"], f"{path}.id"),
        name=_validate_declaration_name(
            _expect_string(data["name"], f"{path}.name"),
            f"{path}.name",
        ),
        payload_kind=payload_kind,
        items=items,
        fields=fields,
        reflect=_expect_bool(data["reflect"], f"{path}.reflect")
        if "reflect" in data
        else False,
    )


def _parse_declaration(
    value: Any,
    path: str,
    namespace: str,
) -> Declaration:
    if not isinstance(value, dict):
        raise _error("InvalidSchema", path, "declaration must be an object")
    kind = _expect_string(value.get("kind"), f"{path}.kind")
    required = {"name", "schema_version", "parameters", "kind"}
    if kind == "struct":
        required.add("fields")
    elif kind == "enum":
        required.add("cases")
    else:
        raise _error("InvalidSchema", f"{path}.kind", f"unsupported declaration kind {kind!r}")
    data = _expect_object(value, path, required)
    name = _validate_declaration_name(
        _expect_string(data["name"], f"{path}.name"),
        f"{path}.name",
    )
    key = TypeKey(
        namespace=namespace,
        name=name,
        schema_version=_expect_int(data["schema_version"], f"{path}.schema_version"),
    )
    raw_parameters = _expect_list(data["parameters"], f"{path}.parameters")
    parameters: list[str] = []
    for index, item in enumerate(raw_parameters):
        parameter = _validate_declaration_name(
            _expect_string(item, f"{path}.parameters[{index}]"),
            f"{path}.parameters[{index}]",
        )
        if parameter in parameters:
            raise _error(
                "DuplicateMember",
                f"{path}.parameters[{index}]",
                f"duplicate parameter {parameter!r}",
            )
        parameters.append(parameter)
    parameters_tuple = tuple(parameters)
    if kind == "struct":
        raw_fields = _expect_list(data["fields"], f"{path}.fields")
        fields = tuple(
            _parse_field(item, f"{path}.fields[{index}]", parameters_tuple)
            for index, item in enumerate(raw_fields)
        )
        _validate_members(fields, f"{path}.fields")
        return Declaration(
            key=key,
            parameters=parameters_tuple,
            kind=kind,
            fields=fields,
        )
    raw_cases = _expect_list(data["cases"], f"{path}.cases")
    if not raw_cases:
        raise _error("InvalidSchema", f"{path}.cases", "enum must have at least one case")
    cases = tuple(
        _parse_case(item, f"{path}.cases[{index}]", parameters_tuple)
        for index, item in enumerate(raw_cases)
    )
    ids: set[int] = set()
    names: set[str] = set()
    for index, case in enumerate(cases):
        if case.id in ids:
            raise _error(
                "DuplicateMember",
                f"{path}.cases[{index}].id",
                f"duplicate case id {case.id}",
            )
        if case.name in names:
            raise _error(
                "DuplicateMember",
                f"{path}.cases[{index}].name",
                f"duplicate case name {case.name!r}",
            )
        ids.add(case.id)
        names.add(case.name)
    return Declaration(
        key=key,
        parameters=parameters_tuple,
        kind=kind,
        cases=cases,
    )


def parse_schema_file(path: Path) -> ParsedSchema:
    data = _load_json(path)
    source = diagnostic_source(path)

    def error(code: str, schema_path: str, message: str) -> SchemaError:
        return SchemaError(code, schema_path, message, source=source)

    try:
        data = _expect_object(
            data,
            "",
            ("format_version", "namespace", "declarations", "roots"),
        )
    except SchemaError as exc:
        raise SchemaError(exc.code, exc.path, exc.message, source=source) from exc
    format_version = data["format_version"]
    if isinstance(format_version, bool) or not isinstance(format_version, int):
        raise error("InvalidSchema", "format_version", "expected an integer")
    if format_version != 1:
        raise error(
            "InvalidSchema",
            "format_version",
            f"unsupported format version {format_version}",
        )
    try:
        namespace = _validate_namespace(
            _expect_string(data["namespace"], "namespace"),
            "namespace",
        )
        raw_declarations = _expect_list(data["declarations"], "declarations")
    except SchemaError as exc:
        raise SchemaError(exc.code, exc.path, exc.message, source=source) from exc
    if len(raw_declarations) > MAX_DECLARATIONS:
        raise error("LimitExceeded", "declarations", "too many declarations")
    try:
        declarations = tuple(
            _parse_declaration(item, f"declarations[{index}]", namespace)
            for index, item in enumerate(raw_declarations)
        )
        raw_roots = _expect_list(data["roots"], "roots")
        roots = tuple(
            _parse_type_expr(item, f"roots[{index}]", (), 1)
            for index, item in enumerate(raw_roots)
        )
    except SchemaError as exc:
        raise SchemaError(exc.code, exc.path, exc.message, source=source) from exc
    return ParsedSchema(
        source=source,
        namespace=namespace,
        declarations=declarations,
        roots=roots,
    )


def _validate_type_expr_refs(
    expr: TypeExpr,
    parameters: tuple[str, ...],
    declarations: dict[TypeKey, Declaration],
    path: str,
) -> None:
    if expr.form == "param":
        if expr.parameter not in parameters:
            raise _error(
                "InvalidSchema",
                path,
                f"unbound parameter {expr.parameter!r}",
            )
        return
    for index, arg in enumerate(expr.args):
        _validate_type_expr_refs(
            arg,
            parameters,
            declarations,
            f"{path}.args[{index}]",
        )
    if expr.form == "named":
        assert expr.key is not None
        declaration = declarations.get(expr.key)
        if declaration is None:
            raise _error(
                "UnresolvedType",
                path,
                f"unresolved declaration {_key_label(expr.key)}",
            )
        if len(expr.args) != len(declaration.parameters):
            raise _error(
                "InvalidArity",
                path,
                f"{_key_label(expr.key)} expects {len(declaration.parameters)} arguments, "
                f"got {len(expr.args)}",
            )


def _validate_declaration_refs(
    declaration: Declaration,
    declarations: dict[TypeKey, Declaration],
    base: str,
) -> None:
    for index, field in enumerate(declaration.fields):
        _validate_type_expr_refs(
            field.type,
            declaration.parameters,
            declarations,
            f"{base}.fields[{index}].type",
        )
    for case_index, case in enumerate(declaration.cases):
        for index, item in enumerate(case.items):
            _validate_type_expr_refs(
                item,
                declaration.parameters,
                declarations,
                f"{base}.cases[{case_index}].payload.items[{index}]",
            )
        for index, field in enumerate(case.fields):
            _validate_type_expr_refs(
                field.type,
                declaration.parameters,
                declarations,
                f"{base}.cases[{case_index}].payload.fields[{index}].type",
            )


def _resolve_type_expr(
    expr: TypeExpr,
    environment: dict[str, TypeRef],
    declarations: dict[TypeKey, Declaration],
    path: str,
    depth: int,
) -> TypeRef:
    if depth > MAX_TYPE_DEPTH:
        raise _error("LimitExceeded", path, "resolved type depth exceeds 64")
    if expr.form == "param":
        value = environment.get(expr.parameter)
        if value is None:
            raise _error(
                "InvalidSchema",
                path,
                f"unbound parameter {expr.parameter!r}",
            )
        return value
    args = tuple(
        _resolve_type_expr(arg, environment, declarations, f"{path}.args[{index}]", depth + 1)
        for index, arg in enumerate(expr.args)
    )
    if expr.form == "builtin":
        return TypeRef(form="builtin", tag=expr.tag, args=args)
    assert expr.key is not None
    declaration = declarations.get(expr.key)
    if declaration is None:
        raise _error(
            "UnresolvedType",
            path,
            f"unresolved declaration {_key_label(expr.key)}",
        )
    if len(args) != len(declaration.parameters):
        raise _error(
            "InvalidArity",
            path,
            f"{_key_label(expr.key)} expects {len(declaration.parameters)} arguments, "
            f"got {len(args)}",
        )
    return TypeRef(form="named", key=expr.key, args=args)


def _type_ref_depth(ref: TypeRef) -> int:
    if not ref.args:
        return 0
    return 1 + max(_type_ref_depth(arg) for arg in ref.args)


def _ref_sort_key(ref: TypeRef) -> tuple[Any, ...]:
    if ref.form == "builtin":
        return (
            "builtin",
            BUILTIN_ORDER[ref.tag],
            tuple(_ref_sort_key(arg) for arg in ref.args),
        )
    assert ref.key is not None
    return (
        "named",
        ref.key.namespace,
        ref.key.name,
        ref.key.schema_version,
        tuple(_ref_sort_key(arg) for arg in ref.args),
    )


class SchemaSet:
    def __init__(
        self,
        declarations: dict[TypeKey, Declaration],
        roots: tuple[TypeExpr, ...],
        sources: tuple[str, ...],
        declaration_locations: dict[TypeKey, SourceLocation],
        root_locations: tuple[SourceLocation, ...],
    ):
        self.declarations = declarations
        self.roots = roots
        self.sources = sources
        self.declaration_locations = declaration_locations
        self.root_locations = root_locations

    def declaration_error(
        self, key: TypeKey, code: str, message: str
    ) -> SchemaError:
        location = self.declaration_locations[key]
        return SchemaError(code, location.path, message, source=location.source)

    def validate(self) -> None:
        if len(self.declarations) > MAX_DECLARATIONS:
            key = tuple(self.declarations)[MAX_DECLARATIONS]
            raise self.declaration_error(key, "LimitExceeded", "too many declarations")
        if not self.roots:
            raise SchemaError(
                "InvalidSchema", "roots", "at least one root is required",
                source=", ".join(self.sources) or "<inputs>",
            )
        for key, declaration in self.declarations.items():
            location = self.declaration_locations[key]
            try:
                _validate_declaration_refs(declaration, self.declarations, location.path)
            except SchemaError as exc:
                raise location.error(exc) from exc
        for root, location in zip(self.roots, self.root_locations):
            try:
                _validate_type_expr_refs(root, (), self.declarations, location.path)
            except SchemaError as exc:
                raise location.error(exc) from exc

    def root_refs(self) -> tuple[TypeRef, ...]:
        self.validate()
        refs: list[TypeRef] = []
        for root, location in zip(self.roots, self.root_locations):
            try:
                refs.append(_resolve_type_expr(root, {}, self.declarations, location.path, 1))
            except SchemaError as exc:
                raise location.error(exc) from exc
        return tuple(refs)

    def _closed_instances(self, public_only: bool) -> dict[TypeRef, Instance]:
        self.validate()
        instances: dict[TypeRef, Instance] = {}
        queue: list[TypeRef] = []

        def add_ref(ref: TypeRef, location: SourceLocation) -> None:
            path = location.path
            if _type_ref_depth(ref) > MAX_TYPE_DEPTH:
                raise SchemaError(
                    "LimitExceeded", path, "type reference depth exceeds 64",
                    source=location.source,
                )
            if ref.form == "builtin":
                for index, arg in enumerate(ref.args):
                    add_ref(arg, SourceLocation(location.source, f"{path}.args[{index}]"))
                return
            assert ref.key is not None
            declaration = self.declarations.get(ref.key)
            if declaration is None:
                raise SchemaError(
                    "UnresolvedType",
                    path,
                    f"unresolved declaration {_key_label(ref.key)}",
                    source=location.source,
                )
            if len(ref.args) != len(declaration.parameters):
                raise SchemaError(
                    "InvalidArity",
                    path,
                    f"{_key_label(ref.key)} expects {len(declaration.parameters)} arguments, "
                    f"got {len(ref.args)}",
                    source=location.source,
                )
            for index, arg in enumerate(ref.args):
                add_ref(arg, SourceLocation(location.source, f"{path}.args[{index}]"))
            if ref in instances:
                return
            if len(instances) >= MAX_INSTANCES:
                raise SchemaError(
                    "LimitExceeded",
                    path,
                    "closed instance budget exceeded",
                    source=location.source,
                )
            environment = dict(zip(declaration.parameters, ref.args))
            declaration_location = self.declaration_locations[ref.key]
            path = declaration_location.path

            def resolve(expr: TypeExpr, schema_path: str) -> TypeRef:
                try:
                    return _resolve_type_expr(
                        expr, environment, self.declarations, schema_path, 1
                    )
                except SchemaError as exc:
                    raise declaration_location.error(exc) from exc

            fields = tuple(
                Field(
                    id=field.id,
                    name=field.name,
                    type=resolve(
                        field.type,
                        f"{path}.fields[{index}].type",
                    ),
                    reflect=field.reflect,
                )
                for index, field in enumerate(declaration.fields)
            )
            cases = tuple(
                Case(
                    id=case.id,
                    name=case.name,
                    payload_kind=case.payload_kind,
                    items=tuple(
                        resolve(
                            item,
                            f"{path}.cases[{case_index}].payload.items[{index}]",
                        )
                        for index, item in enumerate(case.items)
                    ),
                    fields=tuple(
                        Field(
                            id=field.id,
                            name=field.name,
                            type=resolve(
                                field.type,
                                f"{path}.cases[{case_index}].payload.fields[{index}].type",
                            ),
                            reflect=field.reflect,
                        )
                        for index, field in enumerate(case.fields)
                    ),
                    reflect=case.reflect,
                )
                for case_index, case in enumerate(declaration.cases)
            )
            instances[ref] = Instance(
                ref=ref,
                declaration=declaration,
                fields=fields,
                cases=cases,
            )
            queue.append(ref)

        for ref, location in zip(self.root_refs(), self.root_locations):
            add_ref(ref, location)
        cursor = 0
        while cursor < len(queue):
            ref = queue[cursor]
            cursor += 1
            instance = instances[ref]
            assert ref.key is not None
            location = self.declaration_locations[ref.key]
            for index, field in enumerate(instance.fields):
                if not public_only or field.reflect:
                    add_ref(field.type, SourceLocation(
                        location.source, f"{location.path}.fields[{index}].type"
                    ))
            for case_index, case in enumerate(instance.cases):
                if not public_only or case.reflect:
                    for index, item in enumerate(case.items):
                        add_ref(
                            item,
                            SourceLocation(
                                location.source,
                                f"{location.path}.cases[{case_index}].payload.items[{index}]",
                            ),
                        )
                    for index, field in enumerate(case.fields):
                        if not public_only or field.reflect:
                            add_ref(
                                field.type,
                                SourceLocation(
                                    location.source,
                                    f"{location.path}.cases[{case_index}].payload.fields[{index}].type",
                                ),
                            )
        return instances

    def closed_instances(self) -> dict[TypeRef, Instance]:
        return self._closed_instances(public_only=False)

    def public_instances(self) -> dict[TypeRef, Instance]:
        return self._closed_instances(public_only=True)

    def normalized(self) -> dict[str, Any]:
        instances = self.closed_instances()
        public_instances = self.public_instances()
        root_refs = set(self.root_refs())
        return {
            "format_version": 1,
            "declarations": [
                _declaration_to_json(self.declarations[key])
                for key in sorted(self.declarations)
            ],
            "roots": [
                _type_ref_to_json(ref)
                for ref in sorted(root_refs, key=_ref_sort_key)
            ],
            "instances": [
                _type_ref_to_json(ref)
                for ref in sorted(instances, key=_ref_sort_key)
            ],
            "public_instances": [
                _type_ref_to_json(ref)
                for ref in sorted(public_instances, key=_ref_sort_key)
            ],
        }


def _type_expr_to_json(expr: TypeExpr) -> dict[str, Any]:
    if expr.form == "param":
        return {"param": expr.parameter}
    if expr.form == "builtin":
        result: dict[str, Any] = {"builtin": expr.tag}
    else:
        assert expr.key is not None
        result = {
            "named": {
                "namespace": expr.key.namespace,
                "name": expr.key.name,
                "schema_version": expr.key.schema_version,
            }
        }
    if expr.args:
        result["args"] = [_type_expr_to_json(arg) for arg in expr.args]
    return result


def _type_ref_to_json(ref: TypeRef) -> dict[str, Any]:
    if ref.form == "builtin":
        result: dict[str, Any] = {"builtin": ref.tag}
    else:
        assert ref.key is not None
        result = {
            "named": {
                "namespace": ref.key.namespace,
                "name": ref.key.name,
                "schema_version": ref.key.schema_version,
            }
        }
    if ref.args:
        result["args"] = [_type_ref_to_json(arg) for arg in ref.args]
    return result


def _field_to_json(field: Field) -> dict[str, Any]:
    return {
        "id": field.id,
        "name": field.name,
        "type": _type_expr_to_json(field.type),
        "reflect": field.reflect,
    }


def _case_to_json(case: Case) -> dict[str, Any]:
    if case.payload_kind == "unit":
        payload: dict[str, Any] = {"kind": "unit"}
    elif case.payload_kind == "tuple":
        payload = {
            "kind": "tuple",
            "items": [_type_expr_to_json(item) for item in case.items],
        }
    else:
        payload = {
            "kind": "named",
            "fields": [_field_to_json(field) for field in case.fields],
        }
    return {
        "id": case.id,
        "name": case.name,
        "payload": payload,
        "reflect": case.reflect,
    }


def _declaration_to_json(declaration: Declaration) -> dict[str, Any]:
    result: dict[str, Any] = {
        "namespace": declaration.key.namespace,
        "name": declaration.key.name,
        "schema_version": declaration.key.schema_version,
        "parameters": list(declaration.parameters),
        "kind": declaration.kind,
    }
    if declaration.kind == "struct":
        result["fields"] = [_field_to_json(field) for field in declaration.fields]
    else:
        result["cases"] = [_case_to_json(case) for case in declaration.cases]
    return result


def load_schema_set(paths: Iterable[Path]) -> SchemaSet:
    paths = tuple(paths)
    total_bytes = 0
    parsed: list[ParsedSchema] = []
    for path in paths:
        try:
            total_bytes += path.stat().st_size
        except OSError as exc:
            raise SchemaError(
                "InvalidSchema", "", f"cannot stat input: {exc.strerror}",
                source=diagnostic_source(path),
            ) from exc
        if total_bytes > MAX_INPUT_BYTES:
            raise SchemaError(
                "LimitExceeded", "", "schema input exceeds 8 MiB",
                source=diagnostic_source(path),
            )
        parsed.append(parse_schema_file(path))
    declarations: dict[TypeKey, Declaration] = {}
    declaration_locations: dict[TypeKey, SourceLocation] = {}
    roots: list[TypeExpr] = []
    root_locations: list[SourceLocation] = []
    for schema in parsed:
        for index, declaration in enumerate(schema.declarations):
            location = SourceLocation(schema.source, f"declarations[{index}]")
            if declaration.key in declarations:
                raise SchemaError(
                    "DescriptorConflict",
                    location.path,
                    f"duplicate declaration {declaration.key}",
                    source=location.source,
                )
            declarations[declaration.key] = declaration
            declaration_locations[declaration.key] = location
        roots.extend(schema.roots)
        root_locations.extend(
            SourceLocation(schema.source, f"roots[{index}]")
            for index in range(len(schema.roots))
        )
    sources = tuple(schema.source for schema in parsed)
    result = SchemaSet(
        declarations=declarations,
        roots=tuple(roots),
        sources=sources,
        declaration_locations=declaration_locations,
        root_locations=tuple(root_locations),
    )
    result.validate()
    result.closed_instances()
    return result
