# moonreflect generation CLI

`onenewcode/moonreflect_gen@0.2.1` (MIT License) is the standalone native schema
code generator for `moonreflect`. It has no runtime build dependency; generated
packages import `onenewcode/moonreflect@0.2.1` and the consuming module declares
that dependency in its `moon.mod`.

The CLI, filesystem host, and output packages target `native`. Pure internal
packages also permit `wasm` so `moon prove` can verify local proof kernels.

## Building & Running

From the repository root, build the release native binary and read the emitted
artifact path from `--output-json`:

```sh
moon -C tools/gen build src/cmd/main --target native --release --deny-warn --output-json
```

Or run directly against the checked-in example schema:

```sh
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example --check
```

Relative paths are resolved from the process working directory (`moon -C tools/gen`
sets it to `tools/gen/`). `--schema FILE` is repeatable and at least one is required.

| Mode | Observable result |
| --- | --- |
| `--validate` | Validate, merge, and instantiate all inputs; print schema counts |
| `--emit-ir FILE` | Atomically write canonical normalized JSON IR plus newline |
| `--out DIRECTORY` | Format and transactionally replace owned generated files |
| `--out DIRECTORY --check` | Read-only drift check; print sorted drifted filenames to stderr |

Exit codes: `0` on success / clean check, `1` on drift, `2` on invalid flags,
schema errors, formatting errors, or filesystem/ownership errors.

## Schema Limits & Output Ownership

- Aggregate UTF-8 input is limited to `8 MiB` (inclusive); at most `10,000` merged
  declarations, `10,000` closed named instances, schema versions through
  `2,147,483,647`, and `64` nested type-expression levels.
- Unknown fields, duplicate JSON keys, unresolved references, invalid arity, unbound
  type parameters, reserved MoonBit names, and colliding generated adapter names are
  rejected.
- Output files are `moon.pkg`, `types.generated.mbt`, `reflect.generated.mbt`, and
  `moonreflect-manifest.json`. Only manifest-owned files are replaced or removed;
  unrelated user files are preserved and symlinks are never traversed.
- Schemas with explicit `Array`, `Option`, or `Result` roots emit
  `RegistryBuilder::add_batch_with_roots`; other schemas emit `add_batch`.

## Local Checks & Packaging

```sh
moon -C tools/gen check --target native --deny-warn --no-mbti
moon -C tools/gen test --target native --deny-warn
```

To package and run from an unpacked archive:

```sh
moon -C tools/gen package
unzip /path/to/onenewcode-moonreflect_gen-0.2.1.zip -d /path/to/unpacked-gen
cd /path/to/unpacked-gen
moon run src/cmd/main --target native -- --schema /path/to/schema.json --validate
```
