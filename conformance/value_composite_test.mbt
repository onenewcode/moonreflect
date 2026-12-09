///|
fn composite_int_ref() -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Int, []))
}

///|
fn composite_unit_ref() -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Unit, []))
}

///|
fn composite_named_ref(
  name : String,
  args : Array[@core.TypeRef],
) -> @core.TypeRef {
  expect_ok(
    @core.TypeRef::named(
      expect_ok(@core.TypeKey::new("test.value.composite", name, 1)),
      args,
    ),
  )
}

///|
fn composite_field(
  id : Int32,
  name : String,
  field_type : @core.TypeRef,
) -> @core.FieldDesc {
  expect_ok(@core.FieldDesc::new(id, name, field_type))
}

///|
fn[T] composite_error(
  result : Result[T, @core.ReflectError],
  code : @core.ErrorCode,
  path : Array[@core.PathSegment],
) -> Bool {
  match result {
    Err(error) => error.code() == code && error.path() == path
    Ok(_) => false
  }
}

///|
fn composite_array_ref(item : @core.TypeRef) -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Array, [item]))
}

///|
fn composite_int_value(value : Int32) -> @core.Value {
  @core.Value::int(value)
}

///|
fn composite_is_int(value : @core.Value, expected : Int32) -> Bool {
  match value.as_int() {
    Ok(actual) => actual == expected
    Err(_) => false
  }
}

///|
fn composite_is_unit(value : @core.Value) -> Bool {
  match value.as_unit() {
    Ok(_) => true
    Err(_) => false
  }
}

///|
test "RF-VAL-01 opaque composite values preserve all payload shapes and identities" {
  let int_ref = composite_int_ref()
  let unit_ref = composite_unit_ref()
  let structure_ref = composite_named_ref("Record", [])
  let structure_desc = expect_ok(
    @core.TypeDesc::structure(structure_ref, 0, [
      composite_field(7, "first", int_ref),
      composite_field(2, "second", unit_ref),
    ]),
  )
  let structure = expect_ok(
    @core.Value::structure(structure_desc, [
      (7, composite_int_value(10)),
      (2, @core.Value::unit()),
    ]),
  )
  assert_true(structure.type_ref() == structure_ref)
  assert_true(structure.kind() == @core.TypeKind::Struct)
  assert_eq(structure.node_count(), 3)
  assert_eq(structure.depth(), 1)
  let structure_fields = expect_ok(structure.fields())
  assert_eq(structure_fields.length(), 2)
  assert_eq(structure_fields[0].0, 7)
  assert_true(composite_is_int(structure_fields[0].1, 10))
  assert_eq(structure_fields[1].0, 2)
  assert_true(composite_is_unit(structure_fields[1].1))
  assert_true(composite_is_int(expect_ok(structure.get_field(7)), 10))

  let enum_ref = composite_named_ref("Event", [])
  let enum_desc = expect_ok(
    @core.TypeDesc::enumeration(enum_ref, 0, [
      expect_ok(@core.CaseDesc::new(11, "Ready", @core.CasePayload::unit())),
      expect_ok(
        @core.CaseDesc::new(
          12,
          "Pair",
          expect_ok(@core.CasePayload::tuple([int_ref, unit_ref])),
        ),
      ),
      expect_ok(
        @core.CaseDesc::new(
          13,
          "Named",
          expect_ok(
            @core.CasePayload::named([
              composite_field(7, "value", int_ref),
              composite_field(2, "marker", unit_ref),
            ]),
          ),
        ),
      ),
    ]),
  )
  let empty_enum_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("Empty", []), 0, []),
  )
  let unit_case = expect_ok(@core.Value::enum_unit(enum_desc, 11))
  assert_true(unit_case.type_ref() == enum_ref)
  assert_true(unit_case.kind() == @core.TypeKind::Enum)
  assert_eq(unit_case.node_count(), 1)
  assert_eq(unit_case.depth(), 0)
  assert_eq(expect_ok(unit_case.case_id()), 11)
  assert_eq(expect_ok(expect_ok(unit_case.get_case(11)).case_id()), 11)

  let tuple_case = expect_ok(
    @core.Value::enum_tuple(enum_desc, 12, [
      composite_int_value(20),
      @core.Value::unit(),
    ]),
  )
  let tuple_items = expect_ok(tuple_case.items())
  assert_eq(tuple_items.length(), 2)
  assert_true(composite_is_int(tuple_items[0], 20))
  assert_true(composite_is_unit(tuple_items[1]))
  assert_true(composite_is_int(expect_ok(tuple_case.get_index(0)), 20))
  assert_eq(tuple_case.node_count(), 3)
  assert_eq(tuple_case.depth(), 1)

  let named_case = expect_ok(
    @core.Value::enum_named(enum_desc, 13, [
      (7, composite_int_value(30)),
      (2, @core.Value::unit()),
    ]),
  )
  let named_fields = expect_ok(named_case.fields())
  assert_eq(named_fields.length(), 2)
  assert_eq(named_fields[0].0, 7)
  assert_true(composite_is_int(named_fields[0].1, 30))
  assert_eq(named_fields[1].0, 2)
  assert_true(composite_is_unit(named_fields[1].1))
  assert_true(composite_is_int(expect_ok(named_case.get_field(7)), 30))

  let empty_named_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("EmptyNamed", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          1,
          "NothingNamed",
          expect_ok(@core.CasePayload::named([])),
        ),
      ),
    ]),
  )
  let empty_named = expect_ok(@core.Value::enum_named(empty_named_desc, 1, []))
  assert_eq(expect_ok(empty_named.fields()).length(), 0)
  assert_true(
    composite_error(
      @core.Value::enum_unit(empty_named_desc, 1),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(1)],
    ),
  )
  // An empty public enum is valid metadata, but has no constructible branch.
  assert_eq(expect_ok(empty_enum_desc.cases()).length(), 0)
  assert_true(
    composite_error(
      @core.Value::enum_unit(empty_enum_desc, 1),
      @core.ErrorCode::UnknownCase,
      [],
    ),
  )
}

