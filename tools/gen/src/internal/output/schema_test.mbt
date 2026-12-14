///|
fn is_error(result : Result[@schema.ParsedSchema, @schema.SchemaError]) -> Bool {
  match result {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "minimal schema skeleton parses" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
  match @schema.parse_schema(text) {
    Ok(schema) => assert_eq(schema.ns, "example.model")
    Err(_) => fail("schema should parse")
  }
}

///|
test "empty roots are allowed per file but rejected in the merged set" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[]}"
  let parsed = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("empty per-file roots must parse")
  }
  assert_true(is_set_error(@schema.merge_schemas([parsed])))
}

///|
test "duplicate JSON keys are rejected" {
  let text = "{\"format_version\":1,\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
  assert_true(is_error(@schema.parse_schema(text)))
}

///|
test "null declarations and roots are rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[null],\"roots\":[null]}"
  assert_true(is_error(@schema.parse_schema(text)))
}

///|
test "schema roots must be valid type expressions" {
  let missing_arg = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Array\"}]}"
  assert_true(is_error(@schema.parse_schema(missing_arg)))
  let unknown = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Unknown\"}]}"
  assert_true(is_error(@schema.parse_schema(unknown)))
}

///|
test "named and parameter type expressions parse" {
  let named = @schema.parse_type_expr(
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
    is_type_error(@schema.parse_type_expr(parse_json(bad_namespace), "named")),
  )
  let bad_version = "{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":0}}"
  assert_true(
    is_type_error(@schema.parse_type_expr(parse_json(bad_version), "named")),
  )
}

///|
fn parse_json(text : String) -> @json.Json raise @json.ParseError {
  @json.parse(text)
}

///|
test "builtin type expressions parse with exact arity" {
  let int = @schema.parse_type_expr(parse_json("{\"builtin\":\"Int\"}"), "int")
  match int {
    Ok(expr) => assert_eq(expr.tag, "Int")
    Err(_) => fail("Int should parse")
  }
  let array = @schema.parse_type_expr(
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
      @schema.parse_type_expr(parse_json("{\"builtin\":\"Array\"}"), "array"),
    ),
  )
  assert_true(
    is_type_error(
      @schema.parse_type_expr(
        parse_json("{\"builtin\":\"Int\",\"param\":\"T\"}"),
        "multiple",
      ),
    ),
  )
}

///|
fn is_type_error(
  result : Result[@schema.TypeExpr, @schema.SchemaError],
) -> Bool {
  match result {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "declarations with fields and enum payloads parse" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Ready\",\"payload\":{\"kind\":\"unit\"},\"reflect\":true},{\"id\":2,\"name\":\"Count\",\"payload\":{\"kind\":\"tuple\",\"items\":[{\"builtin\":\"Int\"}]},\"reflect\":true},{\"id\":3,\"name\":\"Label\",\"payload\":{\"kind\":\"named\",\"fields\":[{\"id\":1,\"name\":\"text\",\"type\":{\"builtin\":\"String\"},\"reflect\":true}]},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  match @schema.parse_schema(text) {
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
  assert_true(is_error(@schema.parse_schema(text)))
}

///|
test "fractional and exponent JSON numbers are rejected as ids" {
  let base = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":%s,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let fraction = base.replace(old="%s", new="1.0")
  let exponent = base.replace(old="%s", new="1e0")
  assert_true(is_error(@schema.parse_schema(fraction)))
  assert_true(is_error(@schema.parse_schema(exponent)))
}

///|
test "MoonBit keywords are rejected in source names" {
  let field_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"let\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  assert_true(is_error(@schema.parse_schema(field_text)))
  let decl_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Self\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Self\",\"schema_version\":1}}]}"
  assert_true(is_error(@schema.parse_schema(decl_text)))
}

///|
test "named payload duplicate members are rejected" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"One\",\"payload\":{\"kind\":\"named\",\"fields\":[{\"id\":1,\"name\":\"a\",\"type\":{\"builtin\":\"Int\"}},{\"id\":1,\"name\":\"b\",\"type\":{\"builtin\":\"Int\"}}]}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Event\",\"schema_version\":1}}]}"
  assert_true(is_error(@schema.parse_schema(text)))
}

///|
test "unbound parameters in roots and fields are rejected" {
  let root_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"param\":\"T\"}]}"
  assert_true(is_error(@schema.parse_schema(root_text)))
  let field_text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"param\":\"T\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  assert_true(is_error(@schema.parse_schema(field_text)))
}

