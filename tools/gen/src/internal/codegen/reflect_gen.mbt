///|
fn ref_expression(value : @schema.TypeRef) -> String {
  let args : Array[String] = []
  for arg in value.args {
    args.push(@schema.ref_fn_of(arg) + "()")
  }
  if value.form == "builtin" {
    "@core.TypeRef::builtin(@core.BuiltinTag::\{value.tag}, [\{args.join(", ")}]).unwrap()"
  } else {
    "@core.TypeRef::named(@core.TypeKey::new(\"\{value.ns}\", \"\{value.name}\", \{value.schema_version.to_string()}).unwrap(), [\{args.join(", ")}]).unwrap()"
  }
}

///|
fn field_desc_expression(field : @schema.ResolvedField) -> String {
  "@core.FieldDesc::new(\{field.id.to_string()}, \"\{field.name}\", \{@schema.ref_fn_of(field.type_ref)}()).unwrap()"
}

///|
fn case_payload_expression(value : @schema.ResolvedCase) -> String {
  match value.payload {
    @schema.ResolvedPayload::Unit => "@core.CasePayload::unit()"
    @schema.ResolvedPayload::Tuple(items) => {
      let args : Array[String] = []
      for item in items {
        args.push(@schema.ref_fn_of(item) + "()")
      }
      "@core.CasePayload::tuple([\{args.join(", ")}]).unwrap()"
    }
    @schema.ResolvedPayload::Named(fields) => {
      let args : Array[String] = []
      for field in fields {
        if field.reflect {
          args.push(field_desc_expression(field))
        }
      }
      "@core.CasePayload::named([\{args.join(", ")}]).unwrap()"
    }
  }
}

///|
/// Renders private descriptor helpers for only the public projected graph.
/// Field/case/payload order follows schema order; hidden members are excluded.
pub fn generated_descriptors(schema : @schema.ResolvedSchema) -> String {
  let blocks : Array[String] = []
  for instance in @schema.public_instances(schema) {
    let fields : Array[String] = []
    for field in instance.fields {
      if field.reflect {
        fields.push(field_desc_expression(field))
      }
    }
    let cases : Array[String] = []
    for case_item in instance.cases {
      if case_item.reflect {
        cases.push(
          "@core.CaseDesc::new(\{case_item.id.to_string()}, \"\{case_item.name}\", \{case_payload_expression(case_item)}).unwrap()",
        )
      }
    }
    let body = if instance.declaration.kind == "struct" {
      "@core.TypeDesc::structure(\{@schema.ref_fn_of(instance.type_ref)}(), \{instance.declaration.parameters.length().to_string()}, [\{fields.join(", ")}]).unwrap()"
    } else {
      "@core.TypeDesc::enumeration(\{@schema.ref_fn_of(instance.type_ref)}(), \{instance.declaration.parameters.length().to_string()}, [\{cases.join(", ")}]).unwrap()"
    }
    blocks.push(
      "fn \{@schema.desc_fn_of(instance.type_ref)}() -> @core.TypeDesc {\n  \{body}\n}\n",
    )
  }
  blocks.join("\n")
}

///|
/// Renders private identity helpers in deterministic identifier-key order.
/// All generic identity arguments are included without interpreting identity as a cast proof.
pub fn generated_reflect_refs(schema : @schema.ResolvedSchema) -> String {
  let queue : Array[@schema.TypeRef] = []
  for root in schema.roots {
    queue.push(root)
  }
  for instance in @schema.public_instances(schema) {
    queue.push(instance.type_ref)
    for field in instance.fields {
      if field.reflect {
        queue.push(field.type_ref)
      }
    }
    for case_item in instance.cases {
      if case_item.reflect {
        match case_item.payload {
          @schema.ResolvedPayload::Unit => ()
          @schema.ResolvedPayload::Tuple(items) =>
            for item in items {
              queue.push(item)
            }
          @schema.ResolvedPayload::Named(fields) =>
            for field in fields {
              if field.reflect {
                queue.push(field.type_ref)
              }
            }
        }
      }
    }
  }
  let seen : Map[String, Unit] = Map([])
  let collected : Array[@schema.TypeRef] = []
  let mut cursor = 0
  while cursor < queue.length() {
    let value = queue[cursor]
    cursor = @proof.advance_render_cursor(cursor, queue.length())
    let key = @schema.type_ref_key(value)
    if seen.contains(key) {
      continue
    }
    seen.set(key, ())
    collected.push(value)
    for arg in value.args {
      queue.push(arg)
    }
  }
  // Deterministic ordering by type key.
  let ordered : Array[@schema.TypeRef] = []
  for value in collected {
    ordered.push(value)
  }
  let mut i = 1
  while i < ordered.length() {
    let current = ordered[i]
    let mut j = i
    while j > 0 &&
          @schema.type_ref_key(ordered[j - 1]) > @schema.type_ref_key(current) {
      ordered[j] = ordered[j - 1]
      j = j - 1
    }
    ordered[j] = current
    i = i + 1
  }
  let blocks : Array[String] = []
  for value in ordered {
    blocks.push(
      "fn \{@schema.ref_fn_of(value)}() -> @core.TypeRef {\n  \{ref_expression(value)}\n}\n",
    )
  }
  blocks.join("\n")
}

///|
/// Renders the public atomic batch registration entry for the authorized graph.
/// The generated function delegates state, duplicate and budget errors to RegistryBuilder.
pub fn generated_register(schema : @schema.ResolvedSchema) -> String {
  let descriptors : Array[String] = []
  for instance in @schema.public_instances(schema) {
    descriptors.push(@schema.desc_fn_of(instance.type_ref) + "()")
  }
  "///|\n/// Adds the schema's authorized descriptor graph to `builder` as one atomic batch.\n/// Hidden-only declarations and hidden members are excluded from this projection.\n/// While open, identical registration is idempotent. RegistryFrozen is checked first;\n/// batch, node and direct-edge budget excess returns LimitExceeded. Conflicting\n/// descriptors return DescriptorConflict; inconsistent same-key arity returns InvalidArity.\n/// Errors have path [] and leave the builder's prior metadata and Open/Frozen state intact.\n/// An open builder remains usable after failure; a frozen builder remains frozen.\n/// Successful registration leaves the builder open until the caller freezes it.\n/// Descriptors carry no source values; no caller collection is retained.\npub fn register(builder : @registry.RegistryBuilder) -> Result[Unit, @core.ReflectError] {\n  builder.add_batch([\{descriptors.join(", ")}])\n}\n"
}
