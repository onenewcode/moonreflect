///|
fn render_graph(roots : String) -> @schema.ResolvedSchema {
  let text =
    $|{"format_version":1,"namespace":"example.model","declarations":[],"roots":[\{roots}]}
  let parsed = @schema.parse_schema(text).unwrap()
  @schema.resolve_schema(@schema.merge_schemas([parsed]).unwrap()).unwrap()
}

///|
test "rendered references are unique and ordered by their complete helper key" {
  let unit = "{\"builtin\":\"Unit\"}"
  let boolean = "{\"builtin\":\"Bool\"}"
  let option = "{\"builtin\":\"Option\",\"args\":[\{unit}]}"
  let result = "{\"builtin\":\"Result\",\"args\":[\{option},\{boolean}]}"
  let graph = render_graph("\{result},\{unit},\{option},\{boolean},\{result}")
  let references = @codegen.generated_reflect_refs(graph)
  let keys = graph.roots[:4].map(@schema.ref_fn_of)
  keys.sort()
  let expected = keys.map(fn(key) { "fn " + key + "() -> @core.TypeRef {" })
  let headers : Array[String] = []
  for line in references.split("\n") {
    if line.has_prefix("fn ") {
      headers.push(line.to_owned())
    }
  }
  assert_eq(headers, expected)
  assert_eq(@codegen.generated_reflect_refs(render_graph(result)), references)
  assert_eq(@codegen.generated_reflect_refs(graph), references)
  let generated = @codegen.generated_reflect_source(graph)
  assert_true(generated.contains(references))
  assert_eq(@codegen.generated_reflect_source(graph), generated)
}

///|
test "adapter and encoder order ignores permutations and repeated structural roots" {
  let unit = "{\"builtin\":\"Unit\"}"
  let option = "{\"builtin\":\"Option\",\"args\":[\{unit}]}"
  let either = "{\"builtin\":\"Result\",\"args\":[\{option},\{unit}]}"
  let baseline = render_graph("\{unit},\{option},\{either}")
  let adapters = @codegen.generated_adapters(baseline)
  let encoders = @codegen.generated_encode_functions(baseline)
  let registration = @codegen.generated_register(baseline)
  let option_ref = @schema.ref_fn_of(baseline.roots[1])
  let either_ref = @schema.ref_fn_of(baseline.roots[2])
  assert_true(
    registration.contains(
      "builder.add_batch_with_roots([], [\{option_ref}(), \{either_ref}()])",
    ),
  )
  assert_false(registration.contains(@schema.ref_fn_of(baseline.roots[0])))
  assert_true(
    @codegen.generated_register(render_graph(unit)).contains(
      "builder.add_batch([])",
    ),
  )
  assert_true(adapters.contains("pub fn adapter_B_Option_B_Unit()"))
  assert_true(encoders.contains("ctx.unit()"))
  for
    roots in [
      "\{either},\{option},\{unit}",
      "\{option},\{unit},\{unit},\{either},\{option},\{either}",
      "\{either},\{either},\{option},\{unit},\{unit},\{unit}",
    ] {
    let graph = render_graph(roots)
    assert_eq(graph.ordered_roots.length(), 3)
    assert_true(graph.ordered_roots == baseline.ordered_roots)
    assert_eq(
      @schema.canonical_ir_text(graph),
      @schema.canonical_ir_text(baseline),
    )
    assert_eq(@codegen.generated_adapters(graph), adapters)
    assert_eq(@codegen.generated_encode_functions(graph), encoders)
    assert_eq(@codegen.generated_register(graph), registration)
    assert_eq(
      @codegen.generated_reflect_source(graph),
      @codegen.generated_reflect_source(baseline),
    )
    assert_true(@codegen.validate_public_symbols(graph) is Ok(_))
  }
}

///|
test "two structurally distinct roots cannot silently share one adapter" {
  let first =
    #|{"named":{"namespace":"demo","name":"Wrap_1_N_demo_Foo","schema_version":1}}
  let second =
    #|{"named":{"namespace":"demo","name":"Wrap","schema_version":1},"args":[{"named":{"namespace":"demo","name":"Foo","schema_version":1}}]}
  for roots in ["\{first},\{second}", "\{second},\{first},\{second}"] {
    let text =
      $|{"format_version":1,"namespace":"demo","declarations":[
      $|  {"name":"Foo","schema_version":1,"parameters":[],"kind":"struct","fields":[]},
      $|  {"name":"Wrap","schema_version":1,"parameters":["T"],"kind":"struct","fields":[]},
      $|  {"name":"Wrap_1_N_demo_Foo","schema_version":1,"parameters":[],"kind":"struct","fields":[]}
      $|],"roots":[\{roots}]}
    let parsed = @schema.parse_schema(text).unwrap()
    let graph = @schema.resolve_schema(@schema.merge_schemas([parsed]).unwrap()).unwrap()
    assert_true(graph.roots[0] != graph.roots[1])
    assert_true(@codegen.validate_source_names(graph) is Ok(_))
    match @codegen.generate_types_checked(graph) {
      Ok(_) =>
        fail("the two distinct roots have a colliding public adapter name")
      Err(reason) => {
        assert_eq(reason.code, "DescriptorConflict")
        assert_eq(reason.path, "roots")
        assert_eq(
          reason.message,
          "adapter name collision adapter_N_demo_Wrap_1_N_demo_Foo_1",
        )
      }
    }
  }
}

