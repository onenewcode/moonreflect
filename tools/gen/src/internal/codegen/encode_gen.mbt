///|
/// Renders the concrete source type expected by an encoder or typed adapter.
/// Argument order is preserved and no input graph is mutated.
pub fn source_type_of_ref(value : @schema.TypeRef) -> String {
  source_type_ref(value)
}

///|
fn encode_fn_of(value : @schema.TypeRef) -> String {
  "encode_" + @schema.type_ref_key(value)
}

///|
fn public_symbol_part(value : @schema.TypeRef) -> String {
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
fn adapter_fn_of(value : @schema.TypeRef) -> String {
  "adapter_" + public_symbol_part(value)
}

///|
fn encode_builtin(value : @schema.TypeRef) -> String {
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
    "fn \{encode_fn_of(value)}(value : \{source_type_of_ref(value)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  match ctx.check_children(value.length()) { Ok(_) => (), Err(e) => return Err(e) }\n  let items : Array[@core.Value] = []\n  for i, item in value {\n    let child = match ctx.descend(@core.PathSegment::Index(i)) { Ok(v) => v, Err(e) => return Err(e) }\n    let encoded = match \{encode_fn_of(item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n    items.push(encoded)\n  }\n  ctx.array(\{@schema.ref_fn_of(value)}(), items)\n}\n"
  } else if tag == "Option" {
    let item = value.args[0]
    "fn \{encode_fn_of(value)}(value : \{source_type_of_ref(value)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  match value {\n    None => ctx.none(\{@schema.ref_fn_of(value)}())\n    Some(item) => {\n      let child = match ctx.descend(@core.PathSegment::Index(0)) { Ok(v) => v, Err(e) => return Err(e) }\n      let encoded = match \{encode_fn_of(item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n      ctx.some(\{@schema.ref_fn_of(value)}(), encoded)\n    }\n  }\n}\n"
  } else if tag == "Result" {
    let ok_item = value.args[0]
    let err_item = value.args[1]
    "fn \{encode_fn_of(value)}(value : \{source_type_of_ref(value)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {\n  match value {\n    Ok(item) => {\n      let child = match ctx.descend(@core.PathSegment::Index(0)) { Ok(v) => v, Err(e) => return Err(e) }\n      let encoded = match \{encode_fn_of(ok_item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n      ctx.ok(\{@schema.ref_fn_of(value)}(), encoded)\n    }\n    Err(item) => {\n      let child = match ctx.descend(@core.PathSegment::Index(0)) { Ok(v) => v, Err(e) => return Err(e) }\n      let encoded = match \{encode_fn_of(err_item)}(item, child) { Ok(v) => v, Err(e) => return Err(e) }\n      ctx.err(\{@schema.ref_fn_of(value)}(), encoded)\n    }\n  }\n}\n"
  } else {
    ""
  }
}

///|
fn encode_struct(instance : @schema.Instance) -> String {
  let lines : Array[String] = []
  lines.push(
    "fn \{encode_fn_of(instance.type_ref)}(value : \{source_type_of_ref(instance.type_ref)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {",
  )
  let child_count = instance.fields.filter(fn(f) { f.reflect }).length()
  lines.push(
    "  match ctx.check_children(\{child_count}) { Ok(_) => (), Err(e) => return Err(e) }",
  )
  if instance.fields.is_empty() {
    lines.push("  ignore(value)")
  }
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
    "  ctx.structure(\{@schema.desc_fn_of(instance.type_ref)}(), [\{entries.join(", ")}])",
  )
  lines.push("}")
  lines.join("\n") + "\n"
}

