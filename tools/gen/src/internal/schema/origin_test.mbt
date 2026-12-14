///|
fn member_declaration(shape : String, member_type : String) -> String {
  let field = "{\"id\":1,\"name\":\"value\",\"type\":\{member_type}}"
  let members = match shape {
    "field" => "\"kind\":\"struct\",\"fields\":[\{field}]"
    "tuple" =>
      (
        $|"kind":"enum","cases":[{"id":1,"name":"Some","payload":{"kind":"tuple","items":[\{member_type}]}}]
      )
    _ =>
      (
        $|"kind":"enum","cases":[{"id":1,"name":"Some","payload":{"kind":"named","fields":[\{field}]}}]
      )
  }
  (
    $|{"format_version":1,"namespace":"test.origin","declarations":[
    $|  {"name":"Box","schema_version":1,"parameters":["T"],\{members}}
    $|],"roots":[]}
  )
}

///|
test "declaration origins survive cross-file validation and closed expansion" {
  let mut root_arg = "{\"builtin\":\"Int\"}"
  for _ in 0..<62 {
    root_arg = "{\"builtin\":\"Array\",\"args\":[\{root_arg}]}"
  }
  let root_text =
    $|{"format_version":1,"namespace":"test.root","declarations":[],"roots":[
    $|  {"named":{"namespace":"test.origin","name":"Box","schema_version":1},"args":[\{root_arg}]}
    $|]}
  let root = @schema.parse_schema_source(root_text, "roots.json").unwrap()
  let missing =
    #|{"named":{"namespace":"test.origin","name":"Missing","schema_version":1}}
  let deep =
    #|{"builtin":"Array","args":[{"builtin":"Option","args":[{"builtin":"Option","args":[{"param":"T"}]}]}]}
  for
    entry in [
      ("field", "declarations[0].fields[0].type"),
      ("tuple", "declarations[0].cases[0].payload.items[0]"),
      ("named", "declarations[0].cases[0].payload.fields[0].type"),
    ] {
    for source in ["models/box.json", ""] {
      let parse = fn(member_type : String) {
        let text = member_declaration(entry.0, member_type)
        if source.is_empty() {
          @schema.parse_schema(text).unwrap()
        } else {
          @schema.parse_schema_source(text, source).unwrap()
        }
      }
      let invalid = parse(missing)
      assert_eq(invalid.declarations[0].source, source)
      match @schema.merge_schemas([root, invalid]) {
        Err(err) => {
          assert_eq(err.code, "UnresolvedType")
          assert_eq(err.path, entry.1)
          assert_eq(err.source, invalid.declarations[0].source)
        }
        Ok(_) => fail("missing member type should fail validation")
      }
      let merged = @schema.merge_schemas([root, parse(deep)]).unwrap()
      assert_eq(merged.declarations[0].source, source)
      assert_eq(merged.root_sources[0], "roots.json")
      match @schema.resolve_schema(merged) {
        Err(err) => {
          assert_eq(err.code, "LimitExceeded")
          assert_eq(err.path, entry.1)
          assert_eq(err.source, merged.declarations[0].source)
        }
        Ok(_) => fail("65 argument edges should fail after substitution")
      }
    }
  }
}
