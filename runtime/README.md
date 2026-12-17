# moonreflect runtime

`onenewcode/moonreflect` provides explicit schema identities and metadata,
atomic registration, typed read-only adapters, recursively isolated `Value`
snapshots, and a generic walker. The module version is `0.1.0` (MIT License).

The read-only workflow uses `onenewcode/moonreflect/core`,
`onenewcode/moonreflect/registry`, and `onenewcode/moonreflect/access`.
Two optional public packages extend the runtime independently:
- `onenewcode/moonreflect/mutation` — owner-authorized isolated rebuilding of new values
- `onenewcode/moonreflect/callable` — registered synchronous functions and bound receivers

## Dependency & Imports

Declare `onenewcode/moonreflect@0.1.0` in `moon.mod` and import the packages you need in `moon.pkg`:

```moonbit
import {
  "onenewcode/moonreflect/core",
  "onenewcode/moonreflect/registry",
  "onenewcode/moonreflect/access",
}
```

API reference documentation is generated directly from source `///` comments and
executable `mbt check` examples via `moon doc` (or `moon -C runtime doc --serve`
from the repository root). Start with the executable examples attached to
`TypeKey::new`, `TypeDesc::structure`, `RegistryBuilder::new`,
`RegistryBuilder::add_batch_with_roots`, `Value::structure`, `snapshot`, `walk`,
`rebuild`, and `Invoker::invoke`.

## Package Responsibilities

- **`core`** owns identities (`TypeKey`, `TypeRef`), immutable descriptors, structured
  errors, and opaque `Value` snapshots. Internal collections are stored in private
  `ReadOnlyArray` fields; public constructors copy inputs and public getters return
  fresh copies.
- **`registry`** stages a batch atomically before committing and freezes the resolved
  graph into an immutable query object. Failed batches or freezes while `Open` can be
  repaired and retried. Use `add_batch_with_roots` when registering standalone builtin
  container roots such as `Array[Int]`.
- **`access`** retains the MoonBit source type in `Adapter[T]`. A `TypeKey` or
  `TypeRef` is schema identity only and never authorizes a cast or arbitrary object
  field discovery. `snapshot` enforces depth, node, child, and UTF-8 string budgets
  and guarantees that completed `Value` trees retain no source object, encoder closure,
  or session.
- **`mutation`** lets a business package issue a paired `Rebuilder[T, E]` and
  `WriteGrant[T]`, copy all state including private descendants, validate disjoint
  edits on authorized public paths, and return an isolated new `T`.
- **`callable`** lets a business package register typed codecs, result/error adapters,
  and synchronous functions or bound methods, freeze them against metadata, and invoke
  them through `Invoker::invoke` with explicit `NotStarted` vs `Entered` receipts.

## Limits & Guarantees

Default inclusive snapshot limits are depth `64` (root `0`), `100000` logical `Value`
nodes including the root, `10000` children per node, and `1048576` UTF-8 bytes per
string. Stricter limits are supported. Budget exhaustion returns a structured
`LimitExceeded` with a public relative path.

The runtime uses no FFI, backend layout inspection, or unchecked casts, and targets
`wasm-gc`, `js`, and `native`.

## Local Checks

```sh
moon -C runtime check --target native --deny-warn
moon -C runtime test --target native --deny-warn
moon -C runtime doc
```

Black-box public consumers live in the repository `tests/` member. Schema code
generation is an explicit development step provided by the separate
`onenewcode/moonreflect_gen` CLI.
