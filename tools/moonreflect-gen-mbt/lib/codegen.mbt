///|
pub const GENERATOR_NAME : String = "moonreflect-gen-mbt"

///|
pub const GENERATOR_VERSION : String = "native-1"

///|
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
pub fn source_type_ref(value : TypeRef) -> String {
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
fn type_params(declaration : DeclarationExpr) -> String {
  if declaration.parameters.is_empty() {
    ""
  } else {
    "[" + declaration.parameters.join(", ") + "]"
  }
}

///|
fn source_type_expr(expr : TypeExpr) -> String {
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
fn source_declaration(declaration : DeclarationExpr) -> String {
  let params = type_params(declaration)
  if declaration.kind == "struct" {
    let lines : Array[String] = []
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
    lines.push(
      "pub fn\{params} \{declaration.name}::new(\{arguments.join(", ")}) -> \{declaration.name}\{params} {",
    )
    if values.is_empty() {
      lines.push("  {  }")
    } else {
      lines.push("  { \{values.join(", ")}, }")
    }
    lines.push("}")
    lines.join("\n")
  } else {
    let repr = declaration.name + "Repr"
    let lines : Array[String] = []
    lines.push("priv enum \{repr}\{params} {")
    for case_item in declaration.cases {
      let payload = match case_item.payload {
        PayloadExpr::Unit => ""
        PayloadExpr::Tuple(items) => {
          let types : Array[String] = []
          for item in items {
            types.push(source_type_expr(item))
          }
          "(" + types.join(", ") + ")"
        }
        PayloadExpr::Named(fields) => {
          let types : Array[String] = []
          for field in fields {
            types.push(source_type_expr(field.type_expr))
          }
          "(" + types.join(", ") + ")"
        }
      }
      lines.push("  \{case_item.name}\{payload}")
    }
    lines.push("}")
    lines.push("")
    lines.push("pub struct \{declaration.name}\{params} {")
    lines.push("  priv repr : \{repr}\{params}")
    lines.push("}")
    lines.push("")
    for case_item in declaration.cases {
      let params_list : Array[String] = []
      let values : Array[String] = []
      match case_item.payload {
        PayloadExpr::Unit => ()
        PayloadExpr::Tuple(items) =>
          for index, item in items {
            params_list.push(
              "item_\{index.to_string()} : \{source_type_expr(item)}",
            )
            values.push("item_\{index.to_string()}")
          }
        PayloadExpr::Named(fields) =>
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
pub fn validate_source_names(
  schema : ResolvedSchema,
) -> Result[Unit, SchemaError] {
  let names : Map[String, Unit] = Map([])
  for declaration in schema.declarations {
    if reserved_type_name(declaration.name) {
      return Err(
        error("InvalidSchema", declaration.path, "reserved generated type name").with_source(
          declaration.source,
        ),
      )
    }
    for index, parameter in declaration.parameters {
      if reserved_type_name(parameter) {
        return Err(
          error(
            "InvalidSchema",
            declaration.path + ".parameters[\{index}]",
            "reserved type parameter",
          ).with_source(declaration.source),
        )
      }
    }
    if names.contains(declaration.name) {
      return Err(
        error(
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
          error(
            "DescriptorConflict",
            declaration.path,
            "generated repr name collision \{repr}",
          ).with_source(declaration.source),
        )
      }
      names.set(repr, ())
    }
  }
  Ok(())
}

///|
pub fn generate_types_checked(
  schema : ResolvedSchema,
) -> Result[String, SchemaError] {
  match validate_source_names(schema) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  Ok(generated_types_unchecked(schema))
}

///|
pub fn generated_types(schema : ResolvedSchema) -> String {
  generated_types_unchecked(schema)
}

///|
fn generated_types_unchecked(schema : ResolvedSchema) -> String {
  let blocks : Array[String] = []
  blocks.push("// Generated by moonreflect-gen-mbt. DO NOT EDIT.")
  blocks.push("")
  let ordered : Array[DeclarationExpr] = []
  for declaration in schema.declarations {
    ordered.push(declaration)
  }
  ordered.sort_by(compare_declarations)
  for declaration in ordered {
    blocks.push(source_declaration(declaration))
  }
  blocks.join("\n") + "\n"
}

///|
pub fn generated_moon_pkg() -> String {
  "import {\n  \"moonreflect/moonreflect/core\",\n  \"moonreflect/moonreflect/registry\",\n  \"moonreflect/moonreflect/access\",\n}\n"
}

///|
pub fn generated_manifest(digest : String) -> String {
  "{\n  \"generator\": \"\{GENERATOR_NAME}\",\n  \"version\": \"\{GENERATOR_VERSION}\",\n  \"format_version\": 1,\n  \"schema_digest\": \"\{digest}\",\n  \"files\": [\"moon.pkg\", \"reflect.generated.mbt\", \"types.generated.mbt\"]\n}\n"
}

///|
fn reserved_type_name(name : String) -> Bool {
  match name {
    "Unit"
    | "Bool"
    | "Int"
    | "Int64"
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
