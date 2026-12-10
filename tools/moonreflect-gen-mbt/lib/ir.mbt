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
pub fn normalized_ir(schema : ResolvedSchema) -> @json.Json {
  let roots : Array[@json.Json] = []
  for root in schema.roots {
    roots.push(type_ref_json(root))
  }
  let instances : Array[@json.Json] = []
  for instance in schema.instances {
    instances.push(type_ref_json(instance.type_ref))
  }
  let result : Map[String, @json.Json] = Map([])
  result.set("format_version", @json.Json::number(1.0))
  result.set("roots", @json.Json::array(roots))
  result.set("instances", @json.Json::array(instances))
  @json.Json::object(result)
}