///|
test "RF-VAL-01 builtin containers options and results expose typed queries" {
  let int_ref = composite_int_ref()
  let array_ref = composite_array_ref(int_ref)
  let array = expect_ok(
    @core.Value::array(array_ref, [
      composite_int_value(1),
      composite_int_value(2),
    ]),
  )
  assert_true(array.type_ref() == array_ref)
  assert_true(array.kind() == @core.TypeKind::Array)
  assert_eq(array.node_count(), 3)
  assert_eq(array.depth(), 1)
  let array_items = expect_ok(array.items())
  assert_eq(array_items.length(), 2)
  assert_true(composite_is_int(array_items[0], 1))
  assert_true(composite_is_int(array_items[1], 2))
  assert_true(composite_is_int(expect_ok(array.get_index(1)), 2))

  let option_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Option, [int_ref]),
  )
  let none = expect_ok(@core.Value::none(option_ref))
  assert_true(none.type_ref() == option_ref)
  assert_true(none.kind() == @core.TypeKind::Option)
  assert_eq(none.node_count(), 1)
  assert_eq(none.depth(), 0)
  assert_true(
    match expect_ok(none.as_option()) {
      None => true
      Some(_) => false
    },
  )
  let some = expect_ok(@core.Value::some(option_ref, composite_int_value(3)))
  assert_eq(some.node_count(), 2)
  assert_eq(some.depth(), 1)
  assert_true(
    match expect_ok(some.as_option()) {
      None => false
      Some(value) => composite_is_int(value, 3)
    },
  )

  let result_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Result, [int_ref, option_ref]),
  )
  let ok = expect_ok(@core.Value::ok(result_ref, composite_int_value(4)))
  assert_true(ok.kind() == @core.TypeKind::Result)
  assert_eq(ok.node_count(), 2)
  assert_eq(ok.depth(), 1)
  assert_true(
    match expect_ok(ok.as_result()) {
      Ok(value) => composite_is_int(value, 4)
      Err(_) => false
    },
  )
  let err_value = expect_ok(@core.Value::none(option_ref))
  let err = expect_ok(@core.Value::err(result_ref, err_value))
  assert_true(
    match expect_ok(err.as_result()) {
      Ok(_) => false
      Err(value) => value.type_ref() == option_ref && value.node_count() == 1
    },
  )
  assert_eq(err.node_count(), 2)
  assert_eq(err.depth(), 1)

  let scalar = composite_int_value(5)
  assert_true(
    composite_error(scalar.fields(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.items(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.get_field(1), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.get_index(0), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.case_id(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.get_case(1), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.as_option(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(scalar.as_result(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(array.as_option(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(array.as_result(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(composite_error(none.fields(), @core.ErrorCode::KindMismatch, []))
  assert_true(composite_error(none.items(), @core.ErrorCode::KindMismatch, []))
  assert_true(
    composite_error(none.get_index(0), @core.ErrorCode::KindMismatch, []),
  )
}

///|
test "RF-ERR-01 composite factories reject wrong shapes identities and types precisely" {
  let int_ref = composite_int_ref()
  let unit_ref = composite_unit_ref()
  let structure_desc = expect_ok(
    @core.TypeDesc::structure(composite_named_ref("Record", []), 0, [
      composite_field(1, "first", int_ref),
      composite_field(2, "second", unit_ref),
    ]),
  )
  let tuple_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("TupleEvent", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          4,
          "Tuple",
          expect_ok(@core.CasePayload::tuple([int_ref, unit_ref])),
        ),
      ),
    ]),
  )
  let named_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("NamedEvent", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          5,
          "Named",
          expect_ok(
            @core.CasePayload::named([
              composite_field(8, "first", int_ref),
              composite_field(9, "second", unit_ref),
            ]),
          ),
        ),
      ),
    ]),
  )
  let array_ref = composite_array_ref(int_ref)

  // Input collection size takes precedence over wrong descriptor/container kind.
  let oversized_values = Array::make(10001, composite_int_value(0))
  assert_true(
    composite_error(
      @core.Value::structure(
        expect_ok(
          @core.TypeDesc::enumeration(composite_named_ref("E", []), 0, []),
        ),
        [],
      ),
      @core.ErrorCode::KindMismatch,
      [],
    ),
  )
  let malformed_structure_fields = Array::make(
    10001,
    (1, composite_int_value(0)),
  )
  assert_true(
    composite_error(
      @core.Value::enum_unit(structure_desc, 999),
      @core.ErrorCode::KindMismatch,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_tuple(tuple_desc, 999, oversized_values),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::structure(structure_desc, malformed_structure_fields),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::structure(tuple_desc, malformed_structure_fields),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::array(int_ref, oversized_values),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )

  assert_true(
    composite_error(
      @core.Value::structure(structure_desc, [
        (2, @core.Value::unit()),
        (1, composite_int_value(1)),
      ]),
      @core.ErrorCode::TypeMismatch,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::structure(structure_desc, [(1, composite_int_value(1))]),
      @core.ErrorCode::TypeMismatch,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::structure(structure_desc, [
        (1, composite_int_value(1)),
        (2, @core.Value::unit()),
        (3, @core.Value::unit()),
      ]),
      @core.ErrorCode::TypeMismatch,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::structure(structure_desc, [
        (1, composite_int_value(1)),
        (2, composite_int_value(2)),
      ]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Field(2)],
    ),
  )

  assert_true(
    composite_error(
      @core.Value::enum_unit(tuple_desc, 999),
      @core.ErrorCode::UnknownCase,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_tuple(tuple_desc, 4, [composite_int_value(1)]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(4)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_tuple(tuple_desc, 4, [
        composite_int_value(1),
        composite_int_value(2),
      ]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(4), @core.PathSegment::Index(1)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_unit(tuple_desc, 4),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(4)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_named(named_desc, 5, [
        (9, @core.Value::unit()),
        (8, composite_int_value(1)),
      ]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(5)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_named(named_desc, 5, [
        (8, composite_int_value(1)),
        (9, composite_int_value(2)),
      ]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(5), @core.PathSegment::Field(9)],
    ),
  )

  assert_true(
    composite_error(
      @core.Value::array(int_ref, []),
      @core.ErrorCode::KindMismatch,
      [],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::array(array_ref, [@core.Value::bool(true)]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Index(0)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::some(
        expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Option, [unit_ref])),
        composite_int_value(1),
      ),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Index(0)],
    ),
  )
  let result_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Result, [int_ref, unit_ref]),
  )
  assert_true(
    composite_error(
      @core.Value::ok(result_ref, @core.Value::unit()),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Index(0)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::err(result_ref, composite_int_value(1)),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Index(0)],
    ),
  )
}

///|
test "RF-ERR-01 composite queries distinguish kinds and expose stable error paths" {
  let int_ref = composite_int_ref()
  let structure_desc = expect_ok(
    @core.TypeDesc::structure(composite_named_ref("Record", []), 0, [
      composite_field(3, "value", int_ref),
    ]),
  )
  let structure = expect_ok(
    @core.Value::structure(structure_desc, [(3, composite_int_value(7))]),
  )
  assert_true(
    composite_error(structure.get_field(99), @core.ErrorCode::UnknownField, [
      @core.PathSegment::Field(99),
    ]),
  )
  assert_true(
    composite_error(structure.get_field(0), @core.ErrorCode::UnknownField, [
      @core.PathSegment::Field(0),
    ]),
  )
  assert_true(
    composite_error(structure.get_index(-1), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(structure.case_id(), @core.ErrorCode::KindMismatch, []),
  )

  let tuple_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("TupleEvent", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          6,
          "Tuple",
          expect_ok(@core.CasePayload::tuple([int_ref])),
        ),
      ),
      expect_ok(@core.CaseDesc::new(7, "Other", @core.CasePayload::unit())),
    ]),
  )
  let tuple = expect_ok(
    @core.Value::enum_tuple(tuple_desc, 6, [composite_int_value(1)]),
  )
  assert_true(
    composite_error(tuple.get_index(-1), @core.ErrorCode::IndexOutOfBounds, [
      @core.PathSegment::Case(6),
      @core.PathSegment::Index(-1),
    ]),
  )
  assert_true(
    composite_error(tuple.get_index(1), @core.ErrorCode::IndexOutOfBounds, [
      @core.PathSegment::Case(6),
      @core.PathSegment::Index(1),
    ]),
  )
  assert_true(
    composite_error(tuple.get_field(1), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(tuple.get_case(99), @core.ErrorCode::UnknownCase, [
      @core.PathSegment::Case(99),
    ]),
  )
  assert_true(
    composite_error(tuple.get_case(7), @core.ErrorCode::UnknownCase, [
      @core.PathSegment::Case(7),
    ]),
  )
  assert_true(
    composite_error(tuple.fields(), @core.ErrorCode::KindMismatch, []),
  )
  assert_true(
    composite_error(structure.items(), @core.ErrorCode::KindMismatch, []),
  )

  let hidden_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("Hidden", []), 0, []),
  )
  assert_true(
    composite_error(
      @core.Value::enum_unit(hidden_desc, 99),
      @core.ErrorCode::UnknownCase,
      [],
    ),
  )
}

