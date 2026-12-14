///|
priv enum ItemInput {
  TupleInput(TypeDesc, Int32)
  ArrayInput(TypeRef)
}

///|
priv enum ChildLayout {
  FieldSequence(ReadOnlyArray[FieldDesc])
  TupleSequence(ReadOnlyArray[TypeRef])
  RepeatedElement(TypeRef)
}

///|
fn input_count_matches(
  layout : ChildLayout,
  count : Int32,
) -> Bool where {
  proof_ensure: result => result == count_matches_layout(layout, count),
} {
  match layout {
    FieldSequence(fields) => fields.length() == count
    TupleSequence(types) => types.length() == count
    RepeatedElement(_) => true
  }
}

///|
fn input_id_matches(
  expected : ReadOnlyArray[FieldDesc],
  index : Int32,
  id : Int32,
) -> Bool where {
  proof_require: 0 <= index && index < expected.length(),
  proof_ensure: result => result == (expected[index].id_value == id),
} {
  expected[index].id_value == id
}

///|
fn check_input_child(
  layout : ChildLayout,
  index : Int32,
  child : Value,
  nodes : Int32,
  depth : Int32,
) -> @summary.ChildCheck where {
  proof_require: layout_position(layout, index) &&
  summary_in_bounds(nodes, depth),
  proof_ensure: result => {
    child_checked(child, input_type(layout, index), nodes, depth, result)
  },
} {
  let expected = match layout {
    FieldSequence(fields) => fields[index].ref_value
    TupleSequence(types) => types[index]
    RepeatedElement(element) => element
  }
  check_value_child(child, expected, nodes, depth)
}

///|
fn input_path(case_id : Int32?, child : PathSegment?) -> Array[PathSegment] {
  match (case_id, child) {
    (None, None) => []
    (None, Some(segment)) => [segment]
    (Some(id), None) => [Case(id)]
    (Some(id), Some(segment)) => [Case(id), segment]
  }
}

///|
fn preflight_children(
  layout : ChildLayout,
  count : Int32,
  case_id : Int32?,
  read : (Int32) -> Value,
) -> ReflectError? {
  let mut nodes = 1
  let mut depth = 0
  for index in 0..<count {
    let code : ErrorCode = match
      check_input_child(layout, index, read(index), nodes, depth) {
      @summary.Accepted(next_nodes, next_depth) => {
        nodes = next_nodes
        depth = next_depth
        continue
      }
      @summary.TypeMismatch => TypeMismatch
      @summary.LimitExceeded => LimitExceeded
    }
    let segment : PathSegment = match layout {
      FieldSequence(fields) => Field(fields[index].id_value)
      _ => Index(index)
    }
    return Some(composite_error(code, input_path(case_id, Some(segment))))
  }
  None
}

///|
fn project_fields(
  desc : TypeDesc,
  case_id : Int32?,
  fields : Array[(Int32, Value)],
  freeze~ : (Array[(Int32, Value)]) -> ReadOnlyArray[(Int32, Value)] = fn(
    values,
  ) {
    freeze_collection(values)
  },
  construct~ : (TypeRef, Projection) -> Result[Value, ReflectError] = build_projection,
) -> Result[Value, ReflectError] {
  let count = fields.length()
  if count > 10000 {
    return Err(composite_error(LimitExceeded, []))
  }
  let expected = match case_id {
    None =>
      match desc.repr {
        Structure(expected) => expected
        _ => return Err(composite_error(KindMismatch, []))
      }
    Some(id) => {
      let case = match desc.lookup_case(id) {
        Err(error) => return Err(error)
        Ok(case) => case
      }
      match case.payload_value.repr {
        NamedPayload(expected) => expected
        _ => return Err(composite_error(TypeMismatch, [Case(id)]))
      }
    }
  }
  let layout = FieldSequence(expected)
  if !input_count_matches(layout, count) {
    return Err(composite_error(TypeMismatch, input_path(case_id, None)))
  }
  for index in 0..<count {
    if !input_id_matches(expected, index, fields[index].0) {
      return Err(composite_error(TypeMismatch, input_path(case_id, None)))
    }
  }
  if preflight_children(layout, count, case_id, fn(index) { fields[index].1 })
    is Some(error) {
    return Err(error)
  }
  let frozen = freeze(fields)
  let projection = match case_id {
    None => RecordFields(frozen, expected)
    Some(id) => NamedFields(id, frozen, expected)
  }
  construct(desc.ref_value, projection)
}

///|
fn project_items(
  input : ItemInput,
  items : Array[Value],
  freeze~ : (Array[Value]) -> ReadOnlyArray[Value] = fn(values) {
    freeze_collection(values)
  },
  construct~ : (TypeRef, Projection) -> Result[Value, ReflectError] = build_projection,
) -> Result[Value, ReflectError] {
  let count = items.length()
  if count > 10000 {
    return Err(composite_error(LimitExceeded, []))
  }
  match input {
    TupleInput(desc, id) => {
      let case = match desc.lookup_case(id) {
        Err(error) => return Err(error)
        Ok(case) => case
      }
      let expected = match case.payload_value.repr {
        TuplePayload(types) => types
        _ => return Err(composite_error(TypeMismatch, [Case(id)]))
      }
      let layout = TupleSequence(expected)
      if !input_count_matches(layout, count) {
        return Err(composite_error(TypeMismatch, [Case(id)]))
      }
      if preflight_children(layout, count, Some(id), fn(index) { items[index] })
        is Some(error) {
        return Err(error)
      }
      construct(desc.ref_value, TupleItems(id, freeze(items), expected))
    }
    ArrayInput(type_ref) => {
      let element = match check_ref(type_ref, Array) {
        Err(error) => return Err(error)
        Ok(args) => args[0]
      }
      if preflight_children(RepeatedElement(element), count, None, fn(index) {
          items[index]
        })
        is Some(error) {
        return Err(error)
      }
      construct(type_ref, Elements(freeze(items), element))
    }
  }
}
