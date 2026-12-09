///|
fn composite_error(code : ErrorCode, path : Array[PathSegment]) -> ReflectError {
  ReflectError::new(code, path)
}

///|
fn check_child(
  child : Value,
  expected : TypeRef,
  path : Array[PathSegment],
  node_count : Int32,
  depth : Int32,
) -> Result[(Int32, Int32), ReflectError] {
  if child.type_ref_value != expected {
    return Err(composite_error(TypeMismatch, path))
  }
  if child.depth_value >= 64 {
    return Err(composite_error(LimitExceeded, path))
  }
  if child.node_count_value > 100000 - node_count {
    return Err(composite_error(LimitExceeded, path))
  }
  let next_node_count = node_count + child.node_count_value
  let next_depth = depth.max(child.depth_value + 1)
  Ok((next_node_count, next_depth))
}

///|
fn check_ref(
  type_ref : TypeRef,
  tag : BuiltinTag,
) -> Result[Array[TypeRef], ReflectError] {
  match type_ref.builtin_tag() {
    Some(actual) if actual == tag => Ok(type_ref.arguments.copy())
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::structure(
  desc : TypeDesc,
  fields : Array[(Int32, Value)],
) -> Result[Value, ReflectError] {
  if fields.length() > 10000 {
    return Err(composite_error(LimitExceeded, []))
  }
  match desc.repr {
    Structure(expected_fields) => {
      if fields.length() != expected_fields.length() {
        return Err(composite_error(TypeMismatch, []))
      }
      for i, (id, _) in fields {
        if id != expected_fields[i].id_value {
          return Err(composite_error(TypeMismatch, []))
        }
      }
      let mut node_count : Int32 = 1
      let mut depth : Int32 = 0
      for i, (id, child) in fields {
        let expected = expected_fields[i]
        match
          check_child(child, expected.ref_value, [Field(id)], node_count, depth) {
          Err(error) => return Err(error)
          Ok((next_nodes, next_depth)) => {
            node_count = next_nodes
            depth = next_depth
          }
        }
      }
      Ok({
        type_ref_value: desc.ref_value,
        payload: Structure(fields.copy()),
        node_count_value: node_count,
        depth_value: depth,
      })
    }
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
fn enum_desc_case(
  desc : TypeDesc,
  case_id : Int32,
) -> Result[CaseDesc, ReflectError] {
  match desc.repr {
    Enumeration(cases) => {
      for case in cases {
        if case.id_value == case_id {
          return Ok(case)
        }
      }
      Err(composite_error(UnknownCase, []))
    }
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::enum_unit(
  desc : TypeDesc,
  case_id : Int32,
) -> Result[Value, ReflectError] {
  match enum_desc_case(desc, case_id) {
    Err(error) => return Err(error)
    Ok(case) =>
      match case.payload_value.repr {
        UnitPayload =>
          Ok({
            type_ref_value: desc.ref_value,
            payload: Enumeration(case_id, EnumUnit),
            node_count_value: 1,
            depth_value: 0,
          })
        _ => Err(composite_error(TypeMismatch, [Case(case_id)]))
      }
  }
}

///|
pub fn Value::enum_tuple(
  desc : TypeDesc,
  case_id : Int32,
  items : Array[Value],
) -> Result[Value, ReflectError] {
  if items.length() > 10000 {
    return Err(composite_error(LimitExceeded, []))
  }
  let case = match enum_desc_case(desc, case_id) {
    Err(error) => return Err(error)
    Ok(case) => case
  }
  let expected = match case.payload_value.repr {
    TuplePayload(types) => types
    _ => return Err(composite_error(TypeMismatch, [Case(case_id)]))
  }
  if items.length() != expected.length() {
    return Err(composite_error(TypeMismatch, [Case(case_id)]))
  }
  let mut node_count : Int32 = 1
  let mut depth : Int32 = 0
  for i, child in items {
    let path = [Case(case_id), Index(i)]
    match check_child(child, expected[i], path, node_count, depth) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        node_count = next_nodes
        depth = next_depth
      }
    }
  }
  Ok({
    type_ref_value: desc.ref_value,
    payload: Enumeration(case_id, EnumTuple(items.copy())),
    node_count_value: node_count,
    depth_value: depth,
  })
}

///|
pub fn Value::enum_named(
  desc : TypeDesc,
  case_id : Int32,
  fields : Array[(Int32, Value)],
) -> Result[Value, ReflectError] {
  if fields.length() > 10000 {
    return Err(composite_error(LimitExceeded, []))
  }
  let case = match enum_desc_case(desc, case_id) {
    Err(error) => return Err(error)
    Ok(case) => case
  }
  let expected = match case.payload_value.repr {
    NamedPayload(fields) => fields
    _ => return Err(composite_error(TypeMismatch, [Case(case_id)]))
  }
  if fields.length() != expected.length() {
    return Err(composite_error(TypeMismatch, [Case(case_id)]))
  }
  let mut node_count : Int32 = 1
  let mut depth : Int32 = 0
  for i, (id, _) in fields {
    if id != expected[i].id_value {
      return Err(composite_error(TypeMismatch, [Case(case_id)]))
    }
  }
  for i, (id, child) in fields {
    let declaration = expected[i]
    let path = [Case(case_id), Field(id)]
    match check_child(child, declaration.ref_value, path, node_count, depth) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        node_count = next_nodes
        depth = next_depth
      }
    }
  }
  Ok({
    type_ref_value: desc.ref_value,
    payload: Enumeration(case_id, EnumNamed(fields.copy())),
    node_count_value: node_count,
    depth_value: depth,
  })
}

///|
pub fn Value::array(
  type_ref : TypeRef,
  items : Array[Value],
) -> Result[Value, ReflectError] {
  if items.length() > 10000 {
    return Err(composite_error(LimitExceeded, []))
  }
  let args = match check_ref(type_ref, Array) {
    Err(error) => return Err(error)
    Ok(args) => args
  }
  let mut node_count : Int32 = 1
  let mut depth : Int32 = 0
  for i, child in items {
    match check_child(child, args[0], [Index(i)], node_count, depth) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        node_count = next_nodes
        depth = next_depth
      }
    }
  }
  Ok({
    type_ref_value: type_ref,
    payload: ArrayItems(items.copy()),
    node_count_value: node_count,
    depth_value: depth,
  })
}