///|
test "RF-SAFE-01 input and returned nested collections cannot mutate a Value" {
  let int_ref = composite_int_ref()
  let leaf_ref = composite_array_ref(int_ref)
  let leaf_source = [composite_int_value(1), composite_int_value(2)]
  let leaf = expect_ok(@core.Value::array(leaf_ref, leaf_source))
  let outer_ref = composite_array_ref(leaf_ref)
  let outer_source = [leaf, leaf]
  let outer = expect_ok(@core.Value::array(outer_ref, outer_source))
  let before = outer.node_count()
  assert_eq(before, 7)
  leaf_source.clear()
  outer_source.clear()
  assert_eq(expect_ok(leaf.items()).length(), 2)
  let first_query = expect_ok(outer.items())
  first_query.clear()
  assert_eq(expect_ok(outer.items()).length(), 2)
  let nested_query = expect_ok(expect_ok(outer.get_index(0)).items())
  nested_query.clear()
  assert_eq(expect_ok(expect_ok(outer.get_index(0)).items()).length(), 2)
  let tree_desc = expect_ok(
    @core.TypeDesc::structure(composite_named_ref("Tree", []), 0, [
      composite_field(1, "children", outer_ref),
    ]),
  )
  let fields_source = [(1, outer)]
  let tree = expect_ok(@core.Value::structure(tree_desc, fields_source))
  fields_source.clear()
  let fields_copy = expect_ok(tree.fields())
  let children_copy = fields_copy[0].1
  fields_copy.clear()
  assert_eq(expect_ok(tree.fields()).length(), 1)
  let children_items_copy = expect_ok(children_copy.items())
  children_items_copy.clear()
  assert_eq(expect_ok(expect_ok(tree.get_field(1)).items()).length(), 2)
  assert_eq(expect_ok(tree.get_field(1)).node_count(), before)
  assert_eq(tree.node_count(), before + 1)
  assert_eq(tree.depth(), 3)
}