///|
test "reserved source types and shadowed type parameters fail before rendering" {
  for
    name in [
      "Byte", "Bytes", "BytesView", "Char", "StringView", "Float", "Int16", "Int32",
      "UInt", "UInt16", "UInt32", "UInt64", "Error", "FixedArray", "ReadOnlyArray",
      "FuncRef",
    ] {
    let text =
      $|{"format_version":1,"namespace":"shadow","declarations":[
      $|  {"name":"\{name}","kind":"struct","schema_version":1,"parameters":[],"fields":[]}
      $|],"roots":[{"builtin":"Int"}]}
    let input = @schema.parse_schema_source(text, "reserved.json").unwrap()
    let graph = @schema.resolve_schema(@schema.merge_schemas([input]).unwrap()).unwrap()
    match @codegen.generate_types_checked(graph) {
      Ok(_) => fail("reserved source type passed generation")
      Err(error) => {
        assert_eq(error.source, "reserved.json")
        assert_eq(error.path, "declarations[0]")
        assert_eq(error.code, "InvalidSchema")
      }
    }
  }
  for parameter in ["Box", "Event", "EventRepr", "Int32"] {
    let text =
      $|{"format_version":1,"namespace":"shadow","declarations":[
      $|  {"name":"Box","kind":"struct","schema_version":1,"parameters":["\{parameter}"],"fields":[]},
      $|  {"name":"Event","kind":"enum","schema_version":1,"parameters":[],"cases":[{"name":"Idle","id":1,"payload":{"kind":"unit"}}]}
      $|],"roots":[{"builtin":"Int"}]}
    let input = @schema.parse_schema_source(text, "parameter.json").unwrap()
    let graph = @schema.resolve_schema(@schema.merge_schemas([input]).unwrap()).unwrap()
    match @codegen.generate_types_checked(graph) {
      Ok(_) => fail("shadowing parameter passed generation")
      Err(error) => {
        assert_eq(error.source, "parameter.json")
        assert_eq(error.path, "declarations[0].parameters[0]")
        assert_eq(error.code, "InvalidSchema")
      }
    }
  }
}

///|
test "public render composes every block once using the same graph and FIFO" {
  let source =
    #|{"format_version":1,"namespace":"emit","declarations":[
    #|  {"name":"Node","kind":"struct","schema_version":2,"parameters":[],"fields":[
    #|    {"id":2,"name":"next","reflect":true,"type":{"builtin":"Option","args":[{"named":{"namespace":"emit","name":"Node","schema_version":2}}]}},
    #|    {"id":1,"name":"hidden","reflect":false,"type":{"builtin":"String"}}
    #|  ]}
    #|],"roots":[{"named":{"namespace":"emit","name":"Node","schema_version":2}},{"builtin":"Int"},{"builtin":"Int"}]}
  let parsed = @schema.parse_schema(source).unwrap()
  let graph = @schema.resolve_schema(@schema.merge_schemas([parsed]).unwrap()).unwrap()
  let references = @codegen.generated_reflect_refs(graph)
  let descriptors = @codegen.generated_descriptors(graph)
  let encoders = @codegen.generated_encode_functions(graph)
  let adapters = @codegen.generated_adapters(graph)
  let register = @codegen.generated_register(graph)
  assert_false(references.contains("BuiltinTag::String"))
  assert_false(descriptors.contains("hidden"))
  assert_true(descriptors.contains("next"))
  assert_true(encoders.contains("ctx.int(value)"))
  assert_true(encoders.contains("ctx.none("))
  assert_true(encoders.contains("value.next"))
  assert_false(encoders.contains("value.hidden"))
  assert_false(encoders.contains("ctx.string(value)"))
  assert_true(adapters.contains("adapter_N_emit_Node_2"))
  assert_true(register.contains("builder.add_batch([desc_"))
  let expected = [
      "// Generated by moonreflect-gen-mbt. DO NOT EDIT.", "", references, descriptors,
      encoders, adapters, register,
    ].join("\n") +
    "\n"
  assert_eq(@codegen.generated_reflect_source(graph), expected)
  assert_eq(@codegen.generated_reflect_source(graph), expected)
  assert_eq(@codegen.source_type_of_ref(graph.roots[0]), "Node")
  assert_eq(@codegen.source_type_of_ref(graph.roots[1]), "Int32")
}
