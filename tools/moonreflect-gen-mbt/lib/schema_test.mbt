///|
fn is_error(result : Result[@lib.ParsedSchema, @lib.SchemaError]) -> Bool {
  match result {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "minimal schema skeleton parses" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
  match @lib.parse_schema(text) {
    Ok(schema) => assert_eq(schema.ns, "example.model")
    Err(_) => fail("schema should parse")
  }
}

///|
test "empty roots are allowed per file but rejected in the merged set" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[]}"
  let parsed = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("empty per-file roots must parse")
  }
  assert_true(is_set_error(@lib.merge_schemas([parsed])))
}

///|
test "duplicate JSON keys are rejected" {
  let text = "{\"format_version\":1,\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
  assert_true(is_error(@lib.parse_schema(text)))
}

///|
test "null declarations and roots are rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[null],\"roots\":[null]}"
  assert_true(is_error(@lib.parse_schema(text)))
}

///|
test "schema roots must be valid type expressions" {
  let missing_arg = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Array\"}]}"
  assert_true(is_error(@lib.parse_schema(missing_arg)))
  let unknown = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Unknown\"}]}"
  assert_true(is_error(@lib.parse_schema(unknown)))
}

///|
test "named and parameter type expressions parse" {
  let named = @lib.parse_type_expr(
    parse_json(
      "{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"param\":\"T\"}]}",
    ),
    "named",
  )
  match named {
    Ok(expr) => {
      assert_eq(expr.form, "named")
      assert_eq(expr.name, "Box")
      assert_eq(expr.args[0].parameter, "T")
    }
    Err(_) => fail("named type should parse")
  }
}

///|
test "named type expression rejects invalid keys" {
  let bad_namespace = "{\"named\":{\"namespace\":\"Example.Model\",\"name\":\"Box\",\"schema_version\":1}}"
  assert_true(
    is_type_error(@lib.parse_type_expr(parse_json(bad_namespace), "named")),
  )
  let bad_version = "{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":0}}"
  assert_true(
    is_type_error(@lib.parse_type_expr(parse_json(bad_version), "named")),
  )
}

///|
fn parse_json(text : String) -> @json.Json raise @json.ParseError {
  @json.parse(text)
}

///|
test "builtin type expressions parse with exact arity" {
  let int = @lib.parse_type_expr(parse_json("{\"builtin\":\"Int\"}"), "int")
  match int {
    Ok(expr) => assert_eq(expr.tag, "Int")
    Err(_) => fail("Int should parse")
  }
  let array = @lib.parse_type_expr(
    parse_json("{\"builtin\":\"Array\",\"args\":[{\"builtin\":\"Int\"}]}"),
    "array",
  )
  match array {
    Ok(expr) => assert_eq(expr.args.length(), 1)
    Err(_) => fail("Array[Int] should parse")
  }
}

///|
test "builtin type expressions reject arity errors and multiple forms" {
  assert_true(
    is_type_error(
      @lib.parse_type_expr(parse_json("{\"builtin\":\"Array\"}"), "array"),
    ),
  )
  assert_true(
    is_type_error(
      @lib.parse_type_expr(
        parse_json("{\"builtin\":\"Int\",\"param\":\"T\"}"),
        "multiple",
      ),
    ),
  )
}

///|
fn is_type_error(result : Result[@lib.TypeExpr, @lib.SchemaError]) -> Bool {
  match result {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "declarations with fields and enum payloads parse" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Ready\",\"payload\":{\"kind\":\"unit\"},\"reflect\":true},{\"id\":2,\"name\":\"Count\",\"payload\":{\"kind\":\"tuple\",\"items\":[{\"builtin\":\"Int\"}]},\"reflect\":true},{\"id\":3,\"name\":\"Label\",\"payload\":{\"kind\":\"named\",\"fields\":[{\"id\":1,\"name\":\"text\",\"type\":{\"builtin\":\"String\"},\"reflect\":true}]},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  match @lib.parse_schema(text) {
    Ok(schema) => {
      assert_eq(schema.declarations.length(), 2)
      assert_eq(schema.declarations[0].fields[0].name, "id")
      assert_eq(schema.declarations[1].cases.length(), 3)
    }
    Err(_) => fail("declarations should parse")
  }
}

///|
test "duplicate declaration fields are rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true},{\"id\":1,\"name\":\"other\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  assert_true(is_error(@lib.parse_schema(text)))
}

///|
test "fractional and exponent JSON numbers are rejected as ids" {
  let base = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":%s,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let fraction = base.replace(old="%s", new="1.0")
  let exponent = base.replace(old="%s", new="1e0")
  assert_true(is_error(@lib.parse_schema(fraction)))
  assert_true(is_error(@lib.parse_schema(exponent)))
}

