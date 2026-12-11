///|
fn source_builtin_type(tag : String, args : Array[String]) -> String {
  match tag {
    "Unit" => "Unit"
    "Bool" => "Bool"
    "Int" => "Int32"
    "Int64" => "Int64"
    "Double" => "Double"
    "String" => "String"
    "Array" => "Array[" + args[0] + "]"
    "Option" => "Option[" + args[0] + "]"
    "Result" => "Result[" + args[0] + ", " + args[1] + "]"
    _ => "Unsupported"
  }
}

///|
pub fn source_type_of_ref(value : TypeRef) -> String {
  if value.form == "builtin" {
    let args : Array[String] = []
    for arg in value.args {
      args.push(source_type_of_ref(arg))
    }
    source_builtin_type(value.tag, args)
  } else if value.args.is_empty() {
    value.name
  } else {
    let args : Array[String] = []
    for arg in value.args {
      args.push(source_type_of_ref(arg))
    }
    value.name + "[" + args.join(", ") + "]"
  }
}

///|
fn encode_fn_of(value : TypeRef) -> String {
  "encode_" + type_ref_key(value)
}

///|
fn public_symbol_part(value : TypeRef) -> String {
  let parts : Array[String] = []
  if value.form == "builtin" {
    parts.push("B_" + value.tag)
  } else {
    let ns = value.ns.replace(old=".", new="_")
    parts.push(
      "N_" + ns + "_" + value.name + "_" + value.schema_version.to_string(),
    )
  }
  for arg in value.args {
    parts.push(public_symbol_part(arg))
  }
  parts.join("_")
}

///|
fn adapter_fn_of(value : TypeRef) -> String {
  "adapter_" + public_symbol_part(value)
}

///|
fn encode_builtin(value : TypeRef) -> String {
  let tag = value.tag
  if tag == "Unit" {
    "fn \{encode_fn_of(value)}(_value : Unit, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  ctx.unit()\n}\n"
  } else if tag == "Int" {
    "fn \{encode_fn_of(value)}(value : Int32, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  ctx.int(value)\n}\n"
  } else if tag == "String" {
    "fn \{encode_fn_of(value)}(value : String, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  ctx.string(value)\n}\n"
  } else if tag == "Bool" {
    "fn \{encode_fn_of(value)}(value : Bool, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  ctx.bool(value)\n}\n"
  } else if tag == "Int64" {
    "fn \{encode_fn_of(value)}(value : Int64, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  ctx.int64(value)\n}\n"
  } else if tag == "Double" {
    "fn \{encode_fn_of(value)}(value : Double, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  ctx.double(value)\n}\n"
  } else if tag == "Array" {
    let item = value.args[0]
    "fn \{encode_fn_of(value)}(value : \{source_type_of_ref(value)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  match ctx.check_children(value.length()) { Ok(_) => (), Err(e) => return Err(e) }\n  let items : Array[@core.Value] = []\n  for i, item in value {\n    let child = match ctx.descend(@core.PathSegment::Index(i)) { Ok(v) => v, Err(e) => return Err(e) }\n    let encoded = match \{encode_fn_of(item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n    items.push(encoded)\n  }\n  ctx.array(\{ref_fn_of(value)}(), items)\n}\n"
  } else if tag == "Option" {
    let item = value.args[0]
    "fn \{encode_fn_of(value)}(value : \{source_type_of_ref(value)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  match value {\n    None => ctx.none(\{ref_fn_of(value)}())\n    Some(item) => {\n      let child = match ctx.descend(@core.PathSegment::Index(0)) { Ok(v) => v, Err(e) => return Err(e) }\n      let encoded = match \{encode_fn_of(item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n      ctx.some(\{ref_fn_of(value)}(), encoded)\n    }\n  }\n}\n"
  } else if tag == "Result" {
    let ok_item = value.args[0]
    let err_item = value.args[1]
    "fn \{encode_fn_of(value)}(value : \{source_type_of_ref(value)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  match value {\n    Ok(item) => {\n      let child = match ctx.descend(@core.PathSegment::Index(0)) { Ok(v) => v, Err(e) => return Err(e) }\n      let encoded = match \{encode_fn_of(ok_item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n      ctx.ok(\{ref_fn_of(value)}(), encoded)\n    }\n    Err(item) => {\n      let child = match ctx.descend(@core.PathSegment::Index(0)) { Ok(v) => v, Err(e) => return Err(e) }\n      let encoded = match \{encode_fn_of(err_item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n      ctx.err(\{ref_fn_of(value)}(), encoded)\n    }\n  }\n}\n"
  } else {
    ""
  }
}

