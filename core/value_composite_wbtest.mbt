///|
fn[T] composite_ok(result : Result[T, ReflectError]) -> T {
  match result {
    Ok(value) => value
    Err(_) => abort("invalid composite Value test setup")
  }
}

///|
fn[T] composite_error_is(
  result : Result[T, ReflectError],
  code : ErrorCode,
  path : Array[PathSegment],
) -> Bool {
  match result {
    Err(error) => error.code() == code && error.path() == path
    Ok(_) => false
  }
}

///|
fn composite_builtin(tag : BuiltinTag, args : Array[TypeRef]) -> TypeRef {
  composite_ok(TypeRef::builtin(tag, args))
}

///|
fn composite_named(name : String) -> TypeRef {
  let key = composite_ok(TypeKey::new("value.composite", name, 1))
  composite_ok(TypeRef::named(key, []))
}

///|
fn composite_record(name : String, fields : Array[FieldDesc]) -> TypeDesc {
  composite_ok(TypeDesc::structure(composite_named(name), 0, fields))
}

///|
fn composite_case(id : Int32, name : String, payload : CasePayload) -> CaseDesc {
  composite_ok(CaseDesc::new(id, name, payload))
}

///|
test "composite scalar and struct children preserve identity and member order" {
  let int_ref = composite_builtin(Int, [])
  let text_ref = composite_builtin(String, [])
  let desc = composite_record("Person", [
    composite_ok(FieldDesc::new(7, "age", int_ref)),
    composite_ok(FieldDesc::new(2, "name", text_ref)),
  ])
  let age = Value::int(42)
  let name = composite_ok(Value::string("Ada"))
  let person = composite_ok(Value::structure(desc, [(7, age), (2, name)]))
  assert_true(person.type_ref() == composite_named("Person"))
  assert_eq(person.kind(), TypeKind::Struct)
  assert_eq(person.node_count(), 3)
  assert_eq(person.depth(), 1)
  assert_eq(composite_ok(person.get_field(7)).as_int(), Ok(42))
  assert_eq(composite_ok(person.get_field(2)).as_string(), Ok("Ada"))
  let person_fields = composite_ok(person.fields())
  assert_eq(person_fields[0].0, 7)
  assert_eq(person_fields[1].0, 2)
  assert_true(composite_error_is(person.get_field(9), UnknownField, [Field(9)]))
  assert_true(composite_error_is(person.get_field(0), UnknownField, [Field(0)]))
  assert_true(composite_error_is(person.items(), KindMismatch, []))
}

///|
test "struct construction rejects incomplete reordered and mistyped fields" {
  let int_ref = composite_builtin(Int, [])
  let desc = composite_record("Pair", [
    composite_ok(FieldDesc::new(1, "left", int_ref)),
    composite_ok(FieldDesc::new(2, "right", int_ref)),
  ])
  assert_true(
    composite_error_is(
      Value::structure(desc, [(1, Value::int(1))]),
      TypeMismatch,
      [],
    ),
  )
  assert_true(
    composite_error_is(
      Value::structure(desc, [(2, Value::int(1)), (1, Value::int(2))]),
      TypeMismatch,
      [],
    ),
  )
  assert_true(
    composite_error_is(
      Value::structure(desc, [(1, Value::bool(true)), (2, Value::int(2))]),
      TypeMismatch,
      [Field(1)],
    ),
  )
  let enum_desc = composite_ok(
    TypeDesc::enumeration(composite_named("PairEnum"), 0, [
      composite_case(1, "Only", CasePayload::unit()),
    ]),
  )
  assert_true(
    composite_error_is(Value::structure(enum_desc, []), KindMismatch, []),
  )
  let scalar_desc = composite_ok(TypeDesc::builtin(composite_builtin(Int, [])))
  assert_true(
    composite_error_is(Value::structure(scalar_desc, []), KindMismatch, []),
  )
}

