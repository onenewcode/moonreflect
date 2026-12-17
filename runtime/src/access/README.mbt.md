# onenewcode/moonreflect/access

Typed read-only adapters, budgeted recursive `Value` sampling, and generic
value traversal.

## Key Concepts

- **Typed Adapters (`Adapter[T]`)**: Retains the static MoonBit source type `T`
  alongside its schema `TypeRef` and explicit encoding closure. Respects
  MoonBit package visibility and never performs unchecked casts or layout
  inspection.
- **Budgeted Sampling (`snapshot`, `SnapshotSession`, `SnapshotLimits`)**:
  Enforces inclusive limits on depth (`64`, root `0`), total logical nodes
  (`100000`), children per node (`10000`), and UTF-8 string bytes (`1048576`).
  Completed `Value` snapshots retain no source object, closure, or session and
  remain isolated from later mutations to the source or returned collections.
- **Generic Traversal (`walk`, `ValueVisitor`, `WalkLimits`, `WalkOutcome`)**:
  Walks any immutable `Value` tree without knowing the original business type,
  delivering copied paths and distinguishing `Completed`, `VisitorError`, and
  `WalkerError`.

## Quick Start

```mbt check
///|
test "access typed snapshot and generic walk" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let adapter = @access.Adapter::new(int_type, fn(n : Int32, session) {
    session.int(n)
  })
  let registry = @registry.RegistryBuilder::new().freeze().unwrap()
  let value = @access.snapshot(
    adapter,
    42,
    registry,
    @access.SnapshotLimits::default(),
  ).unwrap()
  let mut visited = 0
  let visitor = @access.ValueVisitor::new(
    fn(_v, _t, _path, _depth) {
      visited += 1
      Ok(())
    },
    fn(_v, _t, _path, _depth) { Ok(()) },
  )
  assert_true(
    @access.walk(value, visitor, @access.WalkLimits::default()) ==
    @access.Completed,
  )
  assert_eq(visited, 1)
}
```