///|
test "MoonBit keywords are rejected in source names" {
  let field_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"let\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  assert_true(is_error(@lib.parse_schema(field_text)))
  let decl_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Self\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Self\",\"schema_version\":1}}]}"
  assert_true(is_error(@lib.parse_schema(decl_text)))
}

///|
test "named payload duplicate members are rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"One\",\"payload\":{\"kind\":\"named\",\"fields\":[{\"id\":1,\"name\":\"a\",\"type\":{\"builtin\":\"Int\"}},{\"id\":1,\"name\":\"b\",\"type\":{\"builtin\":\"Int\"}}]}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Event\",\"schema_version\":1}}]}"
  assert_true(is_error(@lib.parse_schema(text)))
}

///|
test "unbound parameters in roots and fields are rejected" {
  let root_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"param\":\"T\"}]}"
  assert_true(is_error(@lib.parse_schema(root_text)))
  let field_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"param\":\"T\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  assert_true(is_error(@lib.parse_schema(field_text)))
}

///|
test "duplicate declaration TypeKeys are rejected" {
  let decl = "{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}"
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[\{decl},\{decl}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1}}]}"
  assert_true(is_error(@lib.parse_schema(text)))
}

///|
fn is_set_error(result : Result[@lib.SchemaSet, @lib.SchemaError]) -> Bool {
  match result {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "schema set resolves named roots and arity" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"Int\"}]}]}"
  let parsed = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  match @lib.merge_schemas([parsed]) {
    Ok(schema) => assert_eq(schema.declarations.length(), 1)
    Err(_) => fail("schema set should resolve")
  }
  let missing_arg = text.replace(
    old=",\"args\":[{\"builtin\":\"Int\"}]",
    new="",
  )
  let bad = match @lib.parse_schema(missing_arg) {
    Ok(value) => value
    Err(_) => fail("schema should parse before arity check")
  }
  assert_true(is_set_error(@lib.merge_schemas([bad])))
}

///|
test "schema set rejects unresolved named roots" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Missing\",\"schema_version\":1}}]}"
  let parsed = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("syntax should parse")
  }
  assert_true(is_set_error(@lib.merge_schemas([parsed])))
}

///|
test "schema set rejects duplicate declarations across files" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1}}]}"
  let first = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("first schema should parse")
  }
  let second = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("second schema should parse")
  }
  assert_true(is_set_error(@lib.merge_schemas([first, second])))
}

///|
fn declaration_json(name : String) -> String {
  "{\"name\":\"\{name}\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}"
}

///|
fn schema_with_declarations(count : Int32, prefix : String) -> String {
  let parts : Array[String] = []
  for i in 0..<count {
    parts.push(declaration_json(prefix + i.to_string()))
  }
  "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[\{parts.join(",")}],\"roots\":[]}"
}

///|
test "merged declaration total enforces the limit" {
  let first = match @lib.parse_schema(schema_with_declarations(5000, "A")) {
    Ok(value) => value
    Err(_) => fail("first batch should parse")
  }
  let second = match @lib.parse_schema(schema_with_declarations(5000, "B")) {
    Ok(value) => value
    Err(_) => fail("second batch should parse")
  }
  assert_true(is_set_error(@lib.merge_schemas([first, second])))
  let exact = match @lib.parse_schema(schema_with_declarations(5000, "C")) {
    Ok(value) => value
    Err(_) => fail("exact batch should parse")
  }
  assert_true(is_set_error(@lib.merge_schemas([second, exact])))
}

///|
test "closed instances resolve generic fields and recursion" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"}}]},{\"name\":\"Node\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"next\",\"type\":{\"builtin\":\"Option\",\"args\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Node\",\"schema_version\":1}}]}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"Int\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Node\",\"schema_version\":1}}]}"
  let parsed = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  let set = match @lib.merge_schemas([parsed]) {
    Ok(value) => value
    Err(_) => fail("schema set should validate")
  }
  match @lib.resolve_schema(set) {
    Ok(schema) => {
      assert_eq(schema.instances.length(), 2)
      assert_eq(schema.roots.length(), 2)
      assert_eq(schema.instances[0].fields.length(), 1)
    }
    Err(_) => fail("instances should resolve")
  }
}

///|
test "unresolved named roots fail resolution" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Missing\",\"schema_version\":1}}]}"
  let parsed = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  assert_true(is_set_error(@lib.merge_schemas([parsed])))
}

///|
test "normalized IR is deterministic and includes roots/instances" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let parsed = match @lib.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  let set = match @lib.merge_schemas([parsed]) {
    Ok(value) => value
    Err(_) => fail("schema set should validate")
  }
  let resolved = match @lib.resolve_schema(set) {
    Ok(value) => value
    Err(_) => fail("schema should resolve")
  }
  let first = @lib.normalized_ir(resolved).stringify()
  let second = @lib.normalized_ir(resolved).stringify()
  assert_eq(first, second)
  assert_true(first.contains("\"roots\""))
  assert_true(first.contains("\"instances\""))
}