///|
pub fn Value::none(type_ref : TypeRef) -> Result[Value, ReflectError] {
  match check_ref(type_ref, Option) {
    Err(error) => Err(error)
    Ok(_) =>
      Ok({
        type_ref_value: type_ref,
        payload: OptionNone,
        node_count_value: 1,
        depth_value: 0,
      })
  }
}

///|
pub fn Value::some(
  type_ref : TypeRef,
  value : Value,
) -> Result[Value, ReflectError] {
  let args = match check_ref(type_ref, Option) {
    Err(error) => return Err(error)
    Ok(args) => args
  }
  let (node_count, depth) = match
    check_child(value, args[0], [Index(0)], 1, 0) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  Ok({
    type_ref_value: type_ref,
    payload: OptionSome(value),
    node_count_value: node_count,
    depth_value: depth,
  })
}

///|
pub fn Value::ok(
  type_ref : TypeRef,
  value : Value,
) -> Result[Value, ReflectError] {
  let args = match check_ref(type_ref, Result) {
    Err(error) => return Err(error)
    Ok(args) => args
  }
  let (node_count, depth) = match
    check_child(value, args[0], [Index(0)], 1, 0) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  Ok({
    type_ref_value: type_ref,
    payload: ResultOk(value),
    node_count_value: node_count,
    depth_value: depth,
  })
}

///|
pub fn Value::err(
  type_ref : TypeRef,
  value : Value,
) -> Result[Value, ReflectError] {
  let args = match check_ref(type_ref, Result) {
    Err(error) => return Err(error)
    Ok(args) => args
  }
  let (node_count, depth) = match
    check_child(value, args[1], [Index(0)], 1, 0) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  Ok({
    type_ref_value: type_ref,
    payload: ResultErr(value),
    node_count_value: node_count,
    depth_value: depth,
  })
}

///|
pub fn Value::node_count(self : Value) -> Int32 {
  self.node_count_value
}

///|
pub fn Value::depth(self : Value) -> Int32 {
  self.depth_value
}

///|
pub fn Value::fields(
  self : Value,
) -> Result[Array[(Int32, Value)], ReflectError] {
  match self.payload {
    Structure(fields) => Ok(fields.copy())
    Enumeration(_, EnumNamed(fields)) => Ok(fields.copy())
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::items(self : Value) -> Result[Array[Value], ReflectError] {
  match self.payload {
    ArrayItems(items) => Ok(items.copy())
    Enumeration(_, EnumTuple(items)) => Ok(items.copy())
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::get_field(
  self : Value,
  id : Int32,
) -> Result[Value, ReflectError] {
  match self.payload {
    Structure(fields) => {
      for (field_id, value) in fields {
        if field_id == id {
          return Ok(value)
        }
      }
      Err(composite_error(UnknownField, [Field(id)]))
    }
    Enumeration(case_id, EnumNamed(fields)) => {
      for (field_id, value) in fields {
        if field_id == id {
          return Ok(value)
        }
      }
      Err(composite_error(UnknownField, [Case(case_id), Field(id)]))
    }
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::get_index(
  self : Value,
  index : Int32,
) -> Result[Value, ReflectError] {
  match self.payload {
    ArrayItems(items) => {
      if index < 0 || index >= items.length() {
        return Err(composite_error(IndexOutOfBounds, [Index(index)]))
      }
      Ok(items[index])
    }
    Enumeration(case_id, EnumTuple(items)) => {
      if index < 0 || index >= items.length() {
        return Err(
          composite_error(IndexOutOfBounds, [Case(case_id), Index(index)]),
        )
      }
      Ok(items[index])
    }
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::case_id(self : Value) -> Result[Int32, ReflectError] {
  match self.payload {
    Enumeration(case_id, _) => Ok(case_id)
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::get_case(
  self : Value,
  case_id : Int32,
) -> Result[Value, ReflectError] {
  match self.payload {
    Enumeration(selected, _) if selected == case_id => Ok(self)
    Enumeration(_, _) => Err(composite_error(UnknownCase, [Case(case_id)]))
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::as_option(self : Value) -> Result[Value?, ReflectError] {
  match self.payload {
    OptionNone => Ok(None)
    OptionSome(value) => Ok(Some(value))
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
pub fn Value::as_result(
  self : Value,
) -> Result[Result[Value, Value], ReflectError] {
  match self.payload {
    ResultOk(value) => Ok(Ok(value))
    ResultErr(value) => Ok(Err(value))
    _ => Err(composite_error(KindMismatch, []))
  }
}