///|
test "duplicate declaration TypeKeys are rejected" {
  let decl = "{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}"
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[\{decl},\{decl}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1}}]}"
  assert_true(is_error(@schema.parse_schema(text)))
}

///|
fn is_set_error(
  result : Result[@schema.SchemaSet, @schema.SchemaError],
) -> Bool {
  match result {
    Ok(_) => false
    Err(_) => true
  }
}

///|
test "schema set resolves named roots and arity" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"Int\"}]}]}"
  let parsed = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  match @schema.merge_schemas([parsed]) {
    Ok(schema) => assert_eq(schema.declarations.length(), 1)
    Err(_) => fail("schema set should resolve")
  }
  let missing_arg = text.replace(
    old=",\"args\":[{\"builtin\":\"Int\"}]",
    new="",
  )
  let bad = match @schema.parse_schema(missing_arg) {
    Ok(value) => value
    Err(_) => fail("schema should parse before arity check")
  }
  assert_true(is_set_error(@schema.merge_schemas([bad])))
}

///|
test "schema set rejects unresolved named roots" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Missing\",\"schema_version\":1}}]}"
  let parsed = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("syntax should parse")
  }
  assert_true(is_set_error(@schema.merge_schemas([parsed])))
}

///|
test "schema set rejects duplicate declarations across files" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1}}]}"
  let first = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("first schema should parse")
  }
  let second = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("second schema should parse")
  }
  assert_true(is_set_error(@schema.merge_schemas([first, second])))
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
  let first = match @schema.parse_schema(schema_with_declarations(5000, "A")) {
    Ok(value) => value
    Err(_) => fail("first batch should parse")
  }
  let second = match @schema.parse_schema(schema_with_declarations(5000, "B")) {
    Ok(value) => value
    Err(_) => fail("second batch should parse")
  }
  assert_true(is_set_error(@schema.merge_schemas([first, second])))
  let exact = match @schema.parse_schema(schema_with_declarations(5000, "C")) {
    Ok(value) => value
    Err(_) => fail("exact batch should parse")
  }
  assert_true(is_set_error(@schema.merge_schemas([second, exact])))
}

///|
test "closed instances resolve generic fields and recursion" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"}}]},{\"name\":\"Node\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"next\",\"type\":{\"builtin\":\"Option\",\"args\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Node\",\"schema_version\":1}}]}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"Int\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Node\",\"schema_version\":1}}]}"
  let parsed = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  let set = match @schema.merge_schemas([parsed]) {
    Ok(value) => value
    Err(_) => fail("schema set should validate")
  }
  match @schema.resolve_schema(set) {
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
  let parsed = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  assert_true(is_set_error(@schema.merge_schemas([parsed])))
}

///|
test "normalized IR is deterministic and includes roots/instances" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let parsed = match @schema.parse_schema(text) {
    Ok(value) => value
    Err(_) => fail("schema should parse")
  }
  let set = match @schema.merge_schemas([parsed]) {
    Ok(value) => value
    Err(_) => fail("schema set should validate")
  }
  let resolved = match @schema.resolve_schema(set) {
    Ok(value) => value
    Err(_) => fail("schema should resolve")
  }
  let first = @schema.normalized_ir(resolved).stringify()
  let second = @schema.normalized_ir(resolved).stringify()
  assert_eq(first, second)
  assert_true(first.contains("\"roots\""))
  assert_true(first.contains("\"instances\""))
}

///|
test "generated source types are deterministic and private" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"}}]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Ready\",\"payload\":{\"kind\":\"unit\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let parsed = @schema.parse_schema(text).unwrap()
  let set = @schema.merge_schemas([parsed]).unwrap()
  let resolved = @schema.resolve_schema(set).unwrap()
  let first = @codegen.generated_types(resolved)
  let second = @codegen.generated_types(resolved)
  assert_eq(first, second)
  assert_true(first.contains("pub struct User"))
  assert_true(first.contains("priv id : Int32"))
  assert_true(first.contains("priv enum EventRepr"))
}

///|
test "generated reflect refs and register are deterministic" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let parsed = @schema.parse_schema(text).unwrap()
  let set = @schema.merge_schemas([parsed]).unwrap()
  let resolved = @schema.resolve_schema(set).unwrap()
  let refs = @codegen.generated_reflect_refs(resolved)
  assert_true(refs.contains("fn ref_") && refs.contains("User"))
  assert_true(refs.contains("@core.TypeRef::builtin(@core.BuiltinTag::Int"))
  let register = @codegen.generated_register(resolved)
  assert_true(
    register.contains("builder.add_batch([") && register.contains("desc_"),
  )
}

