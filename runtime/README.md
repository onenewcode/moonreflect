# moonreflect runtime

`moonreflect/moonreflect` provides explicit schema identities and metadata,
atomic registration, typed read-only adapters, recursively isolated Value
snapshots and a generic walker. The module version is `0.1.0`. The read-only
workflow uses `moonreflect/moonreflect/core`, `moonreflect/moonreflect/registry`
and `moonreflect/moonreflect/access`. Two additional public packages support
owner-authorized rebuilding and synchronous invocation. Each imports the three
read-only packages and works independently of the other extension.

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

For an isolated update, import `moonreflect/moonreflect/mutation`. The owner
creates a `Rebuilder[T, E]` and matching `WriteGrant[T]`, supplies a recursive
copy operation for all state including private descendants, and validates the
candidate. `rebuild` accepts disjoint replacements of authorized public paths
and returns a fresh `T` on success. The owner must keep the source stable and
restrict mutations to the private candidate. The example on `rebuild` shows
how to create an isolated `Edit`. The repository's `tests/src/mutation`
consumers exercise the complete rebuilding workflow.

For an explicit synchronous call, import `moonreflect/moonreflect/callable`.
Register typed codecs and result adapters with a function or a bound method,
freeze the call registry against the metadata registry, and issue a grant for
the selected keys. `Invoker::invoke` distinguishes `NotStarted` from `Entered`.
Cancellation applies before business code starts. An `Entered` receipt can
accompany a projection failure after the receiver has changed. See the
`Invoker::invoke` example and `tests/src/callable` for executable consumers.

Core stores identity arguments, canonical nodes, metadata payloads, Value
children and error paths in private `ReadOnlyArray` fields. Public constructors
still accept `Array`; public collection and path getters return fresh mutable
`Array` copies.
Core copies each slot in order into a new collection. Composite factories
check the complete shape, ordered child identities and cached budgets before
starting this copy. Repeated immutable children retain their logical counts.
The checkout-only collection verifier checks both copy loops and reachable
field types. The heap proof assumes compliant adapters and stable inputs.
The core package proves private searches over stored descriptor arrays and
ordered comparison of stored canonical nodes and child indices. Comparison
checks the tag or all three Named key components. Hash collisions still require
full equality. Normalization checks work and depth before merging, translates
ordered child indices through fixed buffers and bounds each new node and edge
count. These helpers carry source contracts. The repository's `spec/verification.md`
records the verified revisions and assumptions for normalization and equality.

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
including non-mutating rejection. In the repository,
`moon -C tools/dev run src/cmd/main --target native -- fv-runtime budget`
checks position-tree accounting and recursion bounds, and
`moon -C tools/dev run src/cmd/main --target native -- fv-runtime isolation`
checks recursive heap separation.
The assumptions on adapters, allocation and the compiler are documented in
`docs/delivery/v2-runtime-budget.md` and `docs/delivery/v2-runtime-isolation.md`.

From a checkout of this module, select the actual packages when checking or
running tests. For example, `moon check src/core src/core/internal/summary src/registry src/registry/internal/transition src/access src/access/internal/budget src/mutation src/callable --target native --deny-warn`
checks the runtime and its internal packages. Black-box public consumers are maintained
in the repository tests member. Generation is an explicit development
step supplied by the separate generator product; importing the runtime never
starts a generator or downloads a tool.
