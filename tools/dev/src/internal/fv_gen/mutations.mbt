///|
/// Category of a compiled generator source mutation.
#derive(Eq)
pub enum MutationKind {
  Traversal
  Effects
  Unstable
  Bindings
  Serialization
}

///|
/// Specification for one isolated source mutation of `tools/gen`.
pub struct MutationSpec {
  label : String
  kind : MutationKind
  relative : String
  old_text : String
  old_end : String?
  new_text : String
  expected_suite : String
  expected_failures : Array[String]
  witness_facts : Array[String]
}

///|
/// Returns the complete inventory of 19 generator source mutations.
pub fn gen_mutation_specs() -> Array[MutationSpec] {
  let type_roots = ["codegen.generate_types_checked", "codegen.generated_types"]
  let ir_roots = ["schema.normalized_ir", "schema.canonical_ir_text"]
  let encoder_roots = [
    "codegen.generated_adapters", "codegen.generated_encode_functions", "codegen.generated_reflect_source",
  ]
  let deep_output_roots = [
    "codegen.generated_adapters", "codegen.generated_descriptors", "codegen.generated_encode_functions",
    "codegen.generated_reflect_refs", "codegen.generated_reflect_source", "codegen.generated_register",
  ]
  let borrowed_roots = [
    "codegen.generate_types_checked", "codegen.generated_adapters", "codegen.generated_encode_functions",
    "codegen.generated_reflect_source", "codegen.generated_types",
  ]
  ignore(encoder_roots)
  [
    // TRAVERSAL (3)
    {
      label: "no-fields",
      kind: Traversal,
      relative: "schema/resolved.mbt",
      old_text: "    for index, field in instance.fields {",
      old_end: Some("    for case_index, case_item in instance.cases {"),
      new_text: "cursor > 0",
      expected_suite: "control",
      expected_failures: ["schema.resolve_schema.field"],
      witness_facts: ["(cursor 0)"],
    },
    {
      label: "no-cases",
      kind: Traversal,
      relative: "schema/resolved.mbt",
      old_text: "    for case_index, case_item in instance.cases {",
      old_end: Some("    trace.push(Drained(cursor))"),
      new_text: "cursor != 7",
      expected_suite: "control",
      expected_failures: [
        "schema.resolve_schema.named", "schema.resolve_schema.tuple",
      ],
      witness_facts: ["(cursor 7)"],
    },
    {
      label: "partial-projection",
      kind: Traversal,
      relative: "schema/projection.mbt",
      old_text: "if field.reflect {\n              frontier.push(field.type_ref)",
      old_end: None,
      new_text: "if field.reflect && cursor > 1 {\n              frontier.push(field.type_ref)",
      expected_suite: "control",
      expected_failures: ["schema.public_instances.field"],
      witness_facts: [
        "(frontier_slot 0)", "(public_cursor 1)", "(field_visible true)", "(is_named true)",
        "(present true)", "(seen false)",
      ],
    },
    // EFFECTS (4)
    {
      label: "deep-output",
      kind: Effects,
      relative: "schema/key.mbt",
      old_text: "for ch in name {",
      old_end: None,
      new_text: "println(name)\n  for ch in name {",
      expected_suite: "effects",
      expected_failures: deep_output_roots,
      witness_facts: ["schema.encode_name", "println"],
    },
    {
      label: "borrowed-array",
      kind: Effects,
      relative: "codegen/codegen.mbt",
      old_text: "match tag {",
      old_end: None,
      new_text: "args.push(\"mutation\")\n  match tag {",
      expected_suite: "effects",
      expected_failures: borrowed_roots,
      witness_facts: ["codegen.source_builtin", "unowned write"],
    },
    {
      label: "callback-output",
      kind: Effects,
      relative: "schema/ir.mbt",
      old_text: "parent.args[:].map(expr_json)",
      old_end: None,
      new_text: "println(\"callback\")\n    parent.args[:].map(expr_json)",
      expected_suite: "effects",
      expected_failures: ir_roots,
      witness_facts: ["schema.expr_json", "println"],
    },
    {
      label: "map-enumeration",
      kind: Effects,
      relative: "schema/ir.mbt",
      old_text: "  @json.Json::object(result)",
      old_end: None,
      new_text: "  ignore(result.keys().collect())\n  @json.Json::object(result)",
      expected_suite: "effects",
      expected_failures: ir_roots,
      witness_facts: ["schema.normalized_ir", "map enumeration"],
    },
    // UNSTABLE (3)
    {
      label: "structured-origin",
      kind: Unstable,
      relative: "codegen/codegen.mbt",
      old_text: "let params = type_params(declaration)",
      old_end: None,
      new_text: "let { source, .. } = declaration\n  let params = source + type_params(declaration)",
      expected_suite: "reads",
      expected_failures: type_roots,
      witness_facts: ["codegen.source_declaration", "source"],
    },
    {
      label: "diagnostic-text",
      kind: Unstable,
      relative: "codegen/codegen.mbt",
      old_text: "let params = type_params(declaration)",
      old_end: None,
      new_text: "let params = declaration.source + type_params(declaration)",
      expected_suite: "reads",
      expected_failures: type_roots,
      witness_facts: ["codegen.source_declaration", "declaration.source"],
    },
    {
      label: "raw-roots",
      kind: Unstable,
      relative: "schema/ir.mbt",
      old_text: "schema.ordered_roots[:].map(type_ref_json)",
      old_end: None,
      new_text: "schema.roots[:].map(type_ref_json)",
      expected_suite: "reads",
      expected_failures: ir_roots,
      witness_facts: ["schema.normalized_ir", "schema.roots"],
    },
    // BINDINGS (4)
    {
      label: "wrong-builtin-root",
      kind: Bindings,
      relative: "codegen/reflect_gen.mbt",
      old_text: "root.form == \"builtin\" && !root.args.is_empty()",
      old_end: None,
      new_text: "root.form == \"builtin\" || !root.args.is_empty()",
      expected_suite: "bindings",
      expected_failures: ["registration.container"],
      witness_facts: [],
    },
    {
      label: "stalled-canonical-run",
      kind: Bindings,
      relative: "schema/normalization.mbt",
      old_text: "    first = after\n",
      old_end: None,
      new_text: "    first = after - 1\n",
      expected_suite: "bindings",
      expected_failures: ["canonical.progress"],
      witness_facts: [],
    },
    {
      label: "wrong-instance-index",
      kind: Bindings,
      relative: "schema/normalization.mbt",
      old_text: "original_item(schema.instances, index)",
      old_end: None,
      new_text: "original_item(schema.instances, index - index)",
      expected_suite: "bindings",
      expected_failures: ["canonical.sorted_instances"],
      witness_facts: [],
    },
    {
      label: "wrong-result-argument",
      kind: Bindings,
      relative: "codegen/codegen.mbt",
      old_text: "args[1] + \"]\"",
      old_end: None,
      new_text: "args[0] + \"]\"",
      expected_suite: "bindings",
      expected_failures: ["types.result"],
      witness_facts: [],
    },
    // SERIALIZATION (5)
    {
      label: "no-key-sort",
      kind: Serialization,
      relative: "schema/ir.mbt",
      old_text: "      keys.sort()\n",
      old_end: None,
      new_text: "",
      expected_suite: "serialization",
      expected_failures: ["json.sorted"],
      witness_facts: [],
    },
    {
      label: "wrong-delimiter",
      kind: Serialization,
      relative: "schema/ir.mbt",
      old_text: "pairs.join(\",\")",
      old_end: None,
      new_text: "pairs.join(\";\")",
      expected_suite: "serialization",
      expected_failures: ["json.object"],
      witness_facts: [],
    },
    {
      label: "wrong-ir-array",
      kind: Serialization,
      relative: "schema/ir.mbt",
      old_text: "result.set(\"roots\", @json.Json::array(normalized_roots))",
      old_end: None,
      new_text: "result.set(\"roots\", @json.Json::array(exposed + normalized_roots))",
      expected_suite: "serialization",
      expected_failures: ["ir.field.0"],
      witness_facts: [],
    },
    {
      label: "swapped-sections",
      kind: Serialization,
      relative: "codegen/render.mbt",
      old_text: "reference_blocks(references),\n    descriptor_blocks(instances),",
      old_end: None,
      new_text: "descriptor_blocks(instances),\n    reference_blocks(references),",
      expected_suite: "serialization",
      expected_failures: ["reflect.bytes"],
      witness_facts: [],
    },
    {
      label: "header-drift",
      kind: Serialization,
      relative: "codegen/render.mbt",
      old_text: "DO NOT EDIT.",
      old_end: None,
      new_text: "DO NOT EDIT. Layout change.",
      expected_suite: "serialization",
      expected_failures: ["reflect.bytes"],
      witness_facts: [],
    },
  ]
}

