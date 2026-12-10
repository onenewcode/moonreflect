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
fn sort_json_refs(values : Array[@json.Json]) -> Unit {
  let mut i = 1
  while i < values.length() {
    let current = values[i]
    let mut j = i
    while j > 0 && values[j - 1].stringify() > current.stringify() {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
    i = i + 1
  }
}

///|
pub fn normalized_ir(schema : ResolvedSchema) -> @json.Json {
  let root_keys : Map[String, Unit] = Map([])
  let roots : Array[@json.Json] = []
  for root in schema.roots {
    let key = ref_key(root)
    if !root_keys.contains(key) {
      root_keys.set(key, ())
      roots.push(type_ref_json(root))
    }
  }
  let instance_keys : Map[String, Unit] = Map([])
  let instances : Array[@json.Json] = []
  for instance in schema.instances {
    let key = ref_key(instance.type_ref)
    if !instance_keys.contains(key) {
      instance_keys.set(key, ())
      instances.push(type_ref_json(instance.type_ref))
    }
  }
  sort_json_refs(roots)
  sort_json_refs(instances)
  let result : Map[String, @json.Json] = Map([])
  result.set("format_version", @json.Json::number(1.0))
  result.set("roots", @json.Json::array(roots))
  result.set("instances", @json.Json::array(instances))
  @json.Json::object(result)
}

///|
fn ref_key(value : TypeRef) -> String {
  let parts : Array[String] = []
  if value.form == "builtin" {
    parts.push("b:" + value.tag)
  } else {
    parts.push("n:" + value.ns + ":" + value.name + ":" + value.schema_version.to_string())
  }
  for arg in value.args {
    parts.push("<" + ref_key(arg) + ">")
  }
  parts.join("")
}
