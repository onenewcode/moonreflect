///|
fn ref_expression(value : TypeRef) -> String {
  let args : Array[String] = []
  for arg in value.args {
    args.push(ref_fn_of(arg) + "()")
  }
  if value.form == "builtin" {
    "@core.TypeRef::builtin(@core.BuiltinTag::\{value.tag}, [\{args.join(", ")}]).unwrap()"
  } else {
    "@core.TypeRef::named(@core.TypeKey::new(\"\{value.ns}\", \"\{value.name}\", \{value.schema_version.to_string()}).unwrap(), [\{args.join(", ")}]).unwrap()"
  }
}

///|
fn field_desc_expression(field : ResolvedField) -> String {
  "@core.FieldDesc::new(\{field.id.to_string()}, \"\{field.name}\", \{ref_fn_of(field.type_ref)}()).unwrap()"
}

///|
fn case_payload_expression(value : ResolvedCase) -> String {
  match value.payload {
    ResolvedPayload::Unit => "@core.CasePayload::unit()"
    ResolvedPayload::Tuple(items) => {
      let args : Array[String] = []
      for item in items {
        args.push(ref_fn_of(item) + "()")
      }
      "@core.CasePayload::tuple([\{args.join(", ")}]).unwrap()"
    }
    ResolvedPayload::Named(fields) => {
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
fn sorted_instances(schema : ResolvedSchema) -> Array[Instance] {
  let values : Array[Instance] = []
  for instance in schema.instances {
    values.push(instance)
  }
  // Insertion sort by deterministic type key.
  let mut i = 1
  while i < values.length() {
    let current = values[i]
    let mut j = i
    while j > 0 && type_ref_key(values[j - 1].type_ref) > type_ref_key(current.type_ref) {
      values[j] = values[j - 1]
      j = j - 1
    }
    values[j] = current
    i = i + 1
  }
  values
}

///|
pub fn public_instances(schema : ResolvedSchema) -> Array[Instance] {
  let ordered = sorted_instances(schema)
  let all : Map[String, Instance] = Map([])
  for instance in ordered {
    all.set(type_ref_key(instance.type_ref), instance)
  }
  let exposed_keys : Map[String, Unit] = Map([])
  let frontier : Array[TypeRef] = []
  for root in schema.roots {
    frontier.push(root)
  }
  let mut cursor = 0
  while cursor < frontier.length() {
    let value = frontier[cursor]
    cursor = cursor + 1
    // Walk the full TypeRef args tree; every Named occurrence is public identity.
    let stack : Array[TypeRef] = []
    stack.push(value)
    let mut walk = 0
    while walk < stack.length() {
      let current = stack[walk]
      walk = walk + 1
      let key = type_ref_key(current)
      if current.form == "named" {
        if all.contains(key) && !exposed_keys.contains(key) {
          exposed_keys.set(key, ())
          let instance = all.get(key).unwrap()
          // Schedule public members and their args.
          for field in instance.fields {
            if field.reflect {
              frontier.push(field.type_ref)
            }
          }
          for case_item in instance.cases {
            if case_item.reflect {
              match case_item.payload {
                ResolvedPayload::Unit => ()
                ResolvedPayload::Tuple(items) =>
                  for item in items {
                    frontier.push(item)
                  }
                ResolvedPayload::Named(fields) =>
                  for field in fields {
                    if field.reflect {
                      frontier.push(field.type_ref)
                    }
                  }
              }
            }
          }
        }
      }
      for arg in current.args {
        stack.push(arg)
      }
    }
  }
  let exposed : Array[Instance] = []
  for instance in ordered {
    if exposed_keys.contains(type_ref_key(instance.type_ref)) {
      exposed.push(instance)
    }
  }
  exposed
}

///|
pub fn generated_descriptors(schema : ResolvedSchema) -> String {
  let blocks : Array[String] = []
  for instance in public_instances(schema) {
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
      "@core.TypeDesc::structure(\{ref_fn_of(instance.type_ref)}(), \{instance.declaration.parameters.length().to_string()}, [\{fields.join(", ")}]).unwrap()"
    } else {
      "@core.TypeDesc::enumeration(\{ref_fn_of(instance.type_ref)}(), \{instance.declaration.parameters.length().to_string()}, [\{cases.join(", ")}]).unwrap()"
    }
    blocks.push(
      "fn \{desc_fn_of(instance.type_ref)}() -> @core.TypeDesc {\n  \{body}\n}\n",
    )
  }
  blocks.join("\n")
}

///|
pub fn generated_reflect_refs(schema : ResolvedSchema) -> String {
  let queue : Array[TypeRef] = []
  for root in schema.roots {
    queue.push(root)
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
  let seen : Map[String, Unit] = Map([])
  let collected : Array[TypeRef] = []
  let mut cursor = 0
  while cursor < queue.length() {
    let value = queue[cursor]
    cursor = cursor + 1
    let key = type_ref_key(value)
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
  let ordered : Array[TypeRef] = []
  for value in collected {
    ordered.push(value)
  }
  let mut i = 1
  while i < ordered.length() {
    let current = ordered[i]
    let mut j = i
    while j > 0 && type_ref_key(ordered[j - 1]) > type_ref_key(current) {
      ordered[j] = ordered[j - 1]
      j = j - 1
    }
    ordered[j] = current
    i = i + 1
  }
  let blocks : Array[String] = []
  for value in ordered {
    blocks.push(
      "fn \{ref_fn_of(value)}() -> @core.TypeRef {\n  \{ref_expression(value)}\n}\n",
    )
  }
  blocks.join("\n")
}

///|
pub fn generated_register(schema : ResolvedSchema) -> String {
  let descriptors : Array[String] = []
  for instance in public_instances(schema) {
    descriptors.push(desc_fn_of(instance.type_ref) + "()")
  }
  "pub fn register(builder : @registry.RegistryBuilder) -> Result[Unit, @core.ReflectError] {\n  builder.add_batch([\{descriptors.join(", ")}])\n}\n"
}
