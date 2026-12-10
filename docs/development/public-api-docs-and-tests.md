# Public API Documentation and Testing Rules

Audience: AI coding agents working on moonreflect.
Status: Effective immediately.

MUST and MUST NOT are mandatory. Apply these rules when adding, changing, deprecating, removing, or generating a public API. Update documentation and tests in the same change as the API. These rules do not imply that existing APIs already comply.

## 1. Scope

- MUST identify public APIs from actual exported interfaces and source declarations together. Searching only for `pub fn` is insufficient.
- MUST include externally visible abstract types, public types and aliases, fields, enum variants and payloads, functions, methods, constants, variables, re-exports, traits, and trait methods.
- MUST include promised public implementation behavior, including derived equality and hashing.
- MUST apply these rules to generated APIs and externally consumable tool library APIs.
- MUST NOT omit an exported abstract type because its interface declaration lacks a `pub` prefix.

## 2. Required Documentation

Every public declaration MUST have meaningful `///` Markdown documentation immediately before it. Public fields, variants, and trait methods MAY instead be explicitly described in their owning declaration's documentation.

Documentation MUST explain purpose, input meanings and constraints, and output semantics. Include the following topics when applicable; do not add empty sections for inapplicable topics.

| Topic | Required content |
| --- | --- |
| Errors | Error codes, triggering conditions, structured path origin, specified error precedence, and state after failure. |
| State and effects | Mutations, retry behavior, reuse after success or failure, and reentrancy constraints. |
| Ownership and isolation | Retained inputs, copied or shared outputs, mutable aliases, snapshot isolation, and source stability requirements. |
| Limits and cost | Units, inclusive or exclusive boundaries, and known significant copying or traversal costs. Do not invent performance guarantees. |
| Visibility and identity | Explicitly exposed members and type safety boundaries. TypeKey is schema identity, not proof permitting a cast. |
| Compatibility | Verified backend support, known restrictions, deprecation reasons, and replacement APIs. |

- MUST keep documentation consistent with intended semantics and implementation. Resolve disagreements before completing the change.
- MUST NOT count `///|`, TODOs, repeated names or signatures, empty templates, or a link alone as documentation. README prose and test names do not replace declaration documentation.
- MAY use short documentation for a simple getter, but MUST state relevant copy or alias behavior.
- MUST provide executable usage examples for major public workflows.

## 3. Required Tests

Every public API MUST have an executed test asserting its observable behavior through public interfaces.

- MUST use black-box tests, public consumer tests, or documentation tests. White-box tests MAY supplement them but MUST NOT be the only coverage.
- MAY cover several APIs in one workflow test. Each API's behavior MUST have an identifiable assertion; repetitive tests for simple getters are unnecessary.
- MUST NOT count imports, discarded results, or merely avoiding a crash as behavior coverage.
- MUST test applicable cases below. An inapplicable case does not exempt an API from documentation or testing.

| Behavior | Required tests |
| --- | --- |
| Construction and queries | Successful results, specified invalid inputs, and applicable empty values and boundaries. |
| Result errors | Reachable specified error categories, relevant structured paths, and state after failure. Checking only for Err is insufficient. |
| Registration, freezing, and budgets | Applicable state transitions, atomicity, retries, and values exactly at and beyond limits. |
| Collections and snapshots | Nested mutable alias isolation on input and returned collections. Top-level copying alone is insufficient. |
| Types, fields, variants, constants, and traits | Public semantics observed through construction, reading, matching, or calls; every public variant and promised derived behavior. |
| Static type and visibility restrictions | Applicable isolated compile-fail cases matching the intended diagnostic category. An unrelated import failure does not count. |
| Generated APIs | Real schema generation followed by public consumer execution, plus deterministic generation and drift checks. |

Bug fixes MUST add or extend a test reproducing the original defect. MUST NOT delete failing cases, reduce coverage, weaken assertions, or update golden expectations to conceal a semantic violation.

## 4. Executable Examples

- MUST put working MoonBit usage examples in `mbt check` blocks inside `///` documentation, or maintain them as executed public consumer tests.
- MUST NOT assume a `moonbit` fence in a Markdown file runs automatically. Label illustrative pseudocode explicitly and exclude it from executable coverage.
- MUST respect black-box visibility and verify actual imports and aliases. MUST NOT expose private representation to make an example compile.
- MUST run affected examples and tests. Type checking or documentation generation alone does not establish successful execution.

The following illustrates comment syntax only. It is not a repository API or an executed test.

````moonbit
///|
/// Returns the sum of two integers.
///
/// ```mbt check
/// test {
///   assert_eq(add(1, 2), 3)
/// }
/// ```
pub fn add(a : Int, b : Int) -> Int {
  a + b
}
````

## 5. Change and Completion Rules

- MUST update affected declaration documentation, examples, and behavior tests whenever API signatures or semantics change.
- MUST document deprecation and its replacement. On removal, update or remove stale examples, tests, and current documentation referring to the API.
- MUST fix documentation and test gaps for an existing API when changing it. Existing debt is not an exemption.
- MUST maintain generated documentation through schema inputs or generator source, regenerate outputs, and check drift. MUST NOT hand-edit generated code or `pkg.generated.mbti` to add documentation.
- MUST use the pinned MoonBit toolchain. Runtime public API changes require check, debug tests, release tests, and release builds on `wasm-gc`, `js`, and `native`. Include applicable documentation builds, compile-fail cases, and generated consumer tests.
- MUST check rendered documentation and affected examples after changing source API documentation. Changes limited to this policy require content and formatting checks only.
- MUST NOT mark an affected API change complete or ready for release while documentation is missing or stale, behavior tests are missing, required checks fail or remain unexecuted, generated output drifts, or interface changes remain unreviewed.
- MUST NOT claim tests ran or automation enforces these rules without actual execution or implementation. No separate coverage report or handoff form is required by this document.
