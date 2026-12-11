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
`TypeDesc::structure`, `RegistryBuilder::new`, `Value::structure`, `snapshot`
and `walk`. They cover explicit identities, metadata, registration, Value
construction, scalar sampling, nested mutable arrays and traversal. Generated
documentation includes the examples beside their source declarations.

`core` owns identities, descriptors, structured errors and opaque Values.
`registry` imports only core; a builder stages a whole batch before committing,
then freezes the resolved graph into an immutable query object. A failed batch
or freeze while Open can be repaired and retried. Successful freeze consumes
the builder: later add/freeze returns `RegistryFrozen`.
`access` imports core and registry and retains the MoonBit source type in
`Adapter[T]`. A TypeKey or TypeRef is schema identity and cannot authorize a
cast or recover an arbitrary object's fields.

Snapshots contain only explicit public projections. Keep the complete source
stable throughout sampling; adapters must check depth and collection limits
before recursion or allocation. Successful snapshots retain no source object,
encoder closure or session. Collection queries return defensive copies whose
children are immutable Values, including at nested levels. Source sharing is
sampled repeatedly rather than preserved as object identity.

Default inclusive snapshot limits are depth 64 (root 0), 100000 logical Value
nodes including the root, 10000 repeated children at one node and 1048576 UTF-8
bytes per string. A Case wrapper adds neither a Value node nor a depth level.
Stricter limits are supported. Budget exhaustion is a structured
`LimitExceeded` with a public relative path. Arbitrary custom callback loops
or side effects are outside the automatic budget guarantee.

The runtime uses no FFI, backend layout inspection or unchecked cast. The
locked repository toolchain is moon `0.1.20261207 (454d7df)` and moonc
`v1.0.0-rc2+ca74ebe6d`; runtime tests target wasm-gc, JS and native separately.
The operating-system host and a compiler backend are distinct: local
execution on macOS does not certify Windows or Linux hosts. Source contracts
and the verification ledger report exact proof scope; a budget-kernel proof
does not prove the whole framework or heap isolation.

From a checkout of this module, select the actual packages when checking or
running tests. For example, `moon check src/core src/core/internal/summary src/registry src/access
src/access/internal/budget --target native --deny-warn` checks the runtime and
its actual internal budget kernel. Black-box public consumers are maintained
in the repository tests member. Generation is an explicit development
step supplied by the separate generator product; importing the runtime never
starts a generator or downloads a tool.