///|
fn resolve_text(text : String) -> @schema.ResolvedSchema {
  let parsed = @schema.parse_schema(text).unwrap()
  let set = @schema.merge_schemas([parsed]).unwrap()
  @schema.resolve_schema(set).unwrap()
}

///|
test "generic refs mangle arguments and enum payloads are generated" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"},\"reflect\":true}]},{\"name\":\"Event\",\"schema_version\":1,\"parameters\":[],\"kind\":\"enum\",\"cases\":[{\"id\":1,\"name\":\"Count\",\"payload\":{\"kind\":\"tuple\",\"items\":[{\"builtin\":\"Int\"}]},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"Int\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"String\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Event\",\"schema_version\":1}}]}"
  let resolved = resolve_text(text)
  let refs = @codegen.generated_reflect_refs(resolved)
  assert_true(refs.contains("Box") && refs.contains("Int"))
  assert_true(refs.contains("String"))
  assert_true(refs.contains("builtin(@core.BuiltinTag::Int"))
  let descriptors = @codegen.generated_descriptors(resolved)
  assert_true(descriptors.contains("@core.CasePayload::tuple"))
}

///|
test "hidden-only types are not registered" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Secret\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"token\",\"type\":{\"builtin\":\"String\"}}]},{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true},{\"id\":2,\"name\":\"secret\",\"type\":{\"named\":{\"namespace\":\"example.model\",\"name\":\"Secret\",\"schema_version\":1}},\"reflect\":false}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let resolved = resolve_text(text)
  let register = @codegen.generated_register(resolved)
  assert_eq(register.split("desc_").count(), 2)
}

///|
test "declaration order does not change generated types" {
  let a = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"A\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"B\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"A\",\"schema_version\":1}}]}"
  let b = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"B\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"A\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"A\",\"schema_version\":1}}]}"
  assert_eq(
    @codegen.generated_types(resolve_text(a)),
    @codegen.generated_types(resolve_text(b)),
  )
}

///|
test "empty struct factory is valid" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Empty\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Empty\",\"schema_version\":1}}]}"
  let generated = @codegen.generated_types(resolve_text(text))
  assert_true(generated.contains("pub fn Empty::new() -> Empty"))
  assert_false(generated.contains("{" + " , }"))
}

