///|
/// Closed structural identity. form chooses builtin tag or named ns/name/version;
/// args keeps generic argument order. Derived Eq and Hash include every field and
/// ordered argument. Internal clients must keep these arrays stable once used as keys;
/// this identity is never a cast witness.
#derive(Eq, Hash)
pub struct TypeRef {
  form : String
  tag : String
  ns : String
  name : String
  schema_version : Int32
  args : Array[TypeRef]
}

///|
/// Closed field with positive id, source name, concrete type_ref and reflect flag.
/// Readers do not mutate its internal type-argument arrays.
pub struct ResolvedField {
  id : Int32
  name : String
  type_ref : TypeRef
  reflect : Bool
}

///|
/// Closed payload: Unit, ordered Tuple type references, or Named resolved fields.
/// Projection flags remain attached to named fields; source-only data is retained.
pub enum ResolvedPayload {
  Unit
  Tuple(Array[TypeRef])
  Named(Array[ResolvedField])
}

///|
/// Closed case id/name, payload and reflect authorization. Hidden cases remain
/// in source representation but are excluded from the public reflection graph.
pub struct ResolvedCase {
  id : Int32
  name : String
  payload : ResolvedPayload
  reflect : Bool
}

///|
/// One closed named type_ref, its originating declaration and concrete fields/cases.
/// The instance graph keeps all source members; public projection is computed separately.
pub struct Instance {
  type_ref : TypeRef
  declaration : DeclarationExpr
  fields : Array[ResolvedField]
  cases : Array[ResolvedCase]
}

///|
/// Resolved declarations, requested root types and finite closed named instances.
/// Collections are internal working data: consumers may copy and sort outer arrays
/// but must not mutate the shared graph during deterministic generation.
pub struct ResolvedSchema {
  declarations : Array[DeclarationExpr]
  roots : Array[TypeRef]
  instances : Array[Instance]
}

///|
fn ref_depth(value : TypeRef) -> Int32 {
  let mut depth = 0
  for arg in value.args {
    let child = ref_depth(arg)
    if child > depth {
      depth = child
    }
  }
  if value.args.is_empty() {
    0
  } else {
    depth + 1
  }
}

///|
/// Closes an expression under environment using declarations and the local path.
/// Rejects missing parameters, unknown types, arity mismatches or depth beyond 64.
/// Reads environment/maps and returns new argument arrays without changing inputs.
pub fn resolve_type_expr(
  expr : TypeExpr,
  environment : Map[String, TypeRef],
  declarations : Map[String, DeclarationExpr],
  path : String,
  depth : Int32,
) -> Result[TypeRef, SchemaError] {
  if depth > 64 {
    return Err(error("LimitExceeded", path, "type depth exceeds 64"))
  }
  if expr.form == "param" {
    return match environment.get(expr.parameter) {
      Some(value) => Ok(value)
      None =>
        Err(error("InvalidSchema", path, "unbound parameter \{expr.parameter}"))
    }
  }
  let args : Array[TypeRef] = []
  for index, arg in expr.args {
    match
      resolve_type_expr(
        arg,
        environment,
        declarations,
        "\{path}.args[\{index}]",
        depth + 1,
      ) {
      Ok(value) => args.push(value)
      Err(err) => return Err(err)
    }
  }
  if expr.form == "builtin" {
    return Ok({
      form: "builtin",
      tag: expr.tag,
      ns: "",
      name: "",
      schema_version: 0,
      args,
    })
  }
  let key = "\{expr.ns}:\{expr.name}:\{expr.schema_version.to_string()}"
  let declaration = match declarations.get(key) {
    Some(value) => value
    None =>
      return Err(
        error("UnresolvedType", path, "unresolved named type \{expr.name}"),
      )
  }
  if args.length() != declaration.parameters.length() {
    return Err(error("InvalidArity", path, "named arity mismatch"))
  }
  Ok({
    form: "named",
    tag: "",
    ns: expr.ns,
    name: expr.name,
    schema_version: expr.schema_version,
    args,
  })
}

