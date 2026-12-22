# onenewcode/moonreflect/read

Atomic metadata registration, typed read-only adapters, budgeted recursive
`Value` sampling, and generic value traversal.

## Key Concepts

- **Typed Adapters (`Adapter[T]`)**: Retains the static MoonBit source type `T`
  alongside its schema `TypeRef` and explicit encoding closure. Respects
  MoonBit package visibility and never performs unchecked casts or layout
  inspection.
- **Registry Lifecycle (`RegistryBuilder`, `Registry`, `GraphLimits`)**: Stages
  complete metadata batches atomically, supports repair after failed staging,
  and freezes the resolved graph for deterministic queries.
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
test "read registry, typed snapshot, and generic walk" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let adapter = @read.Adapter::new(int_type, fn(n : Int32, session) {
    session.int(n)
  })
  let registry = @read.RegistryBuilder::new().freeze().unwrap()
  let value = @read.snapshot(
    adapter,
    42,
    registry,
    @read.SnapshotLimits::default(),
  ).unwrap()
  let mut visited = 0
  let visitor = @read.ValueVisitor::new(
    fn(_v, _t, _path, _depth) {
      visited += 1
      Ok(())
    },
    fn(_v, _t, _path, _depth) { Ok(()) },
  )
  assert_true(
    @read.walk(value, visitor, @read.WalkLimits::default()) == @read.Completed,
  )
  assert_eq(visited, 1)
}
```