///|
fn encode_struct(instance : Instance) -> String {
  let lines : Array[String] = []
  lines.push(
    "fn \{encode_fn_of(instance.type_ref)}(value : \{source_type_of_ref(instance.type_ref)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {",
  )
  let child_count = instance.fields.filter(fn(f) { f.reflect }).length()
  lines.push(
    "  match ctx.check_children(\{child_count}) { Ok(_) => (), Err(e) => return Err(e) }",
  )
  for field in instance.fields {
    if !field.reflect {
      lines.push("  ignore(value.\{field.name})")
    }
  }
  for field in instance.fields {
    if field.reflect {
      lines.push(
        "  let c\{field.id.to_string()} = match ctx.descend(@core.PathSegment::Field(\{field.id.to_string()})) { Ok(v) => v, Err(e) => return Err(e) }",
      )
      lines.push(
        "  let f\{field.id.to_string()} = match \{encode_fn_of(field.type_ref)}(value.\{field.name}, c\{field.id.to_string()}) { Ok(v) => v, Err(e) => return Err(e) }",
      )
    }
  }
  let entries : Array[String] = []
  for field in instance.fields {
    if field.reflect {
      entries.push("(\{field.id.to_string()}, f\{field.id.to_string()})")
    }
  }
  lines.push(
    "  ctx.structure(\{desc_fn_of(instance.type_ref)}(), [\{entries.join(", ")}])",
  )
  lines.push("}")
  lines.join("\n") + "\n"
}

///|
fn encode_enum(instance : Instance) -> String {
  let repr = instance.declaration.name + "Repr"
  let lines : Array[String] = []
  lines.push(
    "fn \{encode_fn_of(instance.type_ref)}(value : \{source_type_of_ref(instance.type_ref)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {",
  )
  lines.push("  match value.repr {")
  for case_item in instance.cases {
    if !case_item.reflect {
      match case_item.payload {
        ResolvedPayload::Unit =>
          lines.push(
            "    \{repr}::\{case_item.name} => ctx.projection_unavailable()",
          )
        ResolvedPayload::Tuple(items) => {
          let names : Array[String] = []
          for i, _ in items {
            names.push("v\{i.to_string()}")
          }
          lines.push("    \{repr}::\{case_item.name}(\{names.join(", ")}) => {")
          for name in names {
            lines.push("      ignore(\{name})")
          }
          lines.push("      ctx.projection_unavailable()")
          lines.push("    }")
        }
        ResolvedPayload::Named(fields) => {
          let names : Array[String] = []
          for field in fields {
            names.push(field.name)
          }
          lines.push("    \{repr}::\{case_item.name}(\{names.join(", ")}) => {")
          for name in names {
            lines.push("      ignore(\{name})")
          }
          lines.push("      ctx.projection_unavailable()")
          lines.push("    }")
        }
      }
      continue
    }
    match case_item.payload {
      ResolvedPayload::Unit =>
        lines.push(
          "    \{repr}::\{case_item.name} => { match ctx.check_children(0) { Ok(_) => (), Err(e) => return Err(e) }; ctx.enum_unit(\{desc_fn_of(instance.type_ref)}(), \{case_item.id.to_string()}) }",
        )
      ResolvedPayload::Tuple(items) => {
        let names : Array[String] = []
        for i, _ in items {
          names.push("v\{i.to_string()}")
        }
        lines.push("    \{repr}::\{case_item.name}(\{names.join(", ")}) => {")
        lines.push(
          "      match ctx.check_children(\{items.length()}) { Ok(_) => (), Err(e) => return Err(e) }",
        )
        for i, item in items {
          lines.push(
            "      let c\{i.to_string()} = match ctx.case(\{case_item.id.to_string()}).descend(@core.PathSegment::Index(\{i.to_string()})) { Ok(v) => v, Err(e) => return Err(e) }",
          )
          lines.push(
            "      let e\{i.to_string()} = match \{encode_fn_of(item)}(v\{i.to_string()}, c\{i.to_string()}) { Ok(v) => v, Err(e) => return Err(e) }",
          )
        }
        let values : Array[String] = []
        for i, _ in items {
          values.push("e\{i.to_string()}")
        }
        lines.push(
          "      ctx.enum_tuple(\{desc_fn_of(instance.type_ref)}(), \{case_item.id.to_string()}, [\{values.join(", ")}])",
        )
        lines.push("    }")
      }
      ResolvedPayload::Named(fields) => {
        let names : Array[String] = []
        for field in fields {
          names.push(field.name)
        }
        lines.push("    \{repr}::\{case_item.name}(\{names.join(", ")}) => {")
        let count = fields.filter(fn(f) { f.reflect }).length()
        lines.push(
          "      match ctx.check_children(\{count}) { Ok(_) => (), Err(e) => return Err(e) }",
        )
        let entries : Array[String] = []
        for index, field in fields {
          if field.reflect {
            lines.push(
              "      let c\{index.to_string()} = match ctx.case(\{case_item.id.to_string()}).descend(@core.PathSegment::Field(\{field.id.to_string()})) { Ok(v) => v, Err(e) => return Err(e) }",
            )
            lines.push(
              "      let e\{index.to_string()} = match \{encode_fn_of(field.type_ref)}(\{field.name}, c\{index.to_string()}) { Ok(v) => v, Err(e) => return Err(e) }",
            )
            entries.push("(\{field.id.to_string()}, e\{index.to_string()})")
          }
        }
        lines.push(
          "      ctx.enum_named(\{desc_fn_of(instance.type_ref)}(), \{case_item.id.to_string()}, [\{entries.join(", ")}])",
        )
        lines.push("    }")
      }
    }
  }
  lines.push("  }")
  lines.push("}")
  lines.join("\n") + "\n"
}