///|
test "enum unit tuple and empty named payloads remain distinct" {
  let int_ref = composite_builtin(Int, [])
  let desc = composite_ok(
    TypeDesc::enumeration(composite_named("Shape"), 0, [
      composite_case(1, "Unit", CasePayload::unit()),
      composite_case(2, "Tuple", composite_ok(CasePayload::tuple([int_ref]))),
      composite_case(3, "EmptyNamed", composite_ok(CasePayload::named([]))),
      composite_case(
        4,
        "Named",
        composite_ok(
          CasePayload::named([composite_ok(FieldDesc::new(9, "value", int_ref))]),
        ),
      ),
    ]),
  )
  let unit = composite_ok(Value::enum_unit(desc, 1))
  let tuple = composite_ok(Value::enum_tuple(desc, 2, [Value::int(13)]))
  let empty_named = composite_ok(Value::enum_named(desc, 3, []))
  let named = composite_ok(Value::enum_named(desc, 4, [(9, Value::int(17))]))
  assert_eq(unit.kind(), TypeKind::Enum)
  assert_eq(composite_ok(unit.case_id()), 1)
  assert_eq(composite_ok(tuple.get_index(0)).as_int(), Ok(13))
  assert_eq(composite_ok(tuple.items()).length(), 1)
  assert_eq(composite_ok(empty_named.fields()).length(), 0)
  assert_eq(composite_ok(named.get_field(9)).as_int(), Ok(17))
  assert_true(
    composite_error_is(Value::enum_tuple(desc, 1, []), TypeMismatch, [Case(1)]),
  )
  assert_true(
    composite_error_is(Value::enum_named(desc, 2, []), TypeMismatch, [Case(2)]),
  )
  assert_true(
    composite_error_is(Value::enum_tuple(desc, 2, []), TypeMismatch, [Case(2)]),
  )
  assert_true(
    composite_error_is(
      Value::enum_named(desc, 4, [(8, Value::int(17))]),
      TypeMismatch,
      [Case(4)],
    ),
  )
  assert_true(
    composite_error_is(named.get_field(8), UnknownField, [Case(4), Field(8)]),
  )
  assert_true(composite_error_is(tuple.get_field(1), KindMismatch, []))
  assert_true(composite_error_is(unit.get_index(0), KindMismatch, []))
  assert_true(
    composite_error_is(tuple.get_index(-1), IndexOutOfBounds, [
      Case(2),
      Index(-1),
    ]),
  )
  assert_true(composite_error_is(Value::int(1).get_index(-1), KindMismatch, []))
  assert_true(
    composite_error_is(tuple.get_index(1), IndexOutOfBounds, [Case(2), Index(1)]),
  )
  assert_eq(composite_ok(tuple.get_case(2)).case_id(), Ok(2))
  assert_true(composite_error_is(tuple.get_case(1), UnknownCase, [Case(1)]))
  assert_true(composite_error_is(Value::enum_unit(desc, 99), UnknownCase, []))
  assert_true(
    composite_error_is(
      Value::enum_unit(composite_record("Wrong", []), 1),
      KindMismatch,
      [],
    ),
  )
  let hidden = composite_ok(
    TypeDesc::enumeration(composite_named("Hidden"), 0, []),
  )
  assert_true(composite_error_is(Value::enum_unit(hidden, 1), UnknownCase, []))
}

