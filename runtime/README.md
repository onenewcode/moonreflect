# moonreflect runtime

`moonreflect/moonreflect` provides explicit schema identities and metadata,
atomic registration, typed read-only adapters, recursively isolated Value
snapshots and a generic walker. The module version is `0.1.0`. Its three public
packages are `moonreflect/moonreflect/core`, `moonreflect/moonreflect/registry`
and `moonreflect/moonreflect/access`.

A consumer declares `moonreflect/moonreflect@0.1.0` as a module dependency and
imports the packages it uses in `moon.pkg`. During repository development,
`moon.work` resolves the local runtime member. This describes the dependency
identity; it does not claim that the version has been uploaded to Mooncakes.
Public distribution remains pending the rights holder's license decision.

```moonbit
import {
  "moonreflect/moonreflect/core",
  "moonreflect/moonreflect/registry",
  "moonreflect/moonreflect/access",
}
```

The import configuration above is illustrative; executed consumers and
declaration examples use these actual package identities. Start with the
executable `mbt check` examples attached to `TypeKey::new`,
`TypeDesc::structure`, `RegistryBuilder::new`, `RegistryBuilder::add_batch_with_roots`, `Value::structure`, `snapshot`
and `walk`. They cover explicit identities, metadata, registration, Value
construction, scalar sampling, nested mutable arrays and traversal. Generated
documentation includes the examples beside their source declarations.

`core` owns identities, descriptors, structured errors and opaque Values.
`registry` imports only core; a builder stages a whole batch before committing,
then freezes the resolved graph into an immutable query object. A failed batch
or freeze while Open can be repaired and retried. Successful freeze consumes
the builder. Later add/freeze returns `RegistryFrozen`. For a standalone
container such as `Array[Int]`, use `builder.add_batch_with_roots([], [rows])`
with the container's `TypeRef`. Both methods accept only Named descriptors.
The second argument supplies explicit builtin identities, and the registry
synthesizes their descriptors. Each array can contain up to 10000 entries.
`access` imports core and registry and retains the MoonBit source type in
`Adapter[T]`. A TypeKey or TypeRef is schema identity and cannot authorize a
cast or recover an arbitrary object's fields.

Core stores identity arguments, canonical nodes, metadata payloads, Value
children and error paths in private `ReadOnlyArray` fields. Public constructors
still accept `Array`; public collection and path getters return fresh mutable
`Array` copies.
Core copies each slot in order into a new collection. Composite factories
check the complete shape, ordered child identities and cached budgets before
starting this copy. Repeated immutable children retain their logical counts.
The checkout-only collection verifier checks both copy loops and reachable
field types. Full source-heap separation during sampling remains open.
The core package proves private searches over stored descriptor arrays and
ordered comparison of stored canonical nodes and child indices. Comparison
checks the tag or all three Named key components. Hash collisions still require
full equality. Normalization checks work and depth before merging, translates
ordered child indices through fixed buffers and bounds each new node and edge
count. These helpers carry source contracts. The mutable `Array` and `Map`
staging and its correspondence to the ordered comparison remain open.

Snapshots contain only explicit public projections. Keep the complete source
stable throughout sampling; adapters must check depth and collection limits
before recursion or allocation. Successful snapshots retain no source object,
encoder closure or session. Collection queries return defensive copies whose
children are immutable Values, including at nested levels. Source sharing is
sampled repeatedly rather than preserved as object identity. The public
conformance suite exercises typed projection of a Map containing shared nested
arrays, including mutations to the source and query results after sampling.
The Map remains a source type, not an additional Value kind.

Default inclusive snapshot limits are depth 64 (root 0), 100000 logical Value
nodes including the root, 10000 repeated children at one node and 1048576 UTF-8
bytes per string. A Case wrapper adds neither a Value node nor a depth level.
Stricter limits are supported. Budget exhaustion is a structured
`LimitExceeded` with a public relative path. Arbitrary custom callback loops
or side effects are outside the automatic budget guarantee.

The runtime uses no FFI, backend layout inspection or unchecked cast. The
locked repository toolchain is moon `0.1.20261207 (454d7df)` and moonc
`v1.0.0-rc2+ca74ebe6d`; runtime tests target wasm-gc, JS and native separately.
The operating-system host and a compiler backend are distinct. Source
contracts prove the internal budget store's bounded counter transitions,
including non-mutating rejection. In the repository, `runtime/verification/verify_budget.py`
checks position-tree accounting and recursion bounds, and
`runtime/verification/verify_isolation.py` checks recursive heap separation.
The assumptions on adapters, allocation and the compiler are documented in
`docs/delivery/v2-runtime-budget.md` and `docs/delivery/v2-runtime-isolation.md`.

From a checkout of this module, select the actual packages when checking or
running tests. For example, `moon check src/core src/core/internal/summary src/registry src/registry/internal/transition src/access src/access/internal/budget --target native --deny-warn`
checks the runtime and its internal packages. Black-box public consumers are maintained
in the repository tests member. Generation is an explicit development
step supplied by the separate generator product; importing the runtime never
starts a generator or downloads a tool.