///|
fn types_error(schema : @schema.ResolvedSchema) -> Bool {
  match @codegen.generate_types_checked(schema) {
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
  let register = @codegen.generated_register(resolved)
  assert_true(register.split("desc_").count() > 1)
}

///|
test "namespace encoding is injective" {
  let make = fn(ns : String) -> String {
    let text = "{\"format_version\":1,\"namespace\":\"\{ns}\",\"declarations\":[{\"name\":\"T\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"\{ns}\",\"name\":\"T\",\"schema_version\":1}}]}"
    let resolved = resolve_text(text)
    @codegen.generated_reflect_refs(resolved)
  }
  assert_not_eq(make("a.b"), make("a_b"))
}

///|
test "generated reflect source contains descriptors and registration" {
  let text = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"id\",\"type\":{\"builtin\":\"Int\"},\"reflect\":true}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  let source = @codegen.generated_reflect_source(resolve_text(text))
  assert_true(source.contains("@core.TypeDesc::structure"))
  assert_true(source.contains("pub fn register"))
  assert_eq(@codegen.generated_reflect_source(resolve_text(text)), source)
}

///|
test "SHA256 published vectors and exact UTF8 bytes" {
  assert_eq(
    @host.sha256(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    @host.sha256("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    @host.sha256("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
  assert_eq(
    @host.sha256("你好😀"),
    "3fe21f1528f50ff70f66dcc897c54e682d482fb0b40155d0b6b3b90d5dd0c17f",
  )
  assert_eq(@host.sha256_hex(b"abc"), @host.sha256("abc"))
  assert_not_eq(@host.sha256("abc\n"), @host.sha256("abc"))
}

///|
test "canonical JSON sorts keys recursively and retains arrays" {
  let json = parse_json("{\"z\":[2,1],\"a\":{\"y\":true,\"x\":\"你好\"}}")
  assert_eq(
    @schema.canonical_json(json),
    "{\"a\":{\"x\":\"你好\",\"y\":true},\"z\":[2,1]}",
  )
}

///|
test "canonical complete model changes with hidden declaration semantics" {
  let a = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Secret\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"builtin\":\"Int\"}]}"
  let b = a.replace(old="Secret", new="Other")
  let text = @schema.canonical_ir_text(resolve_text(a))
  assert_true(text.contains("\"declarations\""))
  assert_true(text.contains("\"public_instances\""))
  assert_not_eq(
    @host.sha256(text),
    @host.sha256(@schema.canonical_ir_text(resolve_text(b))),
  )
}

///|
test "type parsing enforces 64 node depth before recursion" {
  let mut expr = "{\"builtin\":\"Int\"}"
  for _ in 0..<63 {
    expr = "{\"builtin\":\"Array\",\"args\":[" + expr + "]}"
  }
  assert_true(@schema.parse_type_expr(parse_json(expr), "root") is Ok(_))
  expr = "{\"builtin\":\"Array\",\"args\":[" + expr + "]}"
  match @schema.parse_type_expr(parse_json(expr), "root") {
    Err(err) => {
      assert_eq(err.code, "LimitExceeded")
      assert_true(err.path.has_prefix("root.args[0]"))
    }
    Ok(_) => fail("depth 65 must fail")
  }
}

///|
test "source labels preserve relative paths and distinguish external basenames" {
  assert_eq(@host.diagnostic_source("fixtures/a.json"), "fixtures/a.json")
  let base = @env.current_dir().unwrap()
  let a = @host.diagnostic_source(base + "/../one/a.json")
  let b = @host.diagnostic_source(base + "/../two/a.json")
  assert_not_eq(a, b)
  assert_false(a.has_prefix("/"))
  match @schema.parse_schema_source("{", "fixtures/a.json") {
    Err(err) => {
      assert_eq(err.source, "fixtures/a.json")
      assert_eq(err.code, "InvalidSchema")
      assert_true(err.to_string().contains("fixtures/a.json"))
    }
    Ok(_) => fail("invalid JSON must fail")
  }
}

///|
test "structural sorting uses builtin order and numeric schema versions" {
  let schema = resolve_text(
    "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":2,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"Box\",\"schema_version\":10,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":10},\"args\":[{\"builtin\":\"Unit\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":2},\"args\":[{\"builtin\":\"Int\"}]},{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":2},\"args\":[{\"builtin\":\"Unit\"}]}]}",
  )
  assert_true(@schema.compare_type_refs(schema.roots[2], schema.roots[0]) < 0)
  assert_true(@schema.compare_type_refs(schema.roots[2], schema.roots[1]) < 0)
  assert_eq(@schema.compare_type_refs(schema.roots[2], schema.roots[2]), 0)
  let all = resolve_text(
    "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Result\",\"args\":[{\"builtin\":\"Int\"},{\"builtin\":\"Int\"}]},{\"builtin\":\"Option\",\"args\":[{\"builtin\":\"Int\"}]},{\"builtin\":\"Array\",\"args\":[{\"builtin\":\"Int\"}]},{\"builtin\":\"String\"},{\"builtin\":\"Double\"},{\"builtin\":\"Int64\"},{\"builtin\":\"Int\"},{\"builtin\":\"Bool\"},{\"builtin\":\"Unit\"}]}",
  )
  let refs = all.roots[:].to_owned()
  refs.sort_by(@schema.compare_type_refs)
  assert_eq(refs.map(fn(r) { r.tag }), [
    "Unit", "Bool", "Int", "Int64", "Double", "String", "Array", "Option", "Result",
  ])
  let a = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"Box\",\"schema_version\":10,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]},{\"name\":\"Box\",\"schema_version\":2,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"builtin\":\"String\"},{\"builtin\":\"Unit\"}]}"
  let b = a
    .replace(old="\"schema_version\":10", new="\"schema_version\":99")
    .replace(old="\"schema_version\":2", new="\"schema_version\":10")
    .replace(old="\"schema_version\":99", new="\"schema_version\":2")
    .replace(
      old="[{\"builtin\":\"String\"},{\"builtin\":\"Unit\"}]",
      new="[{\"builtin\":\"Unit\"},{\"builtin\":\"String\"}]",
    )
  assert_eq(
    @schema.canonical_ir_text(resolve_text(a)),
    @schema.canonical_ir_text(resolve_text(b)),
  )
  let ir = @schema.normalized_ir(resolve_text(a))
  match ir {
    Object(fields) =>
      match fields.get("declarations") {
        Some(Array(decls)) => {
          assert_true(
            @schema.canonical_json(decls[0]).contains("\"schema_version\":2"),
          )
          assert_true(
            @schema.canonical_json(decls[1]).contains("\"schema_version\":10"),
          )
        }
        _ => fail("declarations missing")
      }
    _ => fail("IR object")
  }
}

///|
fn assert_schema_code(text : String, code : String) -> Unit raise {
  let result = match @schema.parse_schema(text) {
    Ok(p) =>
      match @schema.merge_schemas([p]) {
        Ok(s) => @schema.resolve_schema(s).map(fn(_) { () })
        Err(e) => Err(e)
      }
    Err(e) => Err(e)
  }
  match result {
    Err(e) => assert_eq(e.code, code)
    Ok(_) => fail("expected " + code)
  }
}

///|
test "strict validation preserves error categories for invalid forms keys and members" {
  let base = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
  assert_schema_code(
    base.replace(
      old="\"format_version\":1",
      new="\"format_version\":1,\"extra\":true",
    ),
    "InvalidSchema",
  )
  for
    raw in ["NaN", "Infinity", "-Infinity", "true", "1.0", "1e0", "2147483648"] {
    assert_schema_code(
      base.replace(old="\"format_version\":1", new="\"format_version\":" + raw),
      "InvalidSchema",
    )
  }
  assert_schema_code(
    base.replace(old="\"builtin\":\"Int\"", new="\"builtin\":\"Map\""),
    "UnsupportedType",
  )
  assert_schema_code(
    base.replace(old="\"builtin\":\"Int\"", new="\"builtin\":\"Array\""),
    "InvalidArity",
  )
  assert_schema_code(
    base.replace(
      old="\"builtin\":\"Int\"",
      new="\"builtin\":\"Int\",\"param\":\"T\"",
    ),
    "InvalidSchema",
  )
  let struct_schema = "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[{\"name\":\"User\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"builtin\":\"Int\"}}]}],\"roots\":[{\"named\":{\"namespace\":\"example.model\",\"name\":\"User\",\"schema_version\":1}}]}"
  for id in ["true", "0", "-1", "1.0", "1e0", "2147483648"] {
    assert_schema_code(
      struct_schema.replace(old="\"id\":1", new="\"id\":" + id),
      "InvalidSchema",
    )
  }
  for name in ["match", "名字", "Upper", "a-b", ""] {
    assert_schema_code(
      struct_schema.replace(
        old="\"name\":\"value\"",
        new="\"name\":\"" + name + "\"",
      ),
      "InvalidSchema",
    )
  }
  let field = "{\"id\":1,\"name\":\"value\",\"type\":{\"builtin\":\"Int\"}}"
  assert_schema_code(
    struct_schema.replace(
      old=field,
      new=field + "," + field.replace(old="value", new="other"),
    ),
    "DuplicateMember",
  )
}

///|
test "declaration and closed instance budgets accept exactly 10000 and reject 10001" {
  let declarations : Array[String] = []
  let roots : Array[String] = []
  for i in 0..<10000 {
    declarations.push(declaration_json("Type" + i.to_string()))
    roots.push(
      "{\"named\":{\"namespace\":\"example.model\",\"name\":\"Type\{i}\",\"schema_version\":1}}",
    )
  }
  let make = fn(ds : Array[String], rs : Array[String]) {
    "{\"format_version\":1,\"namespace\":\"example.model\",\"declarations\":[" +
    ds.join(",") +
    "],\"roots\":[" +
    rs.join(",") +
    "]}"
  }
  let exact = resolve_text(make(declarations, roots))
  assert_eq(exact.declarations.length(), 10000)
  assert_eq(exact.instances.length(), 10000)
  declarations.push(declaration_json("Extra"))
  assert_schema_code(make(declarations, roots), "LimitExceeded")
  declarations.pop() |> ignore
  declarations.pop() |> ignore
  roots.pop() |> ignore
  declarations.push(
    "{\"name\":\"Box\",\"schema_version\":1,\"parameters\":[\"T\"],\"kind\":\"struct\",\"fields\":[{\"id\":1,\"name\":\"value\",\"type\":{\"param\":\"T\"}}]}",
  )
  let generic = fn(tag : String) {
    "{\"named\":{\"namespace\":\"example.model\",\"name\":\"Box\",\"schema_version\":1},\"args\":[{\"builtin\":\"" +
    tag +
    "\"}]}"
  }
  roots.push(generic("Int"))
  assert_eq(resolve_text(make(declarations, roots)).instances.length(), 10000)
  roots.push(generic("String"))
  assert_schema_code(make(declarations, roots), "LimitExceeded")
}
