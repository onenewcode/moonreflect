# onenewcode/moonreflect/mutation

Owner-authorized, isolated batch rebuilding of typed business values.

## Key Concepts

- **Capability-Gated Rebuilding (`Rebuilder[T, E]`, `WriteGrant[T]`)**: A
  business package constructs a paired `Rebuilder` and `WriteGrant` using its
  public `Adapter[T]`, path authorization policy, full deep-copy callback
  (including private descendants), typed edit applicator, and invariant
  validator. Grants are capability-bound to the specific rebuilder instance.
- **Disjoint Edits & Atomicity (`Edit`, `rebuild`, `RebuildLimits`)**:
  `rebuild` validates limits, capability, path authorization/overlap, source
  projection, and replacement values before performing full deep copy, edit
  application, candidate verification, and domain validation. On success, it
  returns a fresh isolated `T`; on failure, no partial candidate escapes.
- **Structured Failures (`MutationFailure`, `WriteError`, `WriteCode`)**:
  Separates framework adaptation/authorization/budget errors (`Adapt`) from
  typed business rejections (`Business(E, path)`).

## Quick Start

```mbt check
///|
test "mutation authorized rebuild of an isolated value" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let key = @core.TypeKey::new("example.mut", "Counter", 1).unwrap()
  let counter_type = @core.TypeRef::named(key, []).unwrap()
  let field = @core.FieldDesc::new(1, "value", int_type).unwrap()
  let desc = @core.TypeDesc::structure(counter_type, 0, [field]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([desc]).unwrap()
  let registry = builder.freeze().unwrap()
  let adapter = @access.Adapter::new(counter_type, fn(c : Array[Int32], s) {
    let f = match s.descend(@core.Field(1)) {
      Ok(child) => child
      Err(err) => return Err(err)
    }
    let v = match f.int(c[0]) {
      Ok(val) => val
      Err(err) => return Err(err)
    }
    s.structure(desc, [(1, v)])
  })
  let (rebuilder, grant) = @mutation.Rebuilder::new(
    adapter,
    fn(path, _whole) { path == [@core.Field(1)] },
    fn(src, ctx) {
      match ctx.descend(Some(@core.Field(1))) {
        Ok(_) => Ok([src[0]])
        Err(err) => Err(err)
      }
    },
    fn(cand, edit) {
      match edit.replacement().as_int() {
        Ok(next) => {
          cand[0] = next
          Ok(cand)
        }
        Err(_) => Err(@mutation.Unsupported)
      }
    },
    fn(
      cand : Array[Int32],
    ) -> Result[Unit, (String, Array[@core.PathSegment])] {
      if cand[0] >= 0 {
        Ok(())
      } else {
        Err(("negative", [@core.Field(1)]))
      }
    },
  )
  let original = [10]
  let edit = @mutation.Edit::replace([@core.Field(1)], @core.Value::int(25)).unwrap()
  let updated = @mutation.rebuild(
    rebuilder,
    original,
    grant,
    [edit],
    registry,
    @mutation.RebuildLimits::default(),
  ).unwrap()
  assert_eq(original[0], 10)
  assert_eq(updated[0], 25)
}
```
