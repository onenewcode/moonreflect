///|
fn type_ref_json(value : TypeRef) -> @json.Json {
  type_shape_json(reference_shape(value, "builtin"), fn(parent) {
    parent.args[:].map(type_ref_json)
  })
}

///|
fn[Parent] type_shape_json(
  shape : IRType[Parent],
  arguments : (Parent) -> Array[@json.Json],
) -> @json.Json {
  let fields : Map[String, @json.Json] = Map([])
  let args = match shape {
    Parameter(parameter) => return { "param": parameter }
    Builtin(tag, parent) => {
      fields.set("builtin", @json.Json::string(tag))
      arguments(parent)
    }
    Named(ns, name, version, parent) => {
      fields.set("named", {
        "namespace": ns,
        "name": name,
        "schema_version": version,
      })
      arguments(parent)
    }
  }
  if !args.is_empty() {
    fields.set("args", @json.Json::array(args))
  }
  @json.Json::object(fields)
}

///|
/// Builds fresh JSON for declarations, public projection, roots and closed instances.
/// Identity order is structural, root duplicates are removed, and source/member
/// semantics are retained. Returned JSON containers do not alias the schema arrays.
pub fn normalized_ir(schema : ResolvedSchema) -> @json.Json {
  let normalized_roots = schema.ordered_roots[:].map(type_ref_json)
  let instances = sorted_instances(schema)[:].map(instance_identity)
  let result : Map[String, @json.Json] = Map([])
  result.set("format_version", @json.Json::number(1.0))
  let declarations = ordered_declarations(schema)
  result.set(
    "declarations",
    @json.Json::array(declarations[:].map(declaration_json)),
  )
  let exposed = public_instances(schema).map(fn(instance) {
    type_ref_json(instance_identity(instance))
  })
  result.set("public_instances", @json.Json::array(exposed))
  result.set("roots", @json.Json::array(normalized_roots))
  result.set("instances", @json.Json::array(instances.map(type_ref_json)))
  @json.Json::object(result)
}

///|
fn expr_json(expr : TypeExpr) -> @json.Json {
  type_shape_json(expression_shape(expr, "param", "builtin"), fn(parent) {
    parent.args[:].map(expr_json)
  })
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
  field_json(payload_field_shape(field))
}

///|
fn case_json(item : CaseExpr) -> @json.Json {
  let payload : @json.Json = match item.payload {
    Unit => { "kind": "unit" }
    Tuple(items) =>
      { "kind": "tuple", "items": @json.Json::array(items[:].map(expr_json)) }
    Named(fields) =>
      {
        "kind": "named",
        "fields": @json.Json::array(fields[:].map(payload_field_json)),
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
fn declaration_json(source : DeclarationExpr) -> @json.Json {
  let decl = declaration_shape(source, "struct")
  let fields : Map[String, @json.Json] = Map([
    ("namespace", @json.Json::string(decl.ns)),
    ("name", @json.Json::string(decl.name)),
    ("schema_version", @json.Json::number(decl.version.to_double())),
    (
      "parameters",
      @json.Json::array(decl.parameters[:].map(@json.Json::string)),
    ),
    ("kind", @json.Json::string(decl.kind)),
  ])
  match decl.body {
    Fields(items) =>
      fields.set("fields", @json.Json::array(items[:].map(field_json)))
    Cases(items) =>
      fields.set("cases", @json.Json::array(items[:].map(case_json)))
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
/// Compares TypeRefs structurally: builtin rank or named identity, then arguments.
/// Schema versions are numeric. The comparison only reads immutable arguments.
pub fn compare_type_refs(a : TypeRef, b : TypeRef) -> Int32 {
  let form = compare_atom(a.form, b.form)
  if form != 0 {
    return form
  }
  if a.form == "builtin" {
    let tag = @proof.compare_rank(builtin_rank(a.tag), builtin_rank(b.tag))
    if tag != 0 {
      return tag
    }
  } else {
    let key = compare_named_key(
      a.ns,
      a.name,
      a.schema_version,
      b.ns,
      b.name,
      b.schema_version,
    )
    if key != 0 {
      return key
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
