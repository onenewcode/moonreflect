///|
/// Manifest producer identity retained from the native-1 compatibility protocol.
pub const GENERATOR_NAME : String = "moonreflect-gen-mbt"

///|
/// Generated runtime protocol version. Documentation comments do not change the
/// native-1 runtime API, identity, projection, encoding or ownership-header semantics.
pub const GENERATOR_VERSION : String = "native-1"

///|
/// Renders a validated builtin tag with correctly sized source-type arguments.
/// The caller establishes arity through schema validation; unknown tags render Unsupported.
pub fn source_builtin(tag : String, args : Array[String]) -> String {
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
/// Renders a resolved schema identity as a MoonBit source type, preserving
/// ordered generic arguments. No input is retained or mutated.
pub fn source_type_ref(value : @schema.TypeRef) -> String {
  if value.form == "builtin" {
    let args : Array[String] = []
    for arg in value.args {
      args.push(source_type_ref(arg))
    }
    source_builtin(value.tag, args)
  } else {
    let base = if value.args.is_empty() {
      value.name
    } else {
      let args : Array[String] = []
      for arg in value.args {
        args.push(source_type_ref(arg))
      }
      value.name + "[" + args.join(", ") + "]"
    }
    base
  }
}

///|
fn type_params(declaration : @schema.DeclarationExpr) -> String {
  if declaration.parameters.is_empty() {
    ""
  } else {
    "[" + declaration.parameters.join(", ") + "]"
  }
}

///|
fn source_type_expr(expr : @schema.TypeExpr) -> String {
  if expr.form == "param" {
    expr.parameter
  } else if expr.form == "builtin" {
    let args : Array[String] = []
    for arg in expr.args {
      args.push(source_type_expr(arg))
    }
    source_builtin(expr.tag, args)
  } else if expr.args.is_empty() {
    expr.name
  } else {
    let args : Array[String] = []
    for arg in expr.args {
      args.push(source_type_expr(arg))
    }
    expr.name + "[" + args.join(", ") + "]"
  }
}

///|
fn declaration_docs(
  declaration : @schema.DeclarationExpr,
  projected : Bool,
) -> Array[String] {
  let lines = [
    "///|",
    "/// Schema-owned \{declaration.kind} `\{declaration.ns}.\{declaration.name}` at schema version \{declaration.schema_version}.",
    "/// Representation is private; use the generated constructors.",
    "/// Type identity describes the schema and never permits an arbitrary cast.",
  ]
  if !declaration.parameters.is_empty() {
    lines.push(
      "/// Type parameters, in order: `\{declaration.parameters.join("`, `")}`.",
    )
  }
  if declaration.kind == "struct" {
    for field in declaration.fields {
      let exposure = if projected && field.reflect {
        "included"
      } else {
        "excluded"
      }
      lines.push(
        "/// Field `\{field.name}` (id \{field.id}) has type `\{source_type_expr(field.type_expr)}` and is \{exposure} in this projection.",
      )
    }
  } else {
    for item in declaration.cases {
      let exposure = if projected && item.reflect {
        "included"
      } else {
        "excluded"
      }
      lines.push(
        "/// Case `\{item.name}` (id \{item.id}) is \{exposure} in this projection.",
      )
    }
  }
  lines.push(
    "/// Constructors retain supplied values, including mutable nested arrays; construction is not a snapshot.",
  )
  if projected {
    lines.push(
      "/// Snapshot through a generated typed root adapter to obtain recursively isolated projected values.",
    )
  } else {
    lines.push(
      "/// This declaration is outside the public graph of the selected roots. Registration omits its descriptors.",
    )
  }
  lines
}

///|
fn source_declaration(
  declaration : @schema.DeclarationExpr,
  projected : Bool,
) -> String {
  let params = type_params(declaration)
  if declaration.kind == "struct" {
    let lines : Array[String] = declaration_docs(declaration, projected)
    // Source-only fields have constructors but deliberately no generated reader.
    if !projected || !declaration.fields.filter(fn(f) { !f.reflect }).is_empty() {
      lines.push("#warnings(\"-unused_field\")")
    }
    lines.push("pub struct \{declaration.name}\{params} {")
    for field in declaration.fields {
      lines.push("  priv \{field.name} : \{source_type_expr(field.type_expr)}")
    }
    lines.push("}")
    lines.push("")
    let arguments : Array[String] = []
    let values : Array[String] = []
    for field in declaration.fields {
      arguments.push("\{field.name} : \{source_type_expr(field.type_expr)}")
      values.push(field.name)
    }
    lines.push("///|")
    lines.push(
      "/// Constructs `\{declaration.name}` from its schema fields in declaration order.",
    )
    for field in declaration.fields {
      lines.push(
        "/// `\{field.name}` supplies field id \{field.id} as `\{source_type_expr(field.type_expr)}`.",
      )
    }
    lines.push(
      "/// Retains inputs without validation or deep copying and returns a fresh private representation.",
    )
    lines.push(
      "/// Keep referenced mutable state stable while a typed adapter samples it; snapshot errors follow runtime limits.",
    )
    lines.push(
      "pub fn\{params} \{declaration.name}::new(\{arguments.join(", ")}) -> \{declaration.name}\{params} {",
    )
    if values.is_empty() {
      lines.push("  \{declaration.name}::{  }")
    } else {
      lines.push("  { \{values.join(", ")}, }")
    }
    lines.push("}")
    lines.join("\n")
  } else {
    let repr = declaration.name + "Repr"
    let lines : Array[String] = []
    if !projected {
      lines.push("#warnings(\"-unused_constructor-unused_field\")")
    } else if has_hidden_payload(declaration) {
      lines.push("#warnings(\"-unused_field\")")
    }
    lines.push("priv enum \{repr}\{params} {")
    for case_item in declaration.cases {
      let payload = match case_item.payload {
        @schema.PayloadExpr::Unit => ""
        @schema.PayloadExpr::Tuple(items) => {
          let types : Array[String] = []
          for item in items {
            types.push(source_type_expr(item))
          }
          "(" + types.join(", ") + ")"
        }
        @schema.PayloadExpr::Named(fields) => {
          let types : Array[String] = []
          for field in fields {
            types.push(source_type_expr(field.type_expr))
          }
          if types.is_empty() {
            ""
          } else {
            "(" + types.join(", ") + ")"
          }
        }
      }
      lines.push("  \{case_item.name}\{payload}")
    }
    lines.push("}")
    lines.push("")
    for line in declaration_docs(declaration, projected) {
      lines.push(line)
    }
    if !projected {
      lines.push("#warnings(\"-unused_field\")")
    }
    lines.push("pub struct \{declaration.name}\{params} {")
    lines.push("  priv repr : \{repr}\{params}")
    lines.push("}")
    lines.push("")
    for case_item in declaration.cases {
      let params_list : Array[String] = []
      let values : Array[String] = []
      match case_item.payload {
        @schema.PayloadExpr::Unit => ()
        @schema.PayloadExpr::Tuple(items) =>
          for index, item in items {
            params_list.push(
              "item_\{index.to_string()} : \{source_type_expr(item)}",
            )
            values.push("item_\{index.to_string()}")
          }
        @schema.PayloadExpr::Named(fields) =>
          for field in fields {
            params_list.push(
              "\{field.name} : \{source_type_expr(field.type_expr)}",
            )
            values.push(field.name)
          }
      }
      let payload = if values.is_empty() {
        "\{repr}::\{case_item.name}"
      } else {
        "\{repr}::\{case_item.name}(\{values.join(", ")})"
      }
      lines.push("///|")
      lines.push(
        "/// Constructs case `\{case_item.name}` (id \{case_item.id}) of `\{declaration.name}`.",
      )
      match case_item.payload {
        @schema.PayloadExpr::Unit =>
          lines.push("/// This unit case has no payload.")
        @schema.PayloadExpr::Tuple(items) =>
          for index, item in items {
            lines.push(
              "/// `item_\{index}` supplies tuple slot \{index} as `\{source_type_expr(item)}`.",
            )
          }
        @schema.PayloadExpr::Named(fields) => {
          if projected && fields.is_empty() && case_item.reflect {
            lines.push(
              "/// The named payload has zero fields and retains its named shape in reflection.",
            )
          }
          for field in fields {
            lines.push(
              "/// `\{field.name}` supplies payload field id \{field.id} as `\{source_type_expr(field.type_expr)}`.",
            )
          }
        }
      }
      if !projected {
        lines.push(
          "/// This source case belongs to a type outside the selected public graph.",
        )
      } else if case_item.reflect {
        lines.push(
          "/// The generated adapter projects only authorized payload members within runtime snapshot budgets.",
        )
      } else {
        lines.push(
          "/// The source case remains constructible; its adapter returns ProjectionUnavailable at the nearest public parent path, without the hidden case id.",
        )
      }
      lines.push(
        "/// Retains payload values, including nested mutable arrays, without copying; returns a fresh private representation.",
      )
      lines.push(
        "pub fn\{params} \{declaration.name}::new_\{case_item.name}(\{params_list.join(", ")}) -> \{declaration.name}\{params} {",
      )
      lines.push("  { repr: \{payload}, }")
      lines.push("}")
      lines.push("")
    }
    lines.join("\n")
  }
}

///|
fn has_hidden_payload(declaration : @schema.DeclarationExpr) -> Bool {
  for item in declaration.cases {
    match item.payload {
      @schema.PayloadExpr::Unit => ()
      @schema.PayloadExpr::Tuple(_) => if !item.reflect { return true }
      @schema.PayloadExpr::Named(fields) =>
        for field in fields {
          if !item.reflect || !field.reflect {
            return true
          }
        }
    }
  }
  false
}

///|
/// Rejects reserved names, duplicate source names and generated representation
/// collisions before any output is written. Errors retain declaration source/path.
pub fn validate_source_names(
  schema : @schema.ResolvedSchema,
) -> Result[Unit, @schema.SchemaError] {
  let names : Map[String, Unit] = Map([])
  for declaration in schema.declarations {
    if reserved_type_name(declaration.name) {
      return Err(
        @schema.error(
          "InvalidSchema",
          declaration.path,
          "reserved generated type name",
        ).with_source(declaration.source),
      )
    }
    if names.contains(declaration.name) {
      return Err(
        @schema.error(
          "DescriptorConflict",
          declaration.path,
          "duplicate generated type name \{declaration.name}",
        ).with_source(declaration.source),
      )
    }
    names.set(declaration.name, ())
    if declaration.kind == "enum" {
      let repr = declaration.name + "Repr"
      if names.contains(repr) {
        return Err(
          @schema.error(
            "DescriptorConflict",
            declaration.path,
            "generated repr name collision \{repr}",
          ).with_source(declaration.source),
        )
      }
      names.set(repr, ())
    }
  }
  // A type parameter must not shadow a later declaration or private enum repr.
  for declaration in schema.declarations {
    for index, parameter in declaration.parameters {
      if reserved_type_name(parameter) || names.contains(parameter) {
        return Err(
          @schema.error(
            "InvalidSchema",
            declaration.path + ".parameters[\{index}]",
            "reserved or shadowing type parameter",
          ).with_source(declaration.source),
        )
      }
    }
  }
  Ok(())
}

///|
/// Validates source names, then distinct root adapter names, before rendering
/// schema-owned types and public constructors. A public symbol collision returns
/// `DescriptorConflict` at `roots`. Errors leave all inputs unchanged.
pub fn generate_types_checked(
  schema : @schema.ResolvedSchema,
) -> Result[String, @schema.SchemaError] {
  match validate_source_names(schema) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  match validate_public_symbols(schema) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  Ok(generated_types_unchecked(schema))
}

///|
/// Renders source types and constructors deterministically from a resolved schema.
/// The caller must already validate generated source names; no filesystem work occurs.
pub fn generated_types(schema : @schema.ResolvedSchema) -> String {
  generated_types_unchecked(schema)
}

///|
fn generated_types_unchecked(schema : @schema.ResolvedSchema) -> String {
  let blocks : Array[String] = []
  blocks.push("// Generated by moonreflect-gen-mbt. DO NOT EDIT.")
  blocks.push("")
  let projected : Map[String, Unit] = Map([])
  for instance in public_graph(schema) {
    projected.set(instance.declaration.name, ())
  }
  for declaration in @schema.ordered_declarations(schema) {
    blocks.push(
      source_declaration(declaration, projected.contains(declaration.name)),
    )
  }
  blocks.join("\n") + "\n"
}

///|
/// Returns package configuration importing runtime core, registry and access.
/// The consumer module must depend on moonreflect/moonreflect@0.1.0.
pub fn generated_moon_pkg() -> String {
  "import {\n  \"moonreflect/moonreflect/core\",\n  \"moonreflect/moonreflect/registry\",\n  \"moonreflect/moonreflect/access\",\n}\n"
}

///|
/// Renders the legacy manifest header with a supplied canonical-schema digest.
/// The output coordinator adds exact formatted file digests for actual generation.
pub fn generated_manifest(digest : String) -> String {
  "{\n  \"generator\": \"\{GENERATOR_NAME}\",\n  \"version\": \"\{GENERATOR_VERSION}\",\n  \"format_version\": 1,\n  \"schema_digest\": \"\{digest}\",\n  \"files\": [\"moon.pkg\", \"reflect.generated.mbt\", \"types.generated.mbt\"]\n}\n"
}

///|
/// Tests whether a source name would shadow a builtin or required runtime type.
pub fn reserved_type_name(name : String) -> Bool {
  match name {
    "Unit"
    | "Bool"
    | "Byte"
    | "Bytes"
    | "BytesView"
    | "Char"
    | "StringView"
    | "Float"
    | "Int"
    | "Int16"
    | "Int32"
    | "Int64"
    | "UInt"
    | "UInt16"
    | "UInt32"
    | "UInt64"
    | "Error"
    | "FixedArray"
    | "ReadOnlyArray"
    | "FuncRef"
    | "Double"
    | "String"
    | "Array"
    | "Option"
    | "Result"
    | "Value"
    | "TypeRef"
    | "TypeDesc"
    | "FieldDesc"
    | "CaseDesc"
    | "CasePayload"
    | "TypeKey"
    | "TypeKind"
    | "ErrorCode"
    | "PathSegment"
    | "ReflectError"
    | "Adapter"
    | "SnapshotSession"
    | "SnapshotLimits"
    | "Registry"
    | "RegistryBuilder"
    | "GraphLimits" => true
    _ => false
  }
}
