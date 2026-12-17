# onenewcode/moonreflect/registry

Atomic metadata registration, validation, repair, and freezing for `moonreflect`.

## Key Concepts

- **Transactional Staging (`RegistryBuilder`)**: `add_batch` and
  `add_batch_with_roots` stage an entire batch before committing. On failure,
  the builder remains `Open` and unchanged so callers can fix missing or
  conflicting descriptors and retry.
- **Explicit Builtin Roots (`add_batch_with_roots`)**: Registers standalone
  builtin container roots (such as `Array[Int]`, `Option[T]`, `Result[T, E]`)
  atomically alongside named descriptors; the registry synthesizes their
  descriptors on `freeze`.
- **Immutable Query Graph (`Registry`, `GraphLimits`)**: Once `freeze` succeeds,
  the builder transitions permanently to frozen (further operations return
  `RegistryFrozen`), and the resulting `Registry` supports deterministic
  `lookup` and ordered `descriptors()` queries within configured node/edge
  limits.

## Quick Start

```mbt check
///|
test "registry atomic batch and freeze" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let list_type = @core.TypeRef::builtin(@core.Array, [int_type]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch_with_roots([], [list_type]).unwrap()
  let registry = builder.freeze().unwrap()
  assert_true(registry.lookup(list_type).unwrap().type_ref() == list_type)
  assert_eq(registry.descriptors().length(), 7)
}
```