///|
fn composite_recursive_desc() -> @core.TypeDesc {
  let ref_value = composite_named_ref("Recursive", [])
  expect_ok(
    @core.TypeDesc::enumeration(ref_value, 0, [
      expect_ok(@core.CaseDesc::new(1, "End", @core.CasePayload::unit())),
      expect_ok(
        @core.CaseDesc::new(
          2,
          "Next",
          expect_ok(@core.CasePayload::tuple([ref_value])),
        ),
      ),
    ]),
  )
}

///|
fn composite_recursive_value(levels : Int32) -> @core.Value {
  let desc = composite_recursive_desc()
  let mut value = expect_ok(@core.Value::enum_unit(desc, 1))
  for _i = 0; _i < levels; _i = _i + 1 {
    value = expect_ok(@core.Value::enum_tuple(desc, 2, [value]))
  }
  value
}

///|
fn composite_array_of_units(count : Int32) -> @core.Value {
  let unit_ref = composite_unit_ref()
  let array_ref = composite_array_ref(unit_ref)
  expect_ok(
    @core.Value::array(array_ref, Array::make(count, @core.Value::unit())),
  )
}

///|
test "RF-SAFE-01 depth and collection defaults allow exact boundary and reject excess" {
  let depth_63 = composite_recursive_value(63)
  assert_eq(depth_63.depth(), 63)
  let depth_64 = expect_ok(
    @core.Value::array(composite_array_ref(depth_63.type_ref()), [depth_63]),
  )
  assert_eq(depth_64.depth(), 64)
  assert_eq(depth_64.node_count(), 65)
  assert_true(
    composite_error(
      @core.Value::array(composite_array_ref(depth_64.type_ref()), [depth_64]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Index(0)],
    ),
  )

  let exact = composite_array_of_units(10000)
  assert_eq(exact.depth(), 1)
  assert_eq(exact.node_count(), 10001)
  assert_eq(expect_ok(exact.items()).length(), 10000)
  assert_true(
    composite_error(
      @core.Value::array(
        exact.type_ref(),
        Array::make(10001, @core.Value::unit()),
      ),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )

  let field_ref = composite_int_ref()
  let fields : Array[@core.FieldDesc] = []
  let values : Array[(Int32, @core.Value)] = []
  for id = 1; id <= 10000; id = id + 1 {
    fields.push(composite_field(id, "f\{id}", field_ref))
    values.push((id, composite_int_value(id)))
  }
  let desc = expect_ok(
    @core.TypeDesc::structure(composite_named_ref("Wide", []), 0, fields),
  )
  let wide = expect_ok(@core.Value::structure(desc, values))
  assert_eq(expect_ok(wide.fields()).length(), 10000)
  assert_eq(wide.node_count(), 10001)
  values.push((10001, composite_int_value(10001)))
  assert_true(
    composite_error(
      @core.Value::structure(desc, values),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )

  let tuple_items : Array[@core.TypeRef] = Array::make(10000, field_ref)
  let tuple_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("WideTuple", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          1,
          "Tuple",
          expect_ok(@core.CasePayload::tuple(tuple_items)),
        ),
      ),
    ]),
  )
  let tuple_values = Array::make(10000, composite_int_value(1))
  let tuple = expect_ok(@core.Value::enum_tuple(tuple_desc, 1, tuple_values))
  assert_eq(expect_ok(tuple.items()).length(), 10000)
  assert_eq(tuple.node_count(), 10001)
  tuple_values.push(composite_int_value(1))
  assert_true(
    composite_error(
      @core.Value::enum_tuple(tuple_desc, 1, tuple_values),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )

  let named_type_fields : Array[@core.FieldDesc] = []
  let named_values : Array[(Int32, @core.Value)] = []
  for id = 1; id <= 10000; id = id + 1 {
    named_type_fields.push(composite_field(id, "n\{id}", field_ref))
    named_values.push((id, composite_int_value(1)))
  }
  let named_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("WideNamed", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          1,
          "Named",
          expect_ok(@core.CasePayload::named(named_type_fields)),
        ),
      ),
    ]),
  )
  let named = expect_ok(@core.Value::enum_named(named_desc, 1, named_values))
  assert_eq(expect_ok(named.fields()).length(), 10000)
  assert_eq(named.node_count(), 10001)
  named_values.push((10001, composite_int_value(1)))
  assert_true(
    composite_error(
      @core.Value::enum_named(named_desc, 1, named_values),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )
}

