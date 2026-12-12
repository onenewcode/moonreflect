///|
fn type_ref_json(value : TypeRef) -> @json.Json {
  let fields : Map[String, @json.Json] = Map([])
  if value.form == "builtin" {
    fields.set("builtin", @json.Json::string(value.tag))
  } else {
    let key : Map[String, @json.Json] = Map([])
    key.set("namespace", @json.Json::string(value.ns))
    key.set("name", @json.Json::string(value.name))
    key.set(
      "schema_version",
      @json.Json::number(value.schema_version.to_double()),
    )
    fields.set("named", @json.Json::object(key))
  }
  if !value.args.is_empty() {
    let args : Array[@json.Json] = []
    for arg in value.args {
      args.push(type_ref_json(arg))
    }
    fields.set("args", @json.Json::array(args))
  }
  @json.Json::object(fields)
}

///|

///|
/// Builds fresh JSON for declarations, public projection, roots and closed instances.
/// Identity order is structural, root duplicates are removed, and source/member
/// semantics are retained. Returned JSON containers do not alias the schema arrays.
pub fn normalized_ir(schema : ResolvedSchema) -> @json.Json {
  let roots = schema.roots.copy()
  roots.sort_by(compare_type_refs)
  let normalized_roots : Array[@json.Json] = []
  let mut previous : TypeRef? = None
  for root in roots {
    if previous != Some(root) {
      normalized_roots.push(type_ref_json(root))
      previous = Some(root)
    }
  }
  let instances = schema.instances.map(fn(i) { i.type_ref })
  instances.sort_by(compare_type_refs)
  let result : Map[String, @json.Json] = Map([])
  result.set("format_version", @json.Json::number(1.0))
  let declarations = schema.declarations.copy()
  declarations.sort_by(compare_declarations)
  result.set(
    "declarations",
    @json.Json::array(declarations.map(declaration_json)),
  )
  let exposed = public_instances(schema).map(fn(i) { type_ref_json(i.type_ref) })
  result.set("public_instances", @json.Json::array(exposed))
  result.set("roots", @json.Json::array(normalized_roots))
  result.set("instances", @json.Json::array(instances.map(type_ref_json)))
  @json.Json::object(result)
}

///|
fn expr_json(expr : TypeExpr) -> @json.Json {
  if expr.form == "param" {
    return { "param": expr.parameter }
  }
  let fields : Map[String, @json.Json] = Map([])
  if expr.form == "builtin" {
    fields.set("builtin", @json.Json::string(expr.tag))
  } else {
    fields.set("named", {
      "namespace": expr.ns,
      "name": expr.name,
      "schema_version": expr.schema_version,
    })
  }
  if !expr.args.is_empty() {
    fields.set("args", @json.Json::array(expr.args.map(expr_json)))
  }
  @json.Json::object(fields)
}

///|
fn field_json(field : FieldExpr) -> @json.Json {
  {
    "id": field.id,
    "name": field.name,
    "type": expr_json(field.type_expr),
    "reflect": field.reflect,
  }
}

///|
fn payload_field_json(field : PayloadFieldExpr) -> @json.Json {
  {
    "id": field.id,
    "name": field.name,
    "type": expr_json(field.type_expr),
    "reflect": field.reflect,
  }
}

///|
fn case_json(item : CaseExpr) -> @json.Json {
  let payload : @json.Json = match item.payload {
    Unit => { "kind": "unit" }
    Tuple(items) =>
      { "kind": "tuple", "items": @json.Json::array(items.map(expr_json)) }
    Named(fields) =>
      {
        "kind": "named",
        "fields": @json.Json::array(fields.map(payload_field_json)),
      }
  }
  {
    "id": item.id,
    "name": item.name,
    "payload": payload,
    "reflect": item.reflect,
  }
}

///|
fn declaration_json(decl : DeclarationExpr) -> @json.Json {
  let fields : Map[String, @json.Json] = Map([
    ("namespace", @json.Json::string(decl.ns)),
    ("name", @json.Json::string(decl.name)),
    ("schema_version", @json.Json::number(decl.schema_version.to_double())),
    ("parameters", @json.Json::array(decl.parameters.map(@json.Json::string))),
    ("kind", @json.Json::string(decl.kind)),
  ])
  if decl.kind == "struct" {
    fields.set("fields", @json.Json::array(decl.fields.map(field_json)))
  } else {
    fields.set("cases", @json.Json::array(decl.cases.map(case_json)))
  }
  @json.Json::object(fields)
}

///|
/// Serializes JSON with recursively sorted object keys and compact UTF-8 JSON.
/// Array order is preserved. The returned text has no trailing newline.
pub fn canonical_json(value : @json.Json) -> String {
  match value {
    Object(fields) => {
      let keys = fields.keys().collect()
      keys.sort()
      let pairs : Array[String] = []
      for key in keys {
        pairs.push(
          @json.Json::string(key).stringify() +
          ":" +
          canonical_json(fields.get(key).unwrap()),
        )
      }
      "{" + pairs.join(",") + "}"
    }
    Array(items) => "[" + items.map(canonical_json).join(",") + "]"
    _ => value.stringify()
  }
}

///|
/// Returns the complete normalized schema as canonical JSON without a newline.
/// Declarations, roots and closed instances are normalized; member order is retained.
pub fn canonical_ir_text(schema : ResolvedSchema) -> String {
  canonical_json(normalized_ir(schema))
}

///|
fn builtin_rank(tag : String) -> Int32 {
  match tag {
    "Unit" => 0
    "Bool" => 1
    "Int" => 2
    "Int64" => 3
    "Double" => 4
    "String" => 5
    "Array" => 6
    "Option" => 7
    "Result" => 8
    _ => 9
  }
}

///|
/// Orders declarations by namespace, name, then numeric schema version.
/// Reads identity fields without retaining inputs or changing their members.
pub fn compare_declarations(a : DeclarationExpr, b : DeclarationExpr) -> Int32 {
  let ns = a.ns.compare(b.ns)
  if ns != 0 {
    return ns
  }
  let name = a.name.compare(b.name)
  if name != 0 {
    return name
  }
  a.schema_version.compare(b.schema_version)
}

///|
/// Compares TypeRefs structurally: builtin rank or named identity, then arguments.
/// Schema versions are numeric; mutable arguments are read without being retained.
pub fn compare_type_refs(a : TypeRef, b : TypeRef) -> Int32 {
  let form = a.form.compare(b.form)
  if form != 0 {
    return form
  }
  if a.form == "builtin" {
    let tag = @proof.compare_rank(builtin_rank(a.tag), builtin_rank(b.tag))
    if tag != 0 {
      return tag
    }
  } else {
    let ns = a.ns.compare(b.ns)
    if ns != 0 {
      return ns
    }
    let name = a.name.compare(b.name)
    if name != 0 {
      return name
    }
    let version = a.schema_version.compare(b.schema_version)
    if version != 0 {
      return version
    }
  }
  for i in 0..<a.args.length().min(b.args.length()) {
    let result = compare_type_refs(a.args[i], b.args[i])
    if result != 0 {
      return result
    }
  }
  a.args.length().compare(b.args.length())
}
