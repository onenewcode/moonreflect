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
  descriptor_blocks(public_graph(schema))
}

///|
fn descriptor_blocks(instances : ReadOnlyArray[@schema.Instance]) -> String {
  let blocks : Array[String] = []
  for instance in instances {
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
  reference_blocks(
    render_references(schema.ordered_roots, public_graph(schema)),
  )
}

///|
fn render_references(
  roots : ReadOnlyArray[@schema.TypeRef],
  instances : ReadOnlyArray[@schema.Instance],
) -> ReadOnlyArray[@schema.TypeRef] {
  let queue : Array[@schema.TypeRef] = []
  for root in roots {
    queue.push(root)
  }
  for instance in instances {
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
  let references : Array[@schema.TypeRef] = []
  let seen : Map[@schema.TypeRef, Unit] = Map([])
  let mut cursor = 0
  while cursor < queue.length() {
    let value = queue[cursor]
    cursor = @render.advance_render_cursor(cursor, queue.length())
    if seen.contains(value) {
      continue
    }
    seen.set(value, ())
    references.push(value)
    for arg in value.args {
      queue.push(arg)
    }
  }
  ReadOnlyArray::from_array(references[:])
}

///|
fn reference_blocks(references : ReadOnlyArray[@schema.TypeRef]) -> String {
  let keys = references.map(@schema.type_ref_key)
  let order = Array::makei(references.length(), fn(index) { index })
  order.sort_by(fn(left, right) {
    compare_reference_keys(keys[left], keys[right])
  })
  let positions = Array::make(order.length(), 0)
  for index, source in order {
    positions[source] = index
  }
  guard helper_order(
    keys,
    ReadOnlyArray::from_array(order[:]),
    ReadOnlyArray::from_array(positions[:]),
  ) else {
    abort("invalid generated helper order")
  }
  let blocks : Array[String] = []
  for index in order {
    let value = references[index]
    blocks.push(
      "fn \{@schema.ref_fn_of(value)}() -> @core.TypeRef {\n  \{ref_expression(value)}\n}\n",
    )
  }
  blocks.join("\n")
}

///|
fn[Key : Compare] compare_reference_keys(
  left : Key,
  right : Key,
) -> Int32 where {
  proof_ensure: result => (result < 0) == (left < right),
  proof_ensure: result => (result == 0) == (left == right),
  proof_ensure: result => (result > 0) == (left > right),
} {
  left.compare(right)
}

///|
/// Renders atomic registration for public named descriptors and explicit builtin
/// container roots. Scalar roots are supplied by the runtime at freeze. The
/// generated function delegates state, duplicate and budget errors to RegistryBuilder.
pub fn generated_register(schema : @schema.ResolvedSchema) -> String {
  registration_block(public_graph(schema), schema.ordered_roots)
}

///|
fn registration_block(
  instances : ReadOnlyArray[@schema.Instance],
  roots : ReadOnlyArray[@schema.TypeRef],
) -> String {
  let descriptors : Array[String] = []
  for instance in instances {
    descriptors.push(@schema.desc_fn_of(instance.type_ref) + "()")
  }
  let containers : Array[String] = []
  for root in roots {
    if root.form == "builtin" && !root.args.is_empty() {
      containers.push(@schema.ref_fn_of(root) + "()")
    }
  }
  let batch = "[\{descriptors.join(", ")}]"
  let call = if containers.is_empty() {
    "builder.add_batch(\{batch})"
  } else {
    "builder.add_batch_with_roots(\{batch}, [\{containers.join(", ")}])"
  }
  let root_docs = if containers.is_empty() {
    ""
  } else {
    "/// The batch also requests core synthesis of explicit builtin container roots at freeze.\n/// Up to 10000 named descriptors and 10000 distinct container references are accepted.\n"
  }
  "///|\n/// Adds the schema's authorized descriptor graph to `builder` as one atomic batch.\n\{root_docs}/// Hidden-only declarations and hidden members are excluded from this projection.\n/// While open, identical registration is idempotent. RegistryFrozen is checked first;\n/// batch, node and direct-edge budget excess returns LimitExceeded. Conflicting\n/// descriptors return DescriptorConflict; inconsistent same-key arity returns InvalidArity.\n/// Errors have path [] and leave the builder's prior metadata and Open/Frozen state intact.\n/// An open builder remains usable after failure; a frozen builder remains frozen.\n/// Successful registration leaves the builder open until the caller freezes it.\n/// Descriptors carry no source values; no caller collection is retained.\npub fn register(builder : @registry.RegistryBuilder) -> Result[Unit, @core.ReflectError] {\n  \{call}\n}\n"
}