///|
fn encode_enum(instance : @schema.Instance) -> String {
  let repr = instance.declaration.name + "Repr"
  let lines : Array[String] = []
  lines.push(
    "fn \{encode_fn_of(instance.type_ref)}(value : \{source_type_of_ref(instance.type_ref)}, ctx : @access.SnapshotSession) -> Result[@core.Value, @core.ReflectError] {",
  )
  lines.push("  match value.repr {")
  for case_item in instance.cases {
    if !case_item.reflect {
      match case_item.payload {
        @schema.ResolvedPayload::Unit =>
          lines.push(
            "    \{repr}::\{case_item.name} => ctx.projection_unavailable()",
          )
        @schema.ResolvedPayload::Tuple(items) => {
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
        @schema.ResolvedPayload::Named(fields) => {
          let names : Array[String] = []
          for index, _ in fields {
            names.push("_hidden_\{index}")
          }
          let pattern = if names.is_empty() {
            ""
          } else {
            "(" + names.join(", ") + ")"
          }
          lines.push("    \{repr}::\{case_item.name}\{pattern} => {")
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
      @schema.ResolvedPayload::Unit =>
        lines.push(
          "    \{repr}::\{case_item.name} => { match ctx.check_children(0) { Ok(_) => (), Err(e) => return Err(e) }; ctx.enum_unit(\{@schema.desc_fn_of(instance.type_ref)}(), \{case_item.id.to_string()}) }",
        )
      @schema.ResolvedPayload::Tuple(items) => {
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
          "      ctx.enum_tuple(\{@schema.desc_fn_of(instance.type_ref)}(), \{case_item.id.to_string()}, [\{values.join(", ")}])",
        )
        lines.push("    }")
      }
      @schema.ResolvedPayload::Named(fields) => {
        let names : Array[String] = []
        for index, field in fields {
          names.push(
            if field.reflect {
              "v\{index}"
            } else {
              "_hidden_\{index}"
            },
          )
        }
        let pattern = if names.is_empty() {
          ""
        } else {
          "(" + names.join(", ") + ")"
        }
        lines.push("    \{repr}::\{case_item.name}\{pattern} => {")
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
              "      let e\{index.to_string()} = match \{encode_fn_of(field.type_ref)}(\{names[index]}, c\{index.to_string()}) { Ok(v) => v, Err(e) => return Err(e) }",
            )
            entries.push("(\{field.id.to_string()}, e\{index.to_string()})")
          } else {
            lines.push("      ignore(\{names[index]})")
          }
        }
        lines.push(
          "      ctx.enum_named(\{@schema.desc_fn_of(instance.type_ref)}(), \{case_item.id.to_string()}, [\{entries.join(", ")}])",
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
/// Renders deterministic private bounded encoders for the authorized graph.
/// Generated code checks child/depth/node budgets before traversal and leaves hidden
/// members unavailable to reflection. The function itself performs no host effects.
pub fn generated_encode_functions(schema : @schema.ResolvedSchema) -> String {
  let instances = public_graph(schema)
  encoder_blocks(instances, render_references(schema.ordered_roots, instances))
}

///|
fn encoder_blocks(
  instances : ReadOnlyArray[@schema.Instance],
  references : ReadOnlyArray[@schema.TypeRef],
) -> String {
  let blocks : Array[String] = []
  for value in references {
    if value.form == "builtin" {
      blocks.push(encode_builtin(value))
    }
  }
  for instance in instances {
    if instance.declaration.kind == "struct" {
      blocks.push(encode_struct(instance))
    } else {
      blocks.push(encode_enum(instance))
    }
  }
  blocks.join("\n")
}

///|
/// Renders one typed adapter factory per distinct root in canonical identity order.
/// The caller checks public symbol collisions first. Factories capture type
/// identity and encoder code, never source objects.
pub fn generated_adapters(schema : @schema.ResolvedSchema) -> String {
  let blocks : Array[String] = []
  for value in schema.ordered_roots {
    let name = adapter_fn_of(value)
    blocks.push(
      "///|\n/// Returns the typed snapshot adapter for `\{source_type_of_ref(value)}`.\n/// Its TypeRef is schema identity, never proof permitting a cast. Register this schema\n/// and freeze the registry before calling runtime snapshot with explicit limits.\n/// Snapshot recursively copies authorized projected values and retains no source object;\n/// source mutable state must remain stable during the call. Hidden cases return\n/// ProjectionUnavailable; other structured errors and paths follow the runtime API.\n/// The factory captures only identity and encoder code and is reusable across snapshots.\npub fn \{name}() -> @access.Adapter[\{source_type_of_ref(value)}] {\n  @access.Adapter::new(\{@schema.ref_fn_of(value)}(), \{encode_fn_of(value)})\n}\n",
    )
  }
  blocks.join("\n")
}

///|
/// Rejects distinct roots that produce one readable adapter name with
/// `DescriptorConflict` at `roots`. Repeated occurrences of the same root
/// are already coalesced. No output or input is modified.
pub fn validate_public_symbols(
  schema : @schema.ResolvedSchema,
) -> Result[Unit, @schema.SchemaError] {
  let seen : Map[String, Unit] = Map([])
  for value in schema.ordered_roots {
    let name = adapter_fn_of(value)
    if seen.contains(name) {
      return Err(
        @schema.error(
          "DescriptorConflict",
          "roots",
          "adapter name collision \{name}",
        ),
      )
    }
    seen.set(name, ())
  }
  Ok(())
}