///|
fn resolve_field(
  field : FieldExpr,
  environment : Map[String, TypeRef],
  declarations : Map[String, DeclarationExpr],
  path : String,
) -> Result[ResolvedField, SchemaError] {
  match resolve_type_expr(field.type_expr, environment, declarations, path, 1) {
    Ok(value) =>
      Ok({
        id: field.id,
        name: field.name,
        type_ref: value,
        reflect: field.reflect,
      })
    Err(err) => Err(err)
  }
}

///|
fn resolve_payload_field(
  field : PayloadFieldExpr,
  environment : Map[String, TypeRef],
  declarations : Map[String, DeclarationExpr],
  path : String,
) -> Result[ResolvedField, SchemaError] {
  match resolve_type_expr(field.type_expr, environment, declarations, path, 1) {
    Ok(value) =>
      Ok({
        id: field.id,
        name: field.name,
        type_ref: value,
        reflect: field.reflect,
      })
    Err(err) => Err(err)
  }
}

///|
fn resolve_case(
  case_item : CaseExpr,
  environment : Map[String, TypeRef],
  declarations : Map[String, DeclarationExpr],
  path : String,
) -> Result[ResolvedCase, SchemaError] {
  let payload = match case_item.payload {
    PayloadExpr::Unit => Ok(ResolvedPayload::Unit)
    PayloadExpr::Tuple(items) => {
      let resolved : Array[TypeRef] = []
      for index, item in items {
        match
          resolve_type_expr(
            item,
            environment,
            declarations,
            "\{path}.items[\{index}]",
            1,
          ) {
          Ok(value) => resolved.push(value)
          Err(err) => return Err(err)
        }
      }
      Ok(ResolvedPayload::Tuple(resolved))
    }
    PayloadExpr::Named(fields) => {
      let resolved : Array[ResolvedField] = []
      for index, field in fields {
        match
          resolve_payload_field(
            field,
            environment,
            declarations,
            "\{path}.fields[\{index}].type",
          ) {
          Ok(value) => resolved.push(value)
          Err(err) => return Err(err)
        }
      }
      Ok(ResolvedPayload::Named(resolved))
    }
  }
  match payload {
    Ok(value) =>
      Ok({
        id: case_item.id,
        name: case_item.name,
        payload: value,
        reflect: case_item.reflect,
      })
    Err(err) => Err(err)
  }
}

///|
fn declaration_map(
  declarations : Array[DeclarationExpr],
) -> Map[String, DeclarationExpr] {
  let result : Map[String, DeclarationExpr] = Map([])
  for declaration in declarations {
    result.set(declaration_key(declaration), declaration)
  }
  result
}

///|
fn add_instance(
  value : TypeRef,
  path : String,
  declarations : Map[String, DeclarationExpr],
  instances : Map[TypeRef, Instance],
  queue : Array[TypeRef],
) -> Result[Unit, SchemaError] {
  if ref_depth(value) > 64 {
    return Err(error("LimitExceeded", path, "type depth exceeds 64"))
  }
  if value.form == "builtin" {
    for index, arg in value.args {
      match
        add_instance(
          arg,
          "\{path}.args[\{index}]",
          declarations,
          instances,
          queue,
        ) {
        Ok(_) => ()
        Err(err) => return Err(err)
      }
    }
    return Ok(())
  }
  let key = "\{value.ns}:\{value.name}:\{value.schema_version.to_string()}"
  let declaration = match declarations.get(key) {
    Some(value) => value
    None =>
      return Err(
        error("UnresolvedType", path, "unresolved named type \{value.name}"),
      )
  }
  if value.args.length() != declaration.parameters.length() {
    return Err(error("InvalidArity", path, "named arity mismatch"))
  }
  for index, arg in value.args {
    match
      add_instance(
        arg,
        "\{path}.args[\{index}]",
        declarations,
        instances,
        queue,
      ) {
      Ok(_) => ()
      Err(err) => return Err(err)
    }
  }
  if instances.contains(value) {
    return Ok(())
  }
  if @proof.admit_instance(instances.length(), 10000) < 0 {
    return Err(error("LimitExceeded", path, "instance budget exceeded"))
  }
  let environment : Map[String, TypeRef] = Map([])
  for index, parameter in declaration.parameters {
    environment.set(parameter, value.args[index])
  }
  let fields : Array[ResolvedField] = []
  for index, field in declaration.fields {
    match
      resolve_field(
        field,
        environment,
        declarations,
        "\{declaration.path}.fields[\{index}].type",
      ) {
      Ok(value) => fields.push(value)
      Err(err) => return Err(err)
    }
  }
  let cases : Array[ResolvedCase] = []
  for index, case_item in declaration.cases {
    match
      resolve_case(
        case_item,
        environment,
        declarations,
        "\{declaration.path}.cases[\{index}].payload",
      ) {
      Ok(value) => cases.push(value)
      Err(err) => return Err(err)
    }
  }
  instances.set(value, { type_ref: value, declaration, fields, cases, })
  queue.push(value)
  Ok(())
}