///|
test "RF-SAFE-01 cached logical node count rejects shared growth before expansion" {
  let unit = @core.Value::unit()
  let unit_ref = composite_unit_ref()
  let many_ref = composite_array_ref(unit_ref)
  let many = expect_ok(@core.Value::array(many_ref, Array::make(9998, unit)))
  assert_eq(many.node_count(), 9999)
  let almost_ref = composite_array_ref(many_ref)
  let many_ten = expect_ok(
    @core.Value::array(many_ref, Array::make(9999, unit)),
  )
  let almost_children = Array::make(9, many_ten)
  almost_children.push(many)
  let almost = expect_ok(@core.Value::array(almost_ref, almost_children))
  // The ten child subtrees contain 99,999 nodes plus the root.
  assert_eq(almost.node_count(), 100000)
  assert_eq(almost.depth(), 2)

  let extra_ref = composite_array_ref(many_ref)
  assert_eq(many_ten.node_count(), 10000)
  let too_many = @core.Value::array(extra_ref, Array::make(10, many_ten))
  assert_true(
    composite_error(too_many, @core.ErrorCode::LimitExceeded, [
      @core.PathSegment::Index(9),
    ]),
  )
}

///|
test "RF-SAFE-01 option result and enum child limits count payload values exactly once" {
  let int_ref = composite_int_ref()
  let array_ref = composite_array_ref(int_ref)
  let array = expect_ok(
    @core.Value::array(array_ref, Array::make(9999, composite_int_value(1))),
  )
  assert_eq(array.node_count(), 10000)
  let option_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Option, [array_ref]),
  )
  let some = expect_ok(@core.Value::some(option_ref, array))
  assert_eq(some.node_count(), 10001)
  assert_eq(some.depth(), 2)
  let result_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Result, [array_ref, int_ref]),
  )
  assert_eq(expect_ok(@core.Value::ok(result_ref, array)).node_count(), 10001)
  assert_eq(
    expect_ok(@core.Value::err(result_ref, composite_int_value(1))).node_count(),
    2,
  )

  let enum_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("WideEnum", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          1,
          "Tuple",
          expect_ok(@core.CasePayload::tuple([array_ref, int_ref])),
        ),
      ),
    ]),
  )
  let tuple = expect_ok(
    @core.Value::enum_tuple(enum_desc, 1, [array, composite_int_value(2)]),
  )
  assert_eq(tuple.node_count(), 10002)
  assert_eq(tuple.depth(), 2)
  let named_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("WideNamed", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          1,
          "Named",
          expect_ok(
            @core.CasePayload::named([
              composite_field(3, "items", array_ref),
              composite_field(4, "id", int_ref),
            ]),
          ),
        ),
      ),
    ]),
  )
  let named = expect_ok(
    @core.Value::enum_named(named_desc, 1, [
      (3, array),
      (4, composite_int_value(2)),
    ]),
  )
  assert_eq(named.node_count(), 10002)
  assert_eq(named.depth(), 2)
}