///|
pub fn generated_encode_functions(schema : ResolvedSchema) -> String {
  let blocks : Array[String] = []
  let seen : Map[String, Unit] = Map([])
  let queue : Array[TypeRef] = []
  for value in schema.roots {
    queue.push(value)
  }
  for instance in public_instances(schema) {
    queue.push(instance.type_ref)
    for field in instance.fields {
      if field.reflect {
        queue.push(field.type_ref)
      }
    }
    for case_item in instance.cases {
      if case_item.reflect {
        match case_item.payload {
          ResolvedPayload::Unit => ()
          ResolvedPayload::Tuple(items) =>
            for item in items {
              queue.push(item)
            }
          ResolvedPayload::Named(fields) =>
            for field in fields {
              if field.reflect {
                queue.push(field.type_ref)
              }
            }
        }
      }
    }
  }
  let mut cursor = 0
  while cursor < queue.length() {
    let value = queue[cursor]
    cursor = cursor + 1
    let key = type_ref_key(value)
    if seen.contains(key) {
      continue
    }
    seen.set(key, ())
    for arg in value.args {
      queue.push(arg)
    }
    if value.form == "builtin" {
      blocks.push(encode_builtin(value))
    }
  }
  for instance in public_instances(schema) {
    if instance.declaration.kind == "struct" {
      blocks.push(encode_struct(instance))
    } else {
      blocks.push(encode_enum(instance))
    }
  }
  blocks.join("\n")
}

///|
pub fn generated_adapters(schema : ResolvedSchema) -> String {
  let blocks : Array[String] = []
  let seen : Map[String, Unit] = Map([])
  for value in schema.roots {
    let name = adapter_fn_of(value)
    if seen.contains(name) {
      continue
    }
    seen.set(name, ())
    blocks.push(
      "pub fn \{name}() -> @access.Adapter[\{source_type_of_ref(value)}] {\n  @access.Adapter::new(\{ref_fn_of(value)}(), \{encode_fn_of(value)})\n}\n",
    )
  }
  blocks.join("\n")
}

///|
/// Rejects readable adapter-name collisions (for example namespaces `a.b` and
/// `a_b`, which both sanitize to `a_b`) before any output is written.
pub fn validate_public_symbols(
  schema : ResolvedSchema,
) -> Result[Unit, SchemaError] {
  let seen : Map[String, Unit] = Map([])
  for value in schema.roots {
    let name = adapter_fn_of(value)
    if seen.contains(name) {
      return Err(
        error("DescriptorConflict", "roots", "adapter name collision \{name}"),
      )
    }
    seen.set(name, ())
  }
  Ok(())
}
