///|
priv enum IRType[Child] {
  Parameter(String)
  Builtin(String, Child)
  Named(String, String, Int32, Child)
}

///|
fn[Atom : Eq] same_tag(
  left : Atom,
  right : Atom,
) -> Bool where {
  proof_ensure: result => result == (left == right),
} {
  left == right
}

///|
fn reference_shape(
  value : TypeRef,
  builtin : String,
) -> IRType[TypeRef] where {
  proof_ensure: result => {
    match result {
      Parameter(_) => false
      Builtin(tag, args) =>
        same_item(value.form, builtin) &&
        same_item(tag, value.tag) &&
        same_item(args, value)
      Named(ns, name, version, args) =>
        !identical_token(value.form, builtin) &&
        same_item(ns, value.ns) &&
        same_item(name, value.name) &&
        version == value.schema_version &&
        same_item(args, value)
    }
  },
} {
  if same_tag(value.form, builtin) {
    Builtin(value.tag, value)
  } else {
    Named(value.ns, value.name, value.schema_version, value)
  }
}

///|
fn expression_shape(
  value : TypeExpr,
  param : String,
  builtin : String,
) -> IRType[TypeExpr] where {
  proof_ensure: result => {
    match result {
      Parameter(name) =>
        same_item(value.form, param) && same_item(name, value.parameter)
      Builtin(tag, args) =>
        !identical_token(value.form, param) &&
        same_item(value.form, builtin) &&
        same_item(tag, value.tag) &&
        same_item(args, value)
      Named(ns, name, version, args) =>
        !identical_token(value.form, param) &&
        !identical_token(value.form, builtin) &&
        same_item(ns, value.ns) &&
        same_item(name, value.name) &&
        version == value.schema_version &&
        same_item(args, value)
    }
  },
} {
  if same_tag(value.form, param) {
    Parameter(value.parameter)
  } else if same_tag(value.form, builtin) {
    Builtin(value.tag, value)
  } else {
    Named(value.ns, value.name, value.schema_version, value)
  }
}

///|
priv enum IRBody {
  Fields(ReadOnlyArray[FieldExpr])
  Cases(ReadOnlyArray[CaseExpr])
}

///|
priv struct IRDeclaration {
  ns : String
  name : String
  version : Int32
  parameters : ReadOnlyArray[String]
  kind : String
  body : IRBody
}

///|
fn declaration_shape(
  decl : DeclarationExpr,
  struct_tag : String,
) -> IRDeclaration where {
  proof_ensure: result => {
    same_item(result.ns, decl.ns) &&
    same_item(result.name, decl.name) &&
    result.version == decl.schema_version &&
    same_item(result.parameters, decl.parameters) &&
    same_item(result.kind, decl.kind) &&
    (match result.body {
      Fields(fields) =>
        same_item(decl.kind, struct_tag) && same_item(fields, decl.fields)
      Cases(cases) =>
        !identical_token(decl.kind, struct_tag) && same_item(cases, decl.cases)
    })
  },
} {
  let body = if same_tag(decl.kind, struct_tag) {
    IRBody::Fields(decl.fields)
  } else {
    IRBody::Cases(decl.cases)
  }
  {
    ns: decl.ns,
    name: decl.name,
    version: decl.schema_version,
    parameters: decl.parameters,
    kind: decl.kind,
    body,
  }
}

///|
fn payload_field_shape(
  field : PayloadFieldExpr,
) -> FieldExpr where {
  proof_ensure: result => {
    result.id == field.id &&
    same_item(result.name, field.name) &&
    same_item(result.type_expr, field.type_expr) &&
    result.reflect == field.reflect
  },
} {
  {
    id: field.id,
    name: field.name,
    type_expr: field.type_expr,
    reflect: field.reflect,
  }
}

///|
fn instance_identity(
  instance : Instance,
) -> TypeRef where {
  proof_ensure: result => same_item(result, instance.type_ref),
} {
  instance.type_ref
}