///|
test "RF-ERR-01 each child is checked for type then limits before later children" {
  let int_ref = composite_int_ref()
  let deepest = composite_recursive_value(64)
  let record_ref = composite_named_ref("OrderedChecks", [])
  let type_first_desc = expect_ok(
    @core.TypeDesc::structure(record_ref, 0, [
      composite_field(1, "first", int_ref),
      composite_field(2, "second", int_ref),
    ]),
  )
  assert_true(
    composite_error(
      @core.Value::structure(type_first_desc, [
        (1, deepest),
        (2, @core.Value::bool(false)),
      ]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Field(1)],
    ),
  )
  let depth_first_desc = expect_ok(
    @core.TypeDesc::structure(record_ref, 0, [
      composite_field(1, "first", deepest.type_ref()),
      composite_field(2, "second", int_ref),
    ]),
  )
  assert_true(
    composite_error(
      @core.Value::structure(depth_first_desc, [
        (1, deepest),
        (2, @core.Value::bool(false)),
      ]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Field(1)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::array(composite_array_ref(deepest.type_ref()), [
        deepest,
        @core.Value::bool(false),
      ]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Index(0)],
    ),
  )

  let enum_desc = expect_ok(
    @core.TypeDesc::enumeration(composite_named_ref("OrderedEnum", []), 0, [
      expect_ok(
        @core.CaseDesc::new(
          1,
          "Tuple",
          expect_ok(@core.CasePayload::tuple([deepest.type_ref(), int_ref])),
        ),
      ),
      expect_ok(
        @core.CaseDesc::new(
          2,
          "Named",
          expect_ok(
            @core.CasePayload::named([
              composite_field(5, "first", deepest.type_ref()),
              composite_field(6, "second", int_ref),
            ]),
          ),
        ),
      ),
    ]),
  )
  assert_true(
    composite_error(
      @core.Value::enum_tuple(enum_desc, 1, [deepest, @core.Value::bool(false)]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Case(1), @core.PathSegment::Index(0)],
    ),
  )
  assert_true(
    composite_error(
      @core.Value::enum_named(enum_desc, 2, [
        (5, deepest),
        (6, @core.Value::bool(false)),
      ]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Case(2), @core.PathSegment::Field(5)],
    ),
  )
  // Field ID order validation precedes any child type/depth/node validation.
  assert_true(
    composite_error(
      @core.Value::enum_named(enum_desc, 2, [
        (6, deepest),
        (5, @core.Value::bool(false)),
      ]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Case(2)],
    ),
  )
}

///|
test "RF-SAFE-01 recursive shared trees reject exponential growth with cached counts" {
  let ref_value = composite_named_ref("Binary", [])
  let desc = expect_ok(
    @core.TypeDesc::enumeration(ref_value, 0, [
      expect_ok(@core.CaseDesc::new(1, "Leaf", @core.CasePayload::unit())),
      expect_ok(
        @core.CaseDesc::new(
          2,
          "Branch",
          expect_ok(@core.CasePayload::tuple([ref_value, ref_value])),
        ),
      ),
    ]),
  )
  let mut tree = expect_ok(@core.Value::enum_unit(desc, 1))
  let mut nodes = 1
  for level = 1; level <= 15; level = level + 1 {
    tree = expect_ok(@core.Value::enum_tuple(desc, 2, [tree, tree]))
    nodes = nodes * 2 + 1
    assert_eq(tree.node_count(), nodes)
    assert_eq(tree.depth(), level)
  }
  assert_eq(tree.node_count(), 65535)
  assert_true(
    composite_error(
      @core.Value::enum_tuple(desc, 2, [tree, tree]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Case(2), @core.PathSegment::Index(1)],
    ),
  )
  // Earlier node exhaustion must beat a later unrelated child type mismatch.
  let parent_desc = expect_ok(
    @core.TypeDesc::structure(composite_named_ref("SharedRoot", []), 0, [
      composite_field(1, "left", ref_value),
      composite_field(2, "right", ref_value),
      composite_field(3, "id", composite_int_ref()),
    ]),
  )
  assert_true(
    composite_error(
      @core.Value::structure(parent_desc, [
        (1, tree),
        (2, tree),
        (3, @core.Value::bool(false)),
      ]),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Field(2)],
    ),
  )
}