///|
/// Instantiates the finite closure of requested roots. Existing instances break
/// recursive cycles; nesting beyond 64 and more than 10,000 instances are rejected
/// as LimitExceeded with safe source/local path. Unbounded generic expansion is
/// rejected rather than recursively generating forever. Inputs are read without mutation.
pub fn resolve_schema(
  schema : SchemaSet,
) -> Result[ResolvedSchema, SchemaError] {
  let declarations = declaration_map(schema.declarations)
  let instances : Map[TypeRef, Instance] = Map([])
  let queue : Array[TypeRef] = []
  let roots : Array[TypeRef] = []
  for index, root in schema.roots {
    match
      resolve_type_expr(
        root,
        Map([]),
        declarations,
        schema.root_paths[index],
        1,
      ) {
      Ok(value) => roots.push(value)
      Err(err) => return Err(err.with_source(schema.root_sources[index]))
    }
  }
  for index, root in roots {
    match
      add_instance(
        root,
        schema.root_paths[index],
        declarations,
        instances,
        queue,
      ) {
      Ok(_) => ()
      Err(err) => return Err(err.with_source(schema.root_sources[index]))
    }
  }
  let mut cursor = 0
  while cursor < queue.length() {
    let instance = instances.get(queue[cursor]).unwrap()
    for index, field in instance.fields {
      match
        add_instance(
          field.type_ref,
          "\{instance.declaration.path}.fields[\{index}].type",
          declarations,
          instances,
          queue,
        ) {
        Ok(_) => ()
        Err(err) =>
          return Err(
            err.with_source(
              schema.sources
              .get(declaration_key(instance.declaration))
              .unwrap_or(""),
            ),
          )
      }
    }
    for case_index, case_item in instance.cases {
      match case_item.payload {
        ResolvedPayload::Unit => ()
        ResolvedPayload::Tuple(items) =>
          for index, item in items {
            match
              add_instance(
                item,
                "\{instance.declaration.path}.cases[\{case_index}].payload.items[\{index}]",
                declarations,
                instances,
                queue,
              ) {
              Ok(_) => ()
              Err(err) =>
                return Err(
                  err.with_source(
                    schema.sources
                    .get(declaration_key(instance.declaration))
                    .unwrap_or(""),
                  ),
                )
            }
          }
        ResolvedPayload::Named(fields) =>
          for index, field in fields {
            match
              add_instance(
                field.type_ref,
                "\{instance.declaration.path}.cases[\{case_index}].payload.fields[\{index}].type",
                declarations,
                instances,
                queue,
              ) {
              Ok(_) => ()
              Err(err) =>
                return Err(
                  err.with_source(
                    schema.sources
                    .get(declaration_key(instance.declaration))
                    .unwrap_or(""),
                  ),
                )
            }
          }
      }
    }
    cursor = @proof.advance_instance_cursor(cursor, queue.length())
  }
  let result : Array[Instance] = []
  for value in queue {
    result.push(instances.get(value).unwrap())
  }
  Ok({ declarations: schema.declarations, roots, instances: result, })
}