///|
test "array option and result factories validate identities and child paths" {
  let int_ref = composite_builtin(Int, [])
  let bool_ref = composite_builtin(Bool, [])
  let array_ref = composite_builtin(Array, [int_ref])
  let option_ref = composite_builtin(Option, [int_ref])
  let result_ref = composite_builtin(Result, [int_ref, bool_ref])
  let array_value = composite_ok(
    Value::array(array_ref, [Value::int(1), Value::int(2)]),
  )
  assert_eq(array_value.kind(), TypeKind::Array)
  assert_eq(array_value.node_count(), 3)
  assert_eq(array_value.depth(), 1)
  assert_eq(composite_ok(array_value.get_index(1)).as_int(), Ok(2))
  assert_true(
    composite_error_is(array_value.get_index(2), IndexOutOfBounds, [Index(2)]),
  )
  let none = composite_ok(Value::none(option_ref))
  let some = composite_ok(Value::some(option_ref, Value::int(3)))
  assert_true(
    match none.as_option() {
      Ok(None) => true
      _ => false
    },
  )
  assert_true(
    match some.as_option() {
      Ok(Some(value)) => value.as_int() == Ok(3)
      _ => false
    },
  )
  assert_true(
    match composite_ok(Value::ok(result_ref, Value::int(5))).as_result() {
      Ok(Ok(value)) => value.as_int() == Ok(5)
      _ => false
    },
  )
  assert_true(
    match composite_ok(Value::err(result_ref, Value::bool(false))).as_result() {
      Ok(Err(value)) => value.as_bool() == Ok(false)
      _ => false
    },
  )
  assert_true(
    composite_error_is(
      Value::some(option_ref, Value::bool(true)),
      TypeMismatch,
      [Index(0)],
    ),
  )
  assert_true(
    composite_error_is(Value::ok(result_ref, Value::bool(true)), TypeMismatch, [
      Index(0),
    ]),
  )
  assert_true(
    composite_error_is(Value::err(result_ref, Value::int(5)), TypeMismatch, [
      Index(0),
    ]),
  )
  assert_true(
    composite_error_is(Value::array(option_ref, []), KindMismatch, []),
  )
  assert_true(composite_error_is(Value::none(int_ref), KindMismatch, []))
  assert_true(composite_error_is(array_value.as_option(), KindMismatch, []))
  assert_true(composite_error_is(array_value.as_result(), KindMismatch, []))
  assert_true(composite_error_is(none.get_case(0), KindMismatch, []))
}

///|
test "input and returned arrays cannot change immutable snapshots" {
  let int_ref = composite_builtin(Int, [])
  let int_array_ref = composite_builtin(Array, [int_ref])
  let input = [Value::int(10), Value::int(20)]
  let array = composite_ok(Value::array(int_array_ref, input))
  input[0] = Value::int(99)
  assert_eq(composite_ok(array.get_index(0)).as_int(), Ok(10))
  let outgoing = composite_ok(array.items())
  outgoing[1] = Value::int(88)
  assert_eq(composite_ok(array.get_index(1)).as_int(), Ok(20))

  let nested_leaf_input = [Value::int(25)]
  let nested_leaf = composite_ok(Value::array(int_array_ref, nested_leaf_input))
  let outer_ref = composite_builtin(Array, [int_array_ref])
  let outer_input = [nested_leaf]
  let nested = composite_ok(Value::array(outer_ref, outer_input))
  nested_leaf_input[0] = Value::int(26)
  outer_input[0] = composite_ok(Value::array(int_array_ref, [Value::int(27)]))
  assert_eq(
    composite_ok(composite_ok(nested.get_index(0)).get_index(0)).as_int(),
    Ok(25),
  )
  let returned_outer = composite_ok(nested.items())
  returned_outer[0] = composite_ok(
    Value::array(int_array_ref, [Value::int(28)]),
  )
  let returned_inner = composite_ok(composite_ok(nested.get_index(0)).items())
  returned_inner[0] = Value::int(29)
  assert_eq(
    composite_ok(composite_ok(nested.get_index(0)).get_index(0)).as_int(),
    Ok(25),
  )

  let field_desc = composite_record("Box", [
    composite_ok(FieldDesc::new(1, "item", int_ref)),
  ])
  let input_fields = [(1, Value::int(30))]
  let boxed = composite_ok(Value::structure(field_desc, input_fields))
  input_fields[0] = (1, Value::int(31))
  let outgoing_fields = composite_ok(boxed.fields())
  outgoing_fields[0] = (1, Value::int(32))
  assert_eq(composite_ok(boxed.get_field(1)).as_int(), Ok(30))

  let enum_desc = composite_ok(
    TypeDesc::enumeration(composite_named("CopyCase"), 0, [
      composite_case(
        1,
        "Named",
        composite_ok(
          CasePayload::named([composite_ok(FieldDesc::new(1, "item", int_ref))]),
        ),
      ),
    ]),
  )
  let input_named = [(1, Value::int(40))]
  let enum_value = composite_ok(Value::enum_named(enum_desc, 1, input_named))
  input_named[0] = (1, Value::int(41))
  let outgoing_named = composite_ok(enum_value.fields())
  outgoing_named[0] = (1, Value::int(42))
  assert_eq(composite_ok(enum_value.get_field(1)).as_int(), Ok(40))
}

