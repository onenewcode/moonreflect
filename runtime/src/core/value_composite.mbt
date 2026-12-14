///|
fn composite_error(code : ErrorCode, path : Array[PathSegment]) -> ReflectError {
  ReflectError::new(code, path)
}

///|
fn check_child(
  child : Value,
  expected : TypeRef,
  path : Array[PathSegment],
) -> Result[(Int32, Int32), ReflectError] {
  match check_value_child(child, expected, 1, 0) {
    @summary.TypeMismatch => Err(composite_error(TypeMismatch, path))
    @summary.LimitExceeded => Err(composite_error(LimitExceeded, path))
    @summary.Accepted(nodes, depth) => Ok((nodes, depth))
  }
}

///|
fn check_ref(
  type_ref : TypeRef,
  tag : BuiltinTag,
) -> Result[ReadOnlyArray[TypeRef], ReflectError] {
  match type_ref.builtin_tag() {
    Some(actual) if actual == tag => Ok(type_ref.arguments)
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
/// Value is returned. Copying starts only after all children pass these checks.
/// Immutable child sharing is safe and counted per occurrence;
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
  project_fields(desc, None, fields)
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
  match desc.lookup_case(case_id) {
    Err(error) => return Err(error)
    Ok(case) =>
      match case.payload_value.repr {
        UnitPayload =>
          Ok(store_value(desc.ref_value, Enumeration(case_id, EnumUnit), 1, 0))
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
/// partial Value escapes. Copy only after all children pass. Child sharing
/// counts every logical occurrence.
pub fn Value::enum_tuple(
  desc : TypeDesc,
  case_id : Int32,
  items : Array[Value],
) -> Result[Value, ReflectError] {
  project_items(TupleInput(desc, case_id), items)
}

///|
/// Copy a complete Named enum payload, including a permitted empty payload.
/// Validate length <=10000, enum kind, public case, Named shape/count and exact
/// field ID order, then each child's TypeRef, depth <=64 and nodes <=100000.
/// Errors are `LimitExceeded`/`KindMismatch`/`UnknownCase` at [] for the initial
/// checks, `TypeMismatch` at [Case(id)] for shape/count/order, and `TypeMismatch`
/// or `LimitExceeded` at [Case(id), Field(field_id)] for children. No partial
/// Value or mutable alias is exposed. Copy only after all children pass.
/// The factory does not consult a registry.
pub fn Value::enum_named(
  desc : TypeDesc,
  case_id : Int32,
  fields : Array[(Int32, Value)],
) -> Result[Value, ReflectError] {
  project_fields(desc, Some(case_id), fields)
}

///|
/// Copy an ordered builtin Array payload, possibly empty. Validate length <=10000
/// first (`LimitExceeded` at []), then builtin Array kind (`KindMismatch` at []).
/// Check each child's complete element TypeRef before depth <=64 and cumulative
/// nodes <=100000, reporting `TypeMismatch` or `LimitExceeded` at [Index(i)].
/// Shared immutable children count at every occurrence; failure returns no partial
/// Value. Copy only after all children pass. Mutating input or nested query
/// arrays cannot change the result.
pub fn Value::array(
  type_ref : TypeRef,
  items : Array[Value],
) -> Result[Value, ReflectError] {
  project_items(ArrayInput(type_ref), items)
}

///|
/// Create None with builtin Option identity (one node, depth 0). Another identity
/// returns `KindMismatch` at []. None is a value, not a failed read.
pub fn Value::none(type_ref : TypeRef) -> Result[Value, ReflectError] {
  match check_ref(type_ref, Option) {
    Err(error) => Err(error)
    Ok(_) => Ok(store_value(type_ref, OptionNone, 1, 0))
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
  let (node_count, depth) = match check_child(value, args[0], [Index(0)]) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  Ok(store_value(type_ref, OptionSome(value), node_count, depth))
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
    check_child(value, args[@summary.result_slot(false)], [Index(0)]) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  Ok(store_value(type_ref, ResultOk(value), node_count, depth))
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
    check_child(value, args[@summary.result_slot(true)], [Index(0)]) {
    Err(error) => return Err(error)
    Ok(result) => result
  }
  Ok(store_value(type_ref, ResultErr(value), node_count, depth))
}

///|
/// Return cached logical subtree nodes, including this root and every occurrence
/// of a shared child. Completed Values contain at most 100000 nodes.
pub fn Value::node_count(
  self : Value,
) -> Int32 where {
  proof_ensure: result => result == self.node_count_value,
} {
  self.node_count_value
}

///|
/// Return cached maximum Value depth, root 0, at most 64. Case/payload wrappers
/// do not add depth; their actual child Values do.
pub fn Value::depth(
  self : Value,
) -> Int32 where {
  proof_ensure: result => result == self.depth_value,
} {
  self.depth_value
}

///|
fn projected_fields(
  value : Value,
) -> ReadOnlyArray[(Int32, Value)]? where {
  proof_ensure: result => {
    match (value.payload, result) {
      (Structure(fields), Some(found)) => unchanged(found, fields)
      (Enumeration(_, EnumNamed(fields)), Some(found)) =>
        unchanged(found, fields)
      (Structure(_), None) => false
      (Enumeration(_, EnumNamed(_)), None) => false
      (_, Some(_)) => false
      (_, None) => true
    }
  },
} {
  match value.payload {
    Structure(fields) => Some(fields)
    Enumeration(_, EnumNamed(fields)) => Some(fields)
    _ => None
  }
}

///|
fn projected_items(
  value : Value,
) -> ReadOnlyArray[Value]? where {
  proof_ensure: result => {
    match (value.payload, result) {
      (ArrayItems(items), Some(found)) => unchanged(found, items)
      (Enumeration(_, EnumTuple(items)), Some(found)) => unchanged(found, items)
      (ArrayItems(_), None) => false
      (Enumeration(_, EnumTuple(_)), None) => false
      (_, Some(_)) => false
      (_, None) => true
    }
  },
} {
  match value.payload {
    ArrayItems(items) => Some(items)
    Enumeration(_, EnumTuple(items)) => Some(items)
    _ => None
  }
}

///|
/// Copy ordered (FieldId, Value) pairs from a struct or selected Named enum
/// payload. Other shapes return `KindMismatch` at []. Child Values are immutable;
/// mutating this or any nested returned array cannot change the snapshot.
pub fn Value::fields(
  self : Value,
) -> Result[Array[(Int32, Value)], ReflectError] {
  match projected_fields(self) {
    Some(fields) => Ok(copy_collection(fields))
    None => Err(composite_error(KindMismatch, []))
  }
}

///|
/// Copy elements of an Array or selected Tuple enum payload in order. Other
/// shapes return `KindMismatch` at []. Nested getters copy arrays too, so no
/// mutable alias into this Value is returned.
pub fn Value::items(self : Value) -> Result[Array[Value], ReflectError] {
  match projected_items(self) {
    Some(items) => Ok(copy_collection(items))
    None => Err(composite_error(KindMismatch, []))
  }
}

///|
fn read_field(
  fields : ReadOnlyArray[(Int32, Value)],
  id : Int32,
) -> Value? where {
  proof_ensure: result => field_visible(fields, id, result),
} {
  for index = 0; index < fields.length(); index = index + 1 {
    let (field_id, child) = fields[index]
    if field_id == id {
      break Some(child)
    }
  } nobreak {
    None
  } where {
    proof_invariant: 0 <= index && index <= fields.length(),
    proof_invariant: ∀ prior : Int32,
      0 <= prior && prior < index → field_id_at(fields, prior) != id,
    proof_yield: result => field_visible(fields, id, result),
  }
}

///|
fn read_index(
  items : ReadOnlyArray[Value],
  index : Int32,
) -> Value? where {
  proof_ensure: result => {
    match result {
      Some(child) =>
        0 <= index && index < items.length() && unchanged(child, items[index])
      None => index < 0 || items.length() <= index
    }
  },
} {
  if index < 0 || index >= items.length() {
    None
  } else {
    Some(items[index])
  }
}

///|
fn query_path(value : Value, segment : PathSegment) -> Array[PathSegment] {
  match selected_case(value) {
    Some(case_id) => [Case(case_id), segment]
    None => [segment]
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
  match projected_fields(self) {
    None => Err(composite_error(KindMismatch, []))
    Some(fields) =>
      match read_field(fields, id) {
        Some(child) => Ok(child)
        None => Err(composite_error(UnknownField, query_path(self, Field(id))))
      }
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
  match projected_items(self) {
    None => Err(composite_error(KindMismatch, []))
    Some(items) =>
      match read_index(items, index) {
        Some(child) => Ok(child)
        None =>
          Err(composite_error(IndexOutOfBounds, query_path(self, Index(index))))
      }
  }
}

///|
fn selected_case(
  self : Value,
) -> Int32? where {
  proof_ensure: result => {
    match (self.payload, result) {
      (Enumeration(id, _), Some(found)) => id == found
      (Enumeration(_, _), None) => false
      (_, Some(_)) => false
      (_, None) => true
    }
  },
} {
  match self.payload {
    Enumeration(case_id, _) => Some(case_id)
    _ => None
  }
}

///|
/// Read the selected public enum CaseId; other kinds return `KindMismatch` at [].
pub fn Value::case_id(self : Value) -> Result[Int32, ReflectError] {
  match selected_case(self) {
    Some(case_id) => Ok(case_id)
    None => Err(composite_error(KindMismatch, []))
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
  match selected_case(self) {
    Some(selected) if selected == case_id => Ok(self)
    Some(_) => Err(composite_error(UnknownCase, [Case(case_id)]))
    None => Err(composite_error(KindMismatch, []))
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
