# onenewcode/moonreflect/core

Core reflection identities, immutable metadata descriptors, structured errors,
and recursively isolated read-only `Value` snapshots.

## Key Concepts

- **Schema Identity (`TypeKey`, `TypeRef`, `BuiltinTag`)**: Nominal type keys
  `(namespace, name, schema_version)` and closed type references with recursive
  depth limits. `TypeKey` and `TypeRef` identify schema structure only and never
  authorize an unchecked cast.
- **Immutable Metadata (`TypeDesc`, `FieldDesc`, `CaseDesc`, `CasePayload`)**:
  Validated descriptors for scalars, structs, enums (`Unit` / `Tuple` / `Named`
  payloads), `Array`, `Option`, and `Result`. Internal collections are stored in
  private `ReadOnlyArray` fields; public constructors copy inputs and getters
  return fresh copies.
- **Read-Only Values (`Value`)**: Opaque, recursively isolated value trees with
  exact structural validation, cached depth/node counts, and defensive copies on
  collection queries.
- **Structured Diagnostics (`ReflectError`, `ErrorCode`, `PathSegment`)**:
  Deterministic error categories paired with copied relative value paths.

## Quick Start

```mbt check
///|
test "core identity, descriptor, and value snapshot" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let key = @core.TypeKey::new("example.model", "Point", 1).unwrap()
  let point_type = @core.TypeRef::named(key, []).unwrap()
  let x_field = @core.FieldDesc::new(1, "x", int_type).unwrap()
  let y_field = @core.FieldDesc::new(2, "y", int_type).unwrap()
  let desc = @core.TypeDesc::structure(point_type, 0, [x_field, y_field]).unwrap()
  let value = @core.Value::structure(desc, [
    (1, @core.Value::int(3)),
    (2, @core.Value::int(4)),
  ]).unwrap()
  assert_eq(value.get_field(1).unwrap().as_int(), Ok(3))
  assert_eq(value.get_field(2).unwrap().as_int(), Ok(4))
  assert_eq(value.node_count(), 3)
}
```