///|
test "depth budget counts recursive enum Value nodes exactly" {
  let type_ref = composite_named("RecursiveDepth")
  let desc = composite_ok(
    TypeDesc::enumeration(type_ref, 0, [
      composite_case(1, "Leaf", CasePayload::unit()),
      composite_case(2, "Next", composite_ok(CasePayload::tuple([type_ref]))),
    ]),
  )
  let mut node = composite_ok(Value::enum_unit(desc, 1))
  for _ in 0..<64 {
    node = composite_ok(Value::enum_tuple(desc, 2, [node]))
  }
  assert_eq(node.depth(), 64)
  assert_eq(node.node_count(), 65)
  assert_true(
    composite_error_is(Value::enum_tuple(desc, 2, [node]), LimitExceeded, [
      Case(2),
      Index(0),
    ]),
  )
}

///|
test "node budget counts repeated immutable subtrees by occurrence" {
  let int_ref = composite_builtin(Int, [])
  let child_ref = composite_builtin(Array, [int_ref])
  let root_ref = composite_builtin(Array, [child_ref])
  let nine_values = Array::make(9, Value::int(1))
  let eight_values = Array::make(8, Value::int(1))
  let nine_node = composite_ok(Value::array(child_ref, nine_values))
  let eight_node = composite_ok(Value::array(child_ref, eight_values))
  let exact_children = Array::make(9999, nine_node)
  exact_children.push(eight_node)
  let exact = composite_ok(Value::array(root_ref, exact_children))
  assert_eq(exact.node_count(), 100000)
  assert_eq(exact.depth(), 2)
  let exceeded_children = Array::make(10000, nine_node)
  assert_true(
    composite_error_is(
      Value::array(root_ref, exceeded_children),
      LimitExceeded,
      [Index(9999)],
    ),
  )

  let mut growing = Value::int(0)
  let mut growing_type = int_ref
  for _ in 0..<15 {
    let parent_type = composite_builtin(Array, [growing_type])
    growing = composite_ok(Value::array(parent_type, [growing, growing]))
    growing_type = parent_type
  }
  assert_eq(growing.node_count(), 65535)
  let parent_type = composite_builtin(Array, [growing_type])
  assert_true(
    composite_error_is(
      Value::array(parent_type, [growing, growing]),
      LimitExceeded,
      [Index(1)],
    ),
  )
}

///|
test "collection budget is inclusive and precedes kind validation" {
  let int_ref = composite_builtin(Int, [])
  let exact_items = Array::make(10000, Value::int(7))
  let exact = composite_ok(
    Value::array(composite_builtin(Array, [int_ref]), exact_items),
  )
  assert_eq(composite_ok(exact.items()).length(), 10000)
  let excessive = Array::make(10001, Value::int(7))
  assert_true(
    composite_error_is(Value::array(int_ref, excessive), LimitExceeded, []),
  )
  let excessive_fields = Array::make(10001, (1, Value::int(7)))
  let scalar_desc = composite_ok(TypeDesc::builtin(int_ref))
  assert_true(
    composite_error_is(
      Value::structure(scalar_desc, excessive_fields),
      LimitExceeded,
      [],
    ),
  )
}
