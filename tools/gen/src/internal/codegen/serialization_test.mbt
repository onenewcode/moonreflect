///|
fn complex_graph(
  reverse : Bool,
  repeat : Bool,
  swap_members : Bool,
) -> @schema.ResolvedSchema {
  let pair =
    #|{"named":{"name":"Pair","namespace":"family","schema_version":8},"args":[{"builtin":"String"},{"builtin":"Int"}]}
  let event =
    #|{"named":{"name":"Event","namespace":"event","schema_version":3}}
  let roots = if reverse { [event, pair] } else { [pair, event] }
  if repeat {
    roots.push(pair)
    roots.push(event)
  }
  let first =
    #|{"id":6,"name":"first","reflect":true,"type":{"param":"Left"}}
  let second =
    #|{"id":2,"name":"second","reflect":true,"type":{"param":"Right"}}
  let fields = if swap_members { [second, first] } else { [first, second] }
  let family =
    $|{"name":"Pair","schema_version":8,"parameters":["Left","Right"],"kind":"struct","fields":[
    $|  \{fields.join(",")},{"id":7,"name":"event","reflect":true,"type":{"builtin":"Option","args":[\{event}]}}
    $|]}
  let private_type =
    #|{"name":"Secret","schema_version":1,"parameters":[],"kind":"struct","fields":[]}
  let declarations = if reverse {
    [private_type, family]
  } else {
    [family, private_type]
  }
  let sources =
    $|{"format_version":1,"namespace":"family","declarations":[\{declarations.join(",")}],"roots":[\{roots.join(",")}]}
  let events =
    $|{"roots":[\{event}],"declarations":[
    $|  {"name":"Event","kind":"enum","schema_version":3,"parameters":[],"cases":[
    $|    {"id":5,"name":"Ready","reflect":true,"payload":{"kind":"unit"}},
    $|    {"id":4,"name":"Tuple","reflect":true,"payload":{"kind":"tuple","items":[\{pair},{"builtin":"Bool"}]}},
    $|    {"id":9,"name":"Named","reflect":true,"payload":{"kind":"named","fields":[
    $|      {"id":8,"name":"visible","reflect":true,"type":{"builtin":"Int64"}},
    $|      {"id":3,"name":"private_value","reflect":false,"type":{"named":{"name":"Secret","namespace":"family","schema_version":1}}}
    $|    ]}}
    $|  ]}
    $|],"namespace":"event","format_version":1}
  let family_file = @schema.parse_schema_source(sources, "family.json").unwrap()
  let event_file = @schema.parse_schema_source(events, "event.json").unwrap()
  let files = if reverse {
    [event_file, family_file]
  } else {
    [family_file, event_file]
  }
  @schema.resolve_schema(@schema.merge_schemas(files).unwrap()).unwrap()
}

///|
test "file and root permutations preserve recursive generic IR and complete output bytes" {
  let graph = complex_graph(false, false, false)
  let canonical = @schema.canonical_ir_text(graph)
  let types = @codegen.generate_types_checked(graph).unwrap()
  let reflect = @codegen.generated_reflect_source(graph)
  assert_eq(graph.instances.length(), 3)
  assert_eq(graph.ordered_roots.length(), 2)
  assert_eq(@schema.public_instances(graph).length(), 2)
  assert_true(types.contains("pub struct Secret"))
  assert_true(types.contains("outside the public graph of the selected roots"))
  assert_true(reflect.contains("Named(v0, _)"))
  assert_true(reflect.contains("(v0, c0)"))
  assert_true(reflect.contains("@core.FieldDesc::new(8, \"visible\""))
  assert_false(reflect.contains("_hidden_1"))
  assert_false(reflect.contains("private_value"))
  assert_false(reflect.contains("(private_value, c"))
  assert_false(@codegen.generated_descriptors(graph).contains("private_value"))
  assert_false(@codegen.generated_reflect_refs(graph).contains("Secret"))
  assert_true(reflect.contains("ctx.enum_named("))
  assert_true(reflect.contains("ctx.enum_tuple("))
  assert_true(canonical.contains("\"parameters\":[\"Left\",\"Right\"]"))
  assert_true(canonical.contains("\"name\":\"private_value\""))
  for flags in [(false, true), (true, false), (true, true)] {
    let variant = complex_graph(flags.0, flags.1, false)
    assert_eq(@schema.canonical_ir_text(variant), canonical)
    assert_eq(@schema.canonical_json(@schema.normalized_ir(variant)), canonical)
    assert_eq(@codegen.generate_types_checked(variant).unwrap(), types)
    assert_eq(@codegen.generated_reflect_source(variant), reflect)
  }
  let changed = complex_graph(true, true, true)
  assert_not_eq(@schema.canonical_ir_text(changed), canonical)
  assert_not_eq(@codegen.generate_types_checked(changed).unwrap(), types)
  assert_not_eq(@codegen.generated_reflect_source(changed), reflect)
}

///|
test "hidden fields and cases are omitted from source reads and payload bindings" {
  let text =
    #|{"format_version":1,"namespace":"hidden","declarations":[
    #|  {"name":"Private","kind":"struct","schema_version":1,"parameters":[],"fields":[
    #|    {"id":1,"name":"secret","type":{"builtin":"String"}}
    #|  ]},
    #|  {"name":"Event","kind":"enum","schema_version":1,"parameters":[],"cases":[
    #|    {"id":1,"name":"Tuple","payload":{"kind":"tuple","items":[{"builtin":"Bool"},{"builtin":"Int"}]}},
    #|    {"id":2,"name":"Named","payload":{"kind":"named","fields":[{"id":1,"name":"s","type":{"builtin":"Int"}}]}},
    #|    {"id":3,"name":"Empty","payload":{"kind":"named","fields":[]}},
    #|    {"id":4,"name":"Visible","reflect":true,"payload":{"kind":"named","fields":[
    #|      {"id":1,"name":"secret","type":{"builtin":"Int"}},
    #|      {"id":2,"name":"shown","reflect":true,"type":{"builtin":"Int"}}
    #|    ]}}
    #|  ]}
    #|],"roots":[{"named":{"name":"Private","namespace":"hidden","schema_version":1}},
    #|           {"named":{"name":"Event","namespace":"hidden","schema_version":1}}]}
  let parsed = @schema.parse_schema(text).unwrap()
  let graph = @schema.resolve_schema(@schema.merge_schemas([parsed]).unwrap()).unwrap()
  let output = @codegen.generated_reflect_source(graph)
  assert_true(@codegen.generated_types(graph).contains("priv secret : String"))
  assert_false(output.contains("secret"))
  assert_true(
    output.contains("EventRepr::Tuple(_, _) => ctx.projection_unavailable()"),
  )
  assert_true(
    output.contains("EventRepr::Named(_) => ctx.projection_unavailable()"),
  )
  assert_true(
    output.contains("EventRepr::Empty => ctx.projection_unavailable()"),
  )
  assert_true(output.contains("EventRepr::Visible(_, v1)"))
  assert_true(output.contains("(v1, c1)"))
}

///|
test "canonical JSON orders nested objects and preserves array and escaped text bytes" {
  let expected =
    #|{"a":[{"b":true,"qq":2},"a\n\"b\\c",[],{}],"z":false,"aa":null}
  assert_eq(
    @schema.canonical_json({
      "z": false,
      "aa": Json::null(),
      "a": [{ "qq": 2, "b": true }, "a\n\"b\\c", [], {}],
    }),
    expected,
  )
}
