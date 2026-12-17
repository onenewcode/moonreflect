<div align="center">
  <img src="assets/logo.svg" width="128" height="128" alt="moonreflect logo" />
  <h1>moonreflect</h1>
  <p><strong>Explicit, type-safe structural reflection for MoonBit</strong></p>
  <p>
    <a href="https://mooncakes.io/docs/onenewcode/moonreflect"><img src="https://img.shields.io/badge/mooncakes.io-onenewcode%2Fmoonreflect-blue" alt="mooncakes.io" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg" alt="License: MIT" /></a>
    <a href="#packages"><img src="https://img.shields.io/badge/targets-wasm--gc%20%7C%20js%20%7C%20native-informational" alt="Targets" /></a>
  </p>
  <p>English | <a href="README.zh-CN.md">简体中文</a></p>
</div>

Immutable type metadata, atomic registries, typed `Adapter[T]` projections, recursively isolated read-only `Value` snapshots, plus optional capability-gated rebuilding (`mutation`), synchronous invocation (`callable`), and standalone schema code generation (`moonreflect_gen`).

## Why moonreflect?

- **Explicit & type-safe**: `TypeKey` and `TypeRef` represent schema identity only — never a proof for unchecked casts, FFI tricks, memory-layout probing, or backend property scanning.
- **Recursively isolated snapshots**: Completed `Value` trees retain no source object, encoder closure, or session; mutating source data or returned collections never alters a snapshot.
- **Bounded by design**: Inclusive limits on depth (`64`), logical nodes (`100000`), children per node (`10000`), and UTF-8 text bytes (`1048576`) prevent runaway traversals and report structured paths.
- **Opt-in extensions**: Add owner-authorized isolated rebuilding (`mutation`) or synchronous typed function/method invocation (`callable`) independently without paying for what you don't import.
- **Deterministic codegen**: Generate types, descriptors, and adapters explicitly from JSON schemas via `onenewcode/moonreflect_gen`, with read-only `--check` drift verification for CI.
- **Zero FFI, cross-backend**: Pure MoonBit runtime verified on `wasm-gc`, `js`, and `native`.

## Installation

Add the runtime library from [mooncakes.io](https://mooncakes.io/docs/onenewcode/moonreflect):

```sh
moon add onenewcode/moonreflect
```

Import the packages you need in `moon.pkg`:

```moonbit
import {
  "onenewcode/moonreflect/core",
  "onenewcode/moonreflect/registry",
  "onenewcode/moonreflect/access",
}
```

## Quick Start

Define a descriptor, freeze it in a `Registry`, project a typed MoonBit value through `Adapter[T]` into an isolated `Value`, and traverse it generically with `walk` (see executable `mbt check` examples in each package's `README.mbt.md`):

```moonbit
// 1. Declare nominal schema identity & descriptor
let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
let key = @core.TypeKey::new("example.model", "Point", 1).unwrap()
let point_type = @core.TypeRef::named(key, []).unwrap()
let desc = @core.TypeDesc::structure(point_type, 0, [
  @core.FieldDesc::new(1, "x", int_type).unwrap(),
  @core.FieldDesc::new(2, "y", int_type).unwrap(),
]).unwrap()

// 2. Register atomically and freeze
let builder = @registry.RegistryBuilder::new()
builder.add_batch([desc]).unwrap()
let registry = builder.freeze().unwrap()

// 3. Project a typed value into an isolated read-only Value snapshot
let adapter = @access.Adapter::new(point_type, fn(p : (Int32, Int32), s) {
  let x = match s.descend(@core.Field(1)) {
    Ok(c) => match c.int(p.0) { Ok(v) => v; Err(e) => return Err(e) }
    Err(e) => return Err(e)
  }
  let y = match s.descend(@core.Field(2)) {
    Ok(c) => match c.int(p.1) { Ok(v) => v; Err(e) => return Err(e) }
    Err(e) => return Err(e)
  }
  s.structure(desc, [(1, x), (2, y)])
})

let snap = @access.snapshot(
  adapter,
  (3, 4),
  registry,
  @access.SnapshotLimits::default(),
).unwrap()
assert_eq(snap.get_field(1).unwrap().as_int(), Ok(3))
assert_eq(snap.get_field(2).unwrap().as_int(), Ok(4))
```

## Packages

The runtime module (`onenewcode/moonreflect`) exports five public packages. Full API reference docs are generated directly from source `///` comments and `README.mbt.md` on [mooncakes.io](https://mooncakes.io/docs/onenewcode/moonreflect):

| Package | Role | Guide |
| --- | --- | --- |
| `onenewcode/moonreflect/core` | Nominal `TypeKey`/`TypeRef`, immutable `TypeDesc`, `ReflectError`, and isolated `Value` | [core/README.mbt.md](runtime/src/core/README.mbt.md) |
| `onenewcode/moonreflect/registry` | Atomic batch staging, repair-on-error, explicit builtin roots, and frozen `Registry` | [registry/README.mbt.md](runtime/src/registry/README.mbt.md) |
| `onenewcode/moonreflect/access` | Typed `Adapter[T]`, budgeted `snapshot`, and generic `walk` traversal | [access/README.mbt.md](runtime/src/access/README.mbt.md) |
| `onenewcode/moonreflect/mutation` | *(Optional)* Owner-authorized `WriteGrant[T]` batch rebuilding with full deep-copy isolation | [mutation/README.mbt.md](runtime/src/mutation/README.mbt.md) |
| `onenewcode/moonreflect/callable` | *(Optional)* Synchronous typed function & bound-method `CallRegistry` with execution receipts | [callable/README.mbt.md](runtime/src/callable/README.mbt.md) |

## Schema Code Generator

[`onenewcode/moonreflect_gen`](https://mooncakes.io/docs/onenewcode/moonreflect_gen) is a standalone native CLI that validates JSON schemas, emits canonical IR, generates formatted MoonBit types/adapters, and checks for drift without running during ordinary builds:

```sh
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example --check
```

See [tools/gen/README.md](tools/gen/README.md) for schema limits, output ownership, and exit codes.

## Workspace & Development

| Member | Module | Purpose |
| --- | --- | --- |
| `runtime/` | `onenewcode/moonreflect` | Publishable reflection runtime library ([README](runtime/README.md)) |
| `tools/gen/` | `onenewcode/moonreflect_gen` | Publishable native schema generator CLI ([README](tools/gen/README.md)) |
| `tools/dev/` | `moonreflect/dev` | Maintainer matrix & verification runner ([README](tools/dev/README.md), internal) |
| `tests/` | `moonreflect/tests` | Independent black-box consumer tests & benchmarks ([README](tests/README.md), internal) |

Common development commands (pinned toolchain: `moon 0.1.20261207`, `moonc v1.0.0-rc2+ca74ebe6d`):

```sh
moon fmt --check
moon -C runtime doc --serve
moon -C tools/dev run src/cmd/main --target native -- matrix
```

Contributor guidelines: [AGENTS.md](AGENTS.md) · [Git Workflow](docs/development/vcs-workflow.md) · [Public API Docs & Testing Rules](docs/development/public-api-docs-and-tests.md)

## License

Licensed under the [MIT License](LICENSE).