///|
test "RF-VAL-01 generic identities require full ordered TypeRef arguments" {
  let int_ref = composite_int_ref()
  let bool_ref = expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Bool, []))
  let box_int_ref = composite_named_ref("Box", [int_ref])
  let box_bool_ref = composite_named_ref("Box", [bool_ref])
  let box_int_desc = expect_ok(
    @core.TypeDesc::structure(box_int_ref, 1, [
      composite_field(1, "value", int_ref),
    ]),
  )
  let box_bool_desc = expect_ok(
    @core.TypeDesc::structure(box_bool_ref, 1, [
      composite_field(1, "value", bool_ref),
    ]),
  )
  let box_int = expect_ok(
    @core.Value::structure(box_int_desc, [(1, composite_int_value(1))]),
  )
  let box_bool = expect_ok(
    @core.Value::structure(box_bool_desc, [(1, @core.Value::bool(false))]),
  )
  assert_true(box_int.type_ref() != box_bool.type_ref())
  assert_true(
    composite_error(
      @core.Value::array(composite_array_ref(box_int_ref), [box_bool]),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Index(0)],
    ),
  )
  assert_true(composite_is_int(expect_ok(box_int.get_field(1)), 1))
}

///|
test "RF-VAL-01 empty struct and empty array keep single root node and zero depth" {
  let empty_desc = expect_ok(
    @core.TypeDesc::structure(composite_named_ref("EmptyRecord", []), 0, []),
  )
  assert_eq(expect_ok(empty_desc.fields()).length(), 0)
  let empty = expect_ok(@core.Value::structure(empty_desc, []))
  assert_true(empty.type_ref() == empty_desc.type_ref())
  assert_true(empty.kind() == @core.TypeKind::Struct)
  assert_eq(empty.node_count(), 1)
  assert_eq(empty.depth(), 0)
  let empty_fields = expect_ok(empty.fields())
  assert_eq(empty_fields.length(), 0)
  assert_true(
    composite_error(empty.get_field(1), @core.ErrorCode::UnknownField, [
      @core.PathSegment::Field(1),
    ]),
  )

  let array_ref = composite_array_ref(composite_int_ref())
  let empty_array = expect_ok(@core.Value::array(array_ref, []))
  assert_true(empty_array.type_ref() == array_ref)
  assert_true(empty_array.kind() == @core.TypeKind::Array)
  assert_eq(empty_array.node_count(), 1)
  assert_eq(empty_array.depth(), 0)
  let empty_items = expect_ok(empty_array.items())
  assert_eq(empty_items.length(), 0)
  assert_true(
    composite_error(
      empty_array.get_index(0),
      @core.ErrorCode::IndexOutOfBounds,
      [@core.PathSegment::Index(0)],
    ),
  )

  let option_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Option, [composite_int_ref()]),
  )
  let none = expect_ok(@core.Value::none(option_ref))
  assert_eq(none.node_count(), 1)
  assert_eq(none.depth(), 0)
}
