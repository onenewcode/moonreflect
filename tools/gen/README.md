# moonreflect generation CLI

`moonreflect/gen@0.1.0` is the independent native schema generator. It has no
runtime build dependency: generated imports target `moonreflect/moonreflect@0.1.0`.
The schema format and generated runtime API remain the `native-1` compatibility
protocol. TypeKey is schema identity and never permits an unchecked cast.

From the repository root, build the executable and use the native artifact path
reported by the compiler (do not guess a suffix):

```sh
moon -C tools/gen build src/cmd/main --target native --release --deny-warn --output-json
```

The artifact record has `$message_type` `artifact`, package
`moonreflect/gen/cmd/main`, target_backend `native` and one absolute `path`.
The artifact accepts generation flags directly, without a `gen` subcommand.
To run directly from this checkout:

```sh
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example --check
```

Relative paths use the program's invocation directory. `moon -C tools/gen`
changes that directory to the module, explaining the `../../` paths above.
Inputs are explicit UTF-8 files, not stdin. `--schema FILE` is repeatable and at
least one is required. Exactly one mode is required:

| Mode | Observable result |
| --- | --- |
| `--validate` | Validate, merge and instantiate all inputs; print schema counts |
| `--emit-ir FILE` | Atomically write canonical normalized JSON IR plus newline |
| `--out DIRECTORY` | Format and transactionally replace the generated owned files |
| `--out DIRECTORY --check` | Read-only comparison; print sorted drift names when different |

Success and unchanged output exit 0. Drift exits 1. Bad flags, input errors,
formatting errors and filesystem/ownership errors exit 2. Successful status
messages use stdout; diagnostics and drift use stderr. Diagnostics retain a
relative source label and local schema path, without absolute input paths or raw
filesystem exceptions. No files are written by validation or a drift check.

Input bytes are limited to 8 MiB in aggregate, inclusive, including UTF-8 bytes;
streaming enforces growth after stat. There are at most 10,000 merged declarations,
10,000 closed named instances, schema versions through 2,147,483,647 and 64 nested
type-expression levels. Unknown schema fields, duplicate JSON keys, unsupported
types, unresolved references, invalid arity and unbound parameters are rejected.
Source names and readable adapter-name collisions are checked before generation.
Empty per-file roots are allowed, while merged roots must be nonempty.

Output is `moon.pkg`, `types.generated.mbt`, `reflect.generated.mbt` and
`moonreflect-manifest.json`. Commit these ordinary files and explicitly run
`--check` in CI; dependency builds do not implicitly execute generation. The
manifest binds canonical schema and formatted file digests. Only a valid manifest
grants ownership. Unowned entries are preserved, conflicting generated filenames
are rejected, and symlinks or special files are never traversed. Older accepted
manifest headers remain readable; this release retains generator name
`moonreflect-gen-mbt` and version `native-1` for compatibility.

Replacement uses staging and backup directories beside the destination. Failed
replacement restores the original output; failed rollback leaves the recoverable
backup named in the diagnostic. Cleanup failure after commit returns an error and
retains the backup. After inspecting a retained backup, move it back to restore
original output or remove it once the committed candidate is accepted. This is
process-exception recovery, without a power-loss or concurrent-writer guarantee.
The locked MoonBit formatter must be available; `MOONREFLECT_TOOLCHAIN_BIN` selects
its directory before PATH. Fault-injection environment variables are test hooks,
not a supported generation mode.

Generated types belong to the schema and use private representation with explicit
constructors. Private descriptor helpers support public registration and typed
adapters for the authorized reflection graph. Snapshot adapters recursively copy projected values within the
runtime budgets; callers must keep the source stable during sampling. They do not
retain source objects in the returned snapshot.

The old `moonreflect/dev gen` entry forwards to this source-built artifact with
unchanged arguments, cwd, streams and exit code. It remains available in 0.1.0 and
through at least the 0.2.0 notification period. No schema/codegen import library is
promised: all implementation packages are compiler-enforced `internal` packages.
The previous executable's generation declarations were test seams. Their scoped
inventory and migration are in `evidence/legacy-public-seams.json` in the checkout;
it covers the eight assigned generation source files, excludes template strings,
and does not inventory the other old dev APIs.

All five packages must be selected when checking or testing:

```sh
moon -C tools/gen check src/internal/schema src/internal/codegen src/internal/host src/internal/output src/cmd/main --target native --deny-warn
moon -C tools/gen test src/internal/schema src/internal/codegen src/internal/host src/internal/output src/cmd/main --target native --deny-warn
```

The current verified host is macOS with moon 0.1.20261207 and moonc
v1.0.0-rc2+ca74ebe6d. Windows/Linux hosts and moonx installation are NOT RUN.
No license is asserted until the repository's rights holder chooses one; a
publication-ready licensed archive remains a separate integration gate.

In the source checkout, `tools/gen/evidence/stage-two-handoff.md` records the
executed generator and consumer checks, including generated declaration
documentation, deterministic regeneration, drift and visibility cases. This checkout still uses
`tests/fixtures/m4-schema`; the integration owner must update these examples when
the fixture migration lands.
