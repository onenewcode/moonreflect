///|
/// Closed builtin or named identity. All fields and recursively ordered, read-only
/// arguments contribute to equality and hashing. This key cannot authorize a cast.
pub using @identity {type TypeRef}

///|
/// Closed field with positive id, source name, concrete type_ref and reflect flag.
/// Its type reference shares immutable arguments with the resolved graph.
pub struct ResolvedField {
  id : Int32
  name : String
  type_ref : TypeRef
  reflect : Bool
}

///|
/// Closed payload: Unit, ordered Tuple type references, or Named resolved fields.
/// Projection flags remain attached to named fields. Both collections retain
/// source-only data in read-only declaration order.
pub enum ResolvedPayload {
  Unit
  Tuple(ReadOnlyArray[TypeRef])
  Named(ReadOnlyArray[ResolvedField])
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
/// The read-only instance graph keeps all source members in declaration order.
/// Public projection is computed separately.
pub struct Instance {
  type_ref : TypeRef
  declaration : DeclarationExpr
  fields : ReadOnlyArray[ResolvedField]
  cases : ReadOnlyArray[ResolvedCase]
}

///|
/// Resolved declarations, requested root types and finite closed named instances.
/// `roots` preserves every input occurrence for diagnostics and counts.
/// `ordered_roots` contains one representative of each structural identity in
/// canonical order for both IR and generation. All collections are read-only.
pub struct ResolvedSchema {
  declarations : ReadOnlyArray[DeclarationExpr]
  roots : ReadOnlyArray[TypeRef]
  ordered_roots : ReadOnlyArray[TypeRef]
  instances : ReadOnlyArray[Instance]
}

///|
/// Closes an expression under environment using declarations and the local path.
/// Rejects missing parameters, unknown types, arity mismatches or depth beyond 64.
/// Shares already closed parameters. Copies new argument lists into read-only
/// arrays without changing the environment or declarations.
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
        @measure.advance_type_depth(depth),
      ) {
      Ok(value) => args.push(value)
      Err(err) => return Err(err)
    }
  }
  if expr.form == "builtin" {
    return Ok(@identity.builtin(expr.tag, args))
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
  Ok(@identity.named(expr.ns, expr.name, expr.schema_version, args))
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
      Ok(ResolvedPayload::Tuple(ReadOnlyArray::from_array(resolved[:])))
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
      Ok(ResolvedPayload::Named(ReadOnlyArray::from_array(resolved[:])))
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
  declarations : ReadOnlyArray[DeclarationExpr],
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
  slots : Map[TypeRef, Int32],
  queue : Array[Instance],
  trace : Array[Visit[TypeRef]],
  owner : Int32,
) -> Result[Unit, SchemaError] {
  if !@identity.is_within_depth_limit(value) {
    return Err(error("LimitExceeded", path, "type depth exceeds 64"))
  }
  if value.form == "builtin" {
    for index, arg in value.args {
      match
        add_instance(
          arg,
          "\{path}.args[\{index}]",
          declarations,
          slots,
          queue,
          trace,
          owner,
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
        slots,
        queue,
        trace,
        owner,
      ) {
      Ok(_) => ()
      Err(err) => return Err(err)
    }
  }
  let slot = match instance_action(queue.length(), slots.get(value)) {
    Reuse(previous) => {
      trace.push(Reference(owner, previous, value))
      return Ok(())
    }
    Append(slot) => slot
    Exhausted =>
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
  slots.set(value, slot)
  queue.push({
    type_ref: value,
    declaration,
    fields: ReadOnlyArray::from_array(fields[:]),
    cases: ReadOnlyArray::from_array(cases[:]),
  })
  trace.push(Reference(owner, slot, value))
  Ok(())
}

///|
/// Instantiates the finite closure of requested roots. Existing instances break
/// cycles. Each closed identity is checked for at most 64 argument edges before
/// resolving its references or arity, including after parameter substitution.
/// Excess depth or more than 10,000 distinct named instances returns LimitExceeded
/// with the originating source and local path. Failure discards partial results
/// without changing inputs, so the schema can be retried.
pub fn resolve_schema(
  schema : SchemaSet,
) -> Result[ResolvedSchema, SchemaError] {
  let declarations = declaration_map(schema.declarations)
  let slots : Map[TypeRef, Int32] = Map([])
  let queue : Array[Instance] = []
  let trace : Array[Visit[TypeRef]] = []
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
        slots,
        queue,
        trace,
        -1,
      ) {
      Ok(_) => ()
      Err(err) => return Err(err.with_source(schema.root_sources[index]))
    }
  }
  trace.push(Drained(-1))
  let mut cursor = 0
  while cursor < queue.length() && cursor < 10000 {
    let instance = queue[cursor]
    for index, field in instance.fields {
      match
        add_instance(
          field.type_ref,
          "\{instance.declaration.path}.fields[\{index}].type",
          declarations,
          slots,
          queue,
          trace,
          cursor,
        ) {
        Ok(_) => ()
        Err(err) => return Err(err.with_source(instance.declaration.source))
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
                slots,
                queue,
                trace,
                cursor,
              ) {
              Ok(_) => ()
              Err(err) =>
                return Err(err.with_source(instance.declaration.source))
            }
          }
        ResolvedPayload::Named(fields) =>
          for index, field in fields {
            match
              add_instance(
                field.type_ref,
                "\{instance.declaration.path}.cases[\{case_index}].payload.fields[\{index}].type",
                declarations,
                slots,
                queue,
                trace,
                cursor,
              ) {
              Ok(_) => ()
              Err(err) =>
                return Err(err.with_source(instance.declaration.source))
            }
          }
      }
    }
    trace.push(Drained(cursor))
    cursor = @measure.advance_instance_cursor(cursor, queue.length())
  }
  let keys = queue.map(fn(instance) { instance.type_ref })
  if !closed_worklist(
      ReadOnlyArray::from_array(keys[:]),
      ReadOnlyArray::from_array(trace[:]),
    ) {
    return Err(error("InvalidSchema", "roots", "inconsistent instance closure"))
  }
  let requested = ReadOnlyArray::from_array(roots[:])
  Ok({
    declarations: schema.declarations,
    roots: requested,
    ordered_roots: distinct_roots(requested),
    instances: ReadOnlyArray::from_array(queue[:]),
  })
}