///|
/// Applies one `MutationSpec` to `module_dir`, saving a copy of the mutated file to `destination`.
/// Returns `(before_sha256, after_sha256)`.
pub async fn apply_gen_mutation(
  module_dir : String,
  destination : String,
  spec : MutationSpec,
) -> (String, String) {
  let source = module_dir + "/src/internal/" + spec.relative
  let text = @fv_bridge.read_text(source)
  let before = @fv_bridge.file_digest(source)
  let updated = match spec.old_end {
    Some(end_marker) => {
      let begin_parts = text.split(spec.old_text).collect()
      let end_parts = text.split(end_marker).collect()
      require(
        begin_parts.length() == 2 && end_parts.length() == 2,
        "ambiguous loop boundaries " + spec.label,
      )
      let start_idx = text.find(spec.old_text).unwrap()
      let end_idx = text.find(end_marker).unwrap()
      let old_block = text[start_idx:end_idx].to_owned()
      let new_block = "    if " + spec.new_text + " {\n" + old_block + "    }\n"
      @fv_bridge.apply_mutation(text, old_block, new_block)
    }
    None => @fv_bridge.apply_mutation(text, spec.old_text, spec.new_text)
  }
  @fv_bridge.write_text(source, updated)
  @fs.mkdir(destination, recursive=true, allow_existing=true)
  let base = @path.Path(source).basename().to_owned()
  @fv_bridge.write_text(destination + "/" + base, updated)
  let after = @fv_bridge.file_digest(source)
  (before, after)
}

