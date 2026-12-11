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
/// Copy a complete struct projection in descriptor order. `fields` must contain
/// exactly the declared (FieldId, Value) pairs; no omission, addition or reordering.
/// Check length <=10000 first (`LimitExceeded`), descriptor kind next
/// (`KindMismatch`), then count/ID order (`TypeMismatch`), all at []. For each
/// child in order, check full TypeRef (`TypeMismatch`), resulting depth <=64 and
/// total logical nodes <=100000 (`LimitExceeded`), at [Field(id)]. No partial
/// Value is returned. Immutable child sharing is safe and counted per occurrence;
/// copied input/returned arrays cannot mutate this Value. No registry is checked.
///
/// ```mbt check
/// test {
///   let key = @core.TypeKey::new("example", "Count", 1).unwrap()
///   let count = @core.TypeRef::named(key, []).unwrap()
///   let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
///   let field = @core.FieldDesc::new(1, "value", int_type).unwrap()
///   let desc = @core.TypeDesc::structure(count, 0, [field]).unwrap()
///   let value = @core.Value::structure(desc, [(1, @core.Value::int(42))]).unwrap()
///   assert_eq(value.get_field(1).unwrap().as_int(), Ok(42))
///   value.fields().unwrap().clear()
///   assert_eq(value.node_count(), 2)
/// }
/// ```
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
/// Create an opted-in enum unit case. A non-enum descriptor returns
/// `KindMismatch`, an absent/hidden case `UnknownCase`, at []; a non-unit payload
/// returns `TypeMismatch` at [Case(case_id)]. Success has one node and depth 0.
/// Unit differs from an empty Named payload; no registry validation occurs here.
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
/// Copy a complete positional enum payload in declaration order. Check length
/// <=10000 (`LimitExceeded`), enum kind (`KindMismatch`), public case
/// (`UnknownCase`), then Tuple shape/count (`TypeMismatch`). The first three
/// errors have path [], shape/count uses [Case(id)]. In order, each child must
/// match its full TypeRef, then depth <=64 and cumulative nodes <=100000;
/// errors use [Case(id), Index(i)]. Inputs remain unchanged on failure and no
/// partial Value escapes. Child sharing counts every logical occurrence.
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
/// Copy a complete Named enum payload, including a permitted empty payload.
/// Validate length <=10000, enum kind, public case, Named shape/count and exact
/// field ID order, then each child's TypeRef, depth <=64 and nodes <=100000.
/// Errors are `LimitExceeded`/`KindMismatch`/`UnknownCase` at [] for the initial
/// checks, `TypeMismatch` at [Case(id)] for shape/count/order, and `TypeMismatch`
/// or `LimitExceeded` at [Case(id), Field(field_id)] for children. No partial
/// Value or mutable alias is exposed; the factory does not consult a registry.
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
/// Copy an ordered builtin Array payload, possibly empty. Validate length <=10000
/// first (`LimitExceeded` at []), then builtin Array kind (`KindMismatch` at []).
/// Check each child's complete element TypeRef before depth <=64 and cumulative
/// nodes <=100000, reporting `TypeMismatch` or `LimitExceeded` at [Index(i)].
/// Shared immutable children count at every occurrence; failure returns no partial
/// Value. Mutating input or nested query arrays cannot change the result.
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
/// Create None with builtin Option identity (one node, depth 0). Another identity
/// returns `KindMismatch` at []. None is a value, not a failed read.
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
/// Create builtin Some. Wrong container kind returns `KindMismatch` at []; the
/// child's full identity is checked before fixed depth/node budgets, returning
/// `TypeMismatch` or `LimitExceeded` at [Index(0)]. The immutable child may be
/// shared; success counts it plus the root and exposes no mutable alias.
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
/// Create a builtin Result Ok using argument 0 as the child type. Wrong container
/// kind returns `KindMismatch` at []; child TypeRef then depth/node checks return
/// `TypeMismatch` or `LimitExceeded` at [Index(0)]. Immutable sharing is safe;
/// count includes root and the child's entire logical subtree.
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
/// Create a builtin Result Err using argument 1 as the child type. Wrong
/// container kind returns `KindMismatch` at []; child identity then depth/node
/// checks return `TypeMismatch` or `LimitExceeded` at [Index(0)]. This is a
/// successful snapshot node representing Err, not a factory failure.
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
/// Return cached logical subtree nodes, including this root and every occurrence
/// of a shared child. Completed Values contain at most 100000 nodes.
pub fn Value::node_count(self : Value) -> Int32 {
  self.node_count_value
}

///|
/// Return cached maximum Value depth, root 0, at most 64. Case/payload wrappers
/// do not add depth; their actual child Values do.
pub fn Value::depth(self : Value) -> Int32 {
  self.depth_value
}

///|
/// Copy ordered (FieldId, Value) pairs from a struct or selected Named enum
/// payload. Other shapes return `KindMismatch` at []. Child Values are immutable;
/// mutating this or any nested returned array cannot change the snapshot.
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
/// Copy elements of an Array or selected Tuple enum payload in order. Other
/// shapes return `KindMismatch` at []. Nested getters copy arrays too, so no
/// mutable alias into this Value is returned.
pub fn Value::items(self : Value) -> Result[Array[Value], ReflectError] {
  match self.payload {
    ArrayItems(items) => Ok(items.copy())
    Enumeration(_, EnumTuple(items)) => Ok(items.copy())
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
/// Read an immutable child from a struct or selected Named case. Missing/hidden
/// IDs (including nonpositive IDs) return `UnknownField` at [Field(id)], prefixed
/// with Case(selected) for enums. Other shapes return `KindMismatch` at [].
/// Paths are relative to this Value; queries leave it unchanged after failure.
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
/// Read an immutable child by zero-based Array/Tuple index. Negative or out-of-
/// range indices return `IndexOutOfBounds` at [Index(index)], prefixed with the
/// selected Case for enums. Other shapes return `KindMismatch` at []. Failure
/// leaves the Value reusable and reveals no hidden member information.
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
/// Read the selected public enum CaseId; other kinds return `KindMismatch` at [].
pub fn Value::case_id(self : Value) -> Result[Int32, ReflectError] {
  match self.payload {
    Enumeration(case_id, _) => Ok(case_id)
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
/// Return this immutable enum Value when `case_id` is selected. An unselected,
/// hidden or absent case returns `UnknownCase` at [Case(case_id)]; non-enums
/// return `KindMismatch` at []. No copy of the immutable subtree is needed.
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
/// Read builtin None or Some(immutable child). Other kinds return `KindMismatch`
/// at []. Reading does not consume the Option or expose a mutable child alias.
pub fn Value::as_option(self : Value) -> Result[Value?, ReflectError] {
  match self.payload {
    OptionNone => Ok(None)
    OptionSome(value) => Ok(Some(value))
    _ => Err(composite_error(KindMismatch, []))
  }
}

///|
/// Read builtin Ok/Err with an immutable child inside the outer success Result.
/// Other kinds return outer `Err(KindMismatch)` at []; an inner Err is a stored
/// value rather than a query failure. The snapshot remains reusable.
pub fn Value::as_result(
  self : Value,
) -> Result[Result[Value, Value], ReflectError] {
  match self.payload {
    ResultOk(value) => Ok(Ok(value))
    ResultErr(value) => Ok(Err(value))
    _ => Err(composite_error(KindMismatch, []))
  }
}