///|
test "generated source types are deterministic and private" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"}}]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Ready\",\"payload\":{\"kind\":\"unit\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let parsed = @lib.parse_schema(text).unwrap()
  let set = @lib.merge_schemas([parsed]).unwrap()
  let resolved = @lib.resolve_schema(set).unwrap()
  let first = @lib.generated_types(resolved)
  let second = @lib.generated_types(resolved)
  assert_eq(first, second)
  assert_true(first.contains("pub struct User"))
  assert_true(first.contains("priv id : Int32"))
  assert_true(first.contains("priv enum EventRepr"))
}

///|
test "generated reflect refs and register are deterministic" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let parsed = @lib.parse_schema(text).unwrap()
  let set = @lib.merge_schemas([parsed]).unwrap()
  let resolved = @lib.resolve_schema(set).unwrap()
  let refs = @lib.generated_reflect_refs(resolved)
  assert_true(
    refs.contains("fn ref_") && refs.contains("User"),
  )
  assert_true(refs.contains("@core.TypeRef::builtin(@core.BuiltinTag::Int"))
  let register = @lib.generated_register(resolved)
  assert_true(register.contains("builder.add_batch([") && register.contains("desc_"))
}

///|
fn resolve_text(text : String) -> @lib.ResolvedSchema {
  let parsed = @lib.parse_schema(text).unwrap()
  let set = @lib.merge_schemas([parsed]).unwrap()
  @lib.resolve_schema(set).unwrap()
}

///|
test "generic refs mangle arguments and enum payloads are generated" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"},\"reflect\":true}]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Count\",\"payload\":{\"kind\":\"tuple\",\"items\":[{\"builtin\":\"Int\"}]},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"Int\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"String\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Event\",\"schema_version\":1}}]}"
  let resolved = resolve_text(text)
  let refs = @lib.generated_reflect_refs(resolved)
  assert_true(refs.contains("Box") && refs.contains("Int"))
  assert_true(refs.contains("String"))
  assert_true(refs.contains("builtin(@core.BuiltinTag::Int"))
  let descriptors = @lib.generated_descriptors(resolved)
  assert_true(descriptors.contains("@core.CasePayload::tuple"))
}

///|
test "hidden-only types are not registered" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Secret\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"token\",\"type\":{\"builtin\":\"String\"}}]},{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true},{\"id\":2,\"name\":\"secret\",\"type\":{\"named\":{\"namespace\":\"example.model\",\"name\":\"Secret\",\"schema_version\":1}},\"reflect\":false}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let resolved = resolve_text(text)
  let register = @lib.generated_register(resolved)
  assert_eq(register.split("desc_").count(), 2)
}

///|
test "declaration order does not change generated types" {
  let a = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"A\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"B\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"A\",\"schema_version\":1}}]}"
  let b = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"B\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"A\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"A\",\"schema_version\":1}}]}"
  assert_eq(@lib.generated_types(resolve_text(a)), @lib.generated_types(resolve_text(b)))
}

///|
test "empty struct factory is valid" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Empty\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Empty\",\"schema_version\":1}}]}"
  let generated = @lib.generated_types(resolve_text(text))
  assert_true(generated.contains("pub fn Empty::new() -> Empty"))
  assert_false(generated.contains("{" + " , }"))
}

///|
fn types_error(schema : @lib.ResolvedSchema) -> Bool {
  match @lib.generate_types_checked(schema) {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "duplicate source type names are rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"User\",\"schema_version\":2,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  assert_true(types_error(resolve_text(text)))
}

///|
test "representation name collision is rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"EventRepr\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Ready\",\"payload\":{\"kind\":\"unit\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Event\",\"schema_version\":1}}]}"
  assert_true(types_error(resolve_text(text)))
}

///|
test "generic argument identity is exposed in registry" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Secret\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"},\"reflect\":false}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Secret\",\"schema_version\":1}}]}]}"
  let resolved = resolve_text(text)
  let register = @lib.generated_register(resolved)
  assert_true(register.split("desc_").count() > 1)
}

///|
test "namespace encoding is injective" {
  let make = fn(ns : String) -> String {
    let text = "{\"format_version\":1,\"namespace\":\"\{ns}\",\"declarations\":[{\"name\":\"T\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"\{ns}\",\"name\":\"T\",\"schema_version\":1}}]}"
    let resolved = resolve_text(text)
    @lib.generated_reflect_refs(resolved)
  }
  assert_not_eq(make("a.b"), make("a_b"))
}

///|
test "generated reflect source contains descriptors and registration" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let source = @lib.generated_reflect_source(resolve_text(text))
  assert_true(source.contains("@core.TypeDesc::structure"))
  assert_true(source.contains("pub fn register"))
  assert_eq(@lib.generated_reflect_source(resolve_text(text)), source)
}
