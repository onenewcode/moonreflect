///|
fn depth_schema(field_wrappers : Int32) -> @schema.SchemaSet {
  let mut root_arg = "{\"builtin\":\"Int\"}"
  for _ in 0..<61 {
    root_arg = "{\"builtin\":\"Array\",\"args\":[\{root_arg}]}"
  }
  let mut field_arg = "{\"param\":\"T\"}"
  for _ in 0..<field_wrappers {
    field_arg = "{\"builtin\":\"Option\",\"args\":[\{field_arg}]}"
  }
  let schema =
    $|{"format_version":1,"namespace":"test.depth","declarations":[
    $|  {"name":"Box","schema_version":1,"kind":"struct","parameters":["T"],"fields":[
    $|    {"id":1,"name":"value","type":{"builtin":"Result","args":[{"builtin":"Bool"},\{field_arg}]}}
    $|  ]}
    $|],"roots":[
    $|  {"named":{"namespace":"test.depth","name":"Box","schema_version":1},"args":[\{root_arg}]}
    $|]}
  @schema.merge_schemas([
    @schema.parse_schema_source(schema, "depth.json").unwrap(),
  ]).unwrap()
}

///|
test "resolver checks 64 and 65 closed argument edges after substitution" {
  let accepted = depth_schema(2)
  let closed = @schema.resolve_schema(accepted).unwrap()
  assert_eq(closed.instances.length(), 1)
  let field = closed.instances[0].fields[0].type_ref
  assert_eq(field.tag, "Result")
  assert_eq(field.args[0].tag, "Bool")
  assert_true(field.args[1].args[0].args[0] == closed.roots[0].args[0])
  let rejected = depth_schema(3)
  for _ in 0..<2 {
    match @schema.resolve_schema(rejected) {
      Err(err) => {
        assert_eq(err.code, "LimitExceeded")
        assert_eq(err.source, "depth.json")
        assert_eq(err.path, "declarations[0].fields[0].type")
        assert_eq(err.message, "type depth exceeds 64")
      }
      Ok(_) => fail("closed identity with 65 argument edges must fail")
    }
  }
  assert_true(
    @schema.resolve_schema(accepted).unwrap().roots[0] == closed.roots[0],
  )
}

///|
test "recursive worklist includes closed arguments and private payloads exactly once" {
  let text =
    $|{"format_version":1,"namespace":"cyclic","declarations":[
    $|  {"name":"Node","schema_version":1,"kind":"enum","parameters":[],"cases":[
    $|    {"id":1,"name":"Next","payload":{"kind":"tuple","items":[{"named":{"namespace":"cyclic","name":"Node","schema_version":1}}]}},
    $|    {"id":2,"name":"Other","reflect":false,"payload":{"kind":"named","fields":[
    $|      {"id":3,"name":"peer","type":{"named":{"namespace":"cyclic","name":"Other","schema_version":1}}}
    $|    ]}}
    $|  ]},
    $|  {"name":"Other","schema_version":1,"kind":"struct","parameters":[],"fields":[
    $|    {"id":4,"name":"back","type":{"named":{"namespace":"cyclic","name":"Node","schema_version":1}}}
    $|  ]},
    $|  {"name":"Unused","schema_version":1,"kind":"struct","parameters":[],"fields":[]}
    $|],"roots":[{"builtin":"Option","args":[{"named":{"namespace":"cyclic","name":"Node","schema_version":1}}]}]}
  let resolved = @schema.resolve_schema(
    @schema.merge_schemas([@schema.parse_schema(text).unwrap()]).unwrap(),
  ).unwrap()
  assert_eq(resolved.instances.length(), 2)
  assert_eq(resolved.instances[0].type_ref.name, "Node")
  assert_eq(resolved.instances[1].type_ref.name, "Other")
  assert_true(
    resolved.instances[1].fields[0].type_ref == resolved.roots[0].args[0],
  )
  let public_graph = @schema.public_instances(resolved)
  assert_eq(public_graph.length(), 1)
  assert_eq(public_graph[0].type_ref.name, "Node")
}

///|
test "unbounded generic expansion rejects at the originating edge on every retry" {
  let text =
    $|{"format_version":1,"namespace":"grow","declarations":[
    $|  {"name":"Grow","schema_version":1,"kind":"struct","parameters":["T"],"fields":[
    $|    {"id":1,"name":"next","type":{"named":{"namespace":"grow","name":"Grow","schema_version":1},"args":[{"builtin":"Array","args":[{"param":"T"}]}]}}
    $|  ]}
    $|],"roots":[{"named":{"namespace":"grow","name":"Grow","schema_version":1},"args":[{"builtin":"Int"}]}]}
  let schema = @schema.merge_schemas([
    @schema.parse_schema_source(text, "grow.json").unwrap(),
  ]).unwrap()
  for _ in 0..<2 {
    match @schema.resolve_schema(schema) {
      Ok(_) => fail("unbounded expansion must be rejected")
      Err(problem) => {
        assert_eq(problem.source, "grow.json")
        assert_eq(problem.path, "declarations[0].fields[0].type")
        assert_eq(problem.code, "LimitExceeded")
        assert_eq(problem.message, "type depth exceeds 64")
      }
    }
  }
}
