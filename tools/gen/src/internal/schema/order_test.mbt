///|
test "declarations and named references share namespace, name and numeric order" {
  let inputs : Array[@schema.ParsedSchema] = []
  for
    entry in [
      ("a.longer", "Alpha", 1),
      ("zz.last", "Alpha", 1),
      ("a.first", "ZuluX", 1),
      ("a.first", "Alpha", 2147483647),
      ("a.first", "Alpha", 10),
      ("a.first", "Alpha", 2),
    ] {
    let text =
      $|{"format_version":1,"namespace":"\{entry.0}","declarations":[
      $|  {"name":"\{entry.1}","schema_version":\{entry.2},"parameters":[],"kind":"struct","fields":[]}
      $|],"roots":[
      $|  {"named":{"namespace":"\{entry.0}","name":"\{entry.1}","schema_version":\{entry.2}}}
      $|]}
    inputs.push(@schema.parse_schema(text).unwrap())
  }
  let resolved = @schema.resolve_schema(@schema.merge_schemas(inputs).unwrap()).unwrap()
  let normalized = @schema.ordered_declarations(resolved)
  assert_eq(normalized.length(), inputs.length())
  for index, declaration in normalized {
    let original = resolved.declarations[inputs.length() - 1 - index]
    assert_eq(declaration.ns, original.ns)
    assert_eq(declaration.name, original.name)
    assert_eq(declaration.schema_version, original.schema_version)
  }
  for left in 0..<inputs.length() {
    for right in 0..<inputs.length() {
      let declaration = @schema.compare_declarations(
        resolved.declarations[left],
        resolved.declarations[right],
      )
      let reference = @schema.compare_type_refs(
        resolved.roots[left],
        resolved.roots[right],
      )
      assert_eq(declaration < 0, left > right)
      assert_eq(declaration == 0, left == right)
      assert_eq(declaration > 0, left < right)
      assert_eq(reference, declaration)
    }
  }
  let canonical = @schema.canonical_ir_text(resolved)
  inputs.rev_in_place()
  let reversed = @schema.resolve_schema(@schema.merge_schemas(inputs).unwrap()).unwrap()
  assert_eq(@schema.canonical_ir_text(reversed), canonical)
  assert_eq(resolved.declarations[0].ns, "a.longer")
  assert_eq(resolved.roots[0].ns, "a.longer")
}

///|
test "normalized IR preserves parameter, argument and payload order without diagnostic metadata" {
  let source =
    #|{"format_version":1,"namespace":"norm","declarations":[
    #|  {"name":"Pair","kind":"enum","schema_version":3,"parameters":["Z","A"],"cases":[
    #|    {"id":3,"name":"Named","payload":{"kind":"named","fields":[
    #|      {"id":8,"name":"last","type":{"param":"Z"},"reflect":false},
    #|      {"id":1,"name":"first","type":{"param":"A"},"reflect":true}
    #|    ]}},
    #|    {"id":2,"name":"Tuple","payload":{"kind":"tuple","items":[{"param":"Z"},{"param":"A"}]}},
    #|    {"id":1,"name":"Unit","payload":{"kind":"unit"},"reflect":false}
    #|  ]}
    #|],"roots":[{"named":{"namespace":"norm","name":"Pair","schema_version":3},"args":[{"builtin":"String"},{"builtin":"Int"}]}]}
  let resolve = fn(text : String, label : String) {
    @schema.resolve_schema(
      @schema.merge_schemas([@schema.parse_schema_source(text, label).unwrap()]).unwrap(),
    ).unwrap()
  }
  let graph = resolve(source, "one.json")
  let declarations = @schema.ordered_declarations(graph)
  assert_eq(declarations[0].parameters[:].to_owned(), ["Z", "A"])
  assert_eq(declarations[0].cases[:].map(fn(item) { item.id }), [3, 2, 1])
  let canonical = @schema.canonical_ir_text(graph)
  assert_false(canonical.contains("one.json"))
  assert_eq(canonical, @schema.canonical_ir_text(resolve(source, "two.json")))
  assert_true(canonical.contains("\"parameters\":[\"Z\",\"A\"]"))
  assert_true(
    canonical.contains("\"items\":[{\"param\":\"Z\"},{\"param\":\"A\"}]"),
  )
  assert_true(
    canonical.contains(
      "\"args\":[{\"builtin\":\"String\"},{\"builtin\":\"Int\"}]",
    ),
  )
  let swapped = source.replace(
    old="{\"param\":\"Z\"},{\"param\":\"A\"}",
    new="{\"param\":\"A\"},{\"param\":\"Z\"}",
  )
  assert_not_eq(
    canonical,
    @schema.canonical_ir_text(resolve(swapped, "one.json")),
  )
  let exposed = source.replace(old="\"reflect\":false", new="\"reflect\":true")
  assert_not_eq(
    canonical,
    @schema.canonical_ir_text(resolve(exposed, "one.json")),
  )
}