///|
fn extract_sat_queries(report_json : String) -> Array[String] raise {
  let parsed = @json.parse(report_json)
  let queries = @host.get_value(parsed, "queries")
  let failed : Array[String] = []
  match queries {
    Object(map) =>
      for k, v in map {
        match v {
          String(s) if s == "sat" => failed.push(k)
          _ => ()
        }
      }
    _ => fail("missing queries object in report")
  }
  failed.sort()
  failed
}

///|
async fn copy_gen_module(src : String, dst : String) -> Unit {
  @fs.mkdir(dst, recursive=true, allow_existing=true)
  @host.copy_tree(src + "/src", dst + "/src")
  @fs.write_binary(dst + "/moon.mod", @fs.read_binary(src + "/moon.mod"))
}

///|
/// Runs one isolated mutation challenge and verifies it produces the exact expected counterexamples.
pub async fn run_mutation_challenge(
  repository : String,
  spec : MutationSpec,
  destination : String,
) -> @json.Json {
  let workspace = destination + "/_work"
  let candidate = workspace + "/gen"
  copy_gen_module(repository + "/tools/gen", candidate)
  let (before, after) = apply_gen_mutation(candidate, destination, spec)
  let trees = compile_gen_modes(candidate, destination)
  match spec.kind {
    Effects => {
      let mut caught = false
      let _ = verify_effects(trees, destination) catch {
        err => {
          require(
            err.to_string().has_prefix("unproved generator effect:"),
            err.to_string(),
          )
          caught = true
          Map([])
        }
      }
      require(caught, "effect mutation escaped: " + spec.label)
    }
    Unstable => {
      let graph = verify_effects(trees, destination)
      let mut caught = false
      verify_stable_inputs(graph, destination) catch {
        err => {
          require(
            err.to_string().has_prefix("uncanonicalized output input"),
            err.to_string(),
          )
          caught = true
        }
      }
      require(caught, "unstable input escaped: " + spec.label)
    }
    Traversal => {
      let graph = verify_effects(trees, destination)
      let mut caught = false
      verify_serialization(graph, destination) catch {
        err => {
          require(
            err.to_string().has_prefix("traversal counterexample"),
            err.to_string(),
          )
          caught = true
        }
      }
      require(caught, "traversal mutation escaped: " + spec.label)
    }
    Bindings => {
      let graph = verify_effects(trees, destination)
      let mut caught = false
      verify_serialization(graph, destination) catch {
        err => {
          require(
            err.to_string().has_prefix("correspondence counterexample"),
            err.to_string(),
          )
          caught = true
        }
      }
      require(caught, "binding mutation escaped: " + spec.label)
    }
    Serialization => {
      let graph = verify_effects(trees, destination)
      let mut caught = false
      verify_serialization(graph, destination) catch {
        err => {
          require(
            err.to_string().has_prefix("serialization counterexample"),
            err.to_string(),
          )
          caught = true
        }
      }
      require(caught, "serialization mutation escaped: " + spec.label)
    }
  }
  let suite_report = @fv_bridge.read_text(
    destination + "/" + spec.expected_suite + ".json",
  )
  let failed = extract_sat_queries(suite_report)
  let expected_sorted = spec.expected_failures.copy()
  expected_sorted.sort()
  require(
    failed == expected_sorted,
    "unexpected " +
    spec.expected_suite +
    " counterexamples for " +
    spec.label +
    ": " +
    failed.join(", "),
  )
  @host.json_object([
    ("label", @host.json_string(spec.label)),
    ("source", @host.json_string(spec.relative)),
    ("before", @host.json_string(before)),
    ("after", @host.json_string(after)),
    ("suite", @host.json_string(spec.expected_suite)),
    ("answer", @host.json_string("sat")),
    ("counterexamples", @host.strings_json(failed)),
  ])
}

///|
/// Runs all 19 generator source mutations and writes `results.json`.
pub async fn run_mutations(repository : String, destination : String) -> String {
  @fs.mkdir(destination, recursive=true, allow_existing=true)
  let specs = gen_mutation_specs()
  require(specs.length() == 19, "wrong mutation inventory")
  let results : Array[@json.Json] = []
  for spec in specs {
    let res = run_mutation_challenge(
      repository,
      spec,
      destination + "/" + spec.label,
    )
    results.push(res)
  }
  @fv_bridge.write_text(
    destination + "/results.json",
    @json.Json::array(results).stringify(indent=2) + "\n",
  )
  results.length().to_string() + " compiled source mutations rejected"
}
