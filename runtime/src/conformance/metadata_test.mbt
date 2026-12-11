///|
fn metadata_ref(name : String, args : Array[@core.TypeRef]) -> @core.TypeRef {
  expect_ok(
    @core.TypeRef::named(
      expect_ok(@core.TypeKey::new("test.metadata", name, 1)),
      args,
    ),
  )
}

///|
fn metadata_field(id : Int32, name : String) -> @core.FieldDesc {
  expect_ok(@core.FieldDesc::new(id, name, int_ref()))
}

///|
fn metadata_case(
  id : Int32,
  name : String,
  payload : @core.CasePayload,
) -> @core.CaseDesc {
  expect_ok(@core.CaseDesc::new(id, name, payload))
}

///|
fn[T] metadata_error(
  result : Result[T, @core.ReflectError],
  code : @core.ErrorCode,
) -> Bool {
  match result {
    Err(error) => error.code() == code && error.path().is_empty()
    _ => false
  }
}

///|
test "RF-META-01/field-case-validation Unicode and positive identity" {
  let field = metadata_field(2147483647, "名字")
  assert_eq(field.id(), 2147483647)
  assert_eq(field.name(), "名字")
  assert_true(field.type_ref() == int_ref())
  let case = metadata_case(1, "分支", @core.CasePayload::unit())
  assert_eq(case.id(), 1)
  assert_eq(case.name(), "分支")
  assert_true(case.payload() == @core.CasePayload::unit())
  for id in [0, -1] {
    assert_true(
      metadata_error(
        @core.FieldDesc::new(id, "field", int_ref()),
        @core.ErrorCode::InvalidDescriptor,
      ),
    )
    assert_true(
      metadata_error(
        @core.CaseDesc::new(id, "Case", @core.CasePayload::unit()),
        @core.ErrorCode::InvalidDescriptor,
      ),
    )
  }
  assert_true(
    metadata_error(
      @core.FieldDesc::new(1, "", int_ref()),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  assert_true(
    metadata_error(
      @core.CaseDesc::new(1, "", @core.CasePayload::unit()),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
}

///|
test "RF-META-01/payload-shapes preserve unit tuple named distinctions" {
  let unit = @core.CasePayload::unit()
  let tuple = expect_ok(@core.CasePayload::tuple([int_ref()]))
  let named = expect_ok(@core.CasePayload::named([]))
  assert_true(unit.kind() == @core.PayloadKind::Unit)
  assert_true(tuple.kind() == @core.PayloadKind::Tuple)
  assert_true(named.kind() == @core.PayloadKind::Named)
  assert_true(unit != tuple && unit != named && tuple != named)
  assert_true(
    metadata_error(
      @core.CasePayload::tuple([]),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  assert_eq(expect_ok(named.fields()).length(), 0)
  assert_eq(expect_ok(tuple.items()).length(), 1)
  assert_true(metadata_error(unit.items(), @core.ErrorCode::KindMismatch))
  assert_true(metadata_error(unit.fields(), @core.ErrorCode::KindMismatch))
  assert_true(metadata_error(named.items(), @core.ErrorCode::KindMismatch))
  assert_true(metadata_error(tuple.fields(), @core.ErrorCode::KindMismatch))
  assert_true(
    metadata_error(tuple.lookup_field(-1), @core.ErrorCode::KindMismatch),
  )
  assert_true(
    metadata_error(unit.lookup_field(0), @core.ErrorCode::KindMismatch),
  )
  assert_true(
    metadata_error(named.lookup_field(-1), @core.ErrorCode::UnknownField),
  )
}

///|
test "RF-META-01/declaration-shape arity and query errors" {
  let type_ref = metadata_ref("Record", [])
  let record = expect_ok(
    @core.TypeDesc::structure(type_ref, 0, [metadata_field(1, "name")]),
  )
  assert_true(record.kind() == @core.TypeKind::Struct)
  assert_true(record.type_ref() == type_ref)
  assert_eq(record.declaration_arity(), 0)
  assert_eq(expect_ok(record.lookup_field(1)).name(), "name")
  assert_true(
    metadata_error(record.lookup_field(0), @core.ErrorCode::UnknownField),
  )
  assert_true(
    metadata_error(record.lookup_field(-1), @core.ErrorCode::UnknownField),
  )
  assert_true(
    metadata_error(record.lookup_case(-1), @core.ErrorCode::KindMismatch),
  )
  assert_true(metadata_error(record.cases(), @core.ErrorCode::KindMismatch))
  assert_true(
    metadata_error(
      @core.TypeDesc::structure(int_ref(), -1, []),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  assert_true(
    metadata_error(
      @core.TypeDesc::enumeration(int_ref(), -1, []),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  for arity in [-1, 1] {
    assert_true(
      metadata_error(
        @core.TypeDesc::structure(type_ref, arity, []),
        @core.ErrorCode::InvalidArity,
      ),
    )
    assert_true(
      metadata_error(
        @core.TypeDesc::enumeration(type_ref, arity, []),
        @core.ErrorCode::InvalidArity,
      ),
    )
  }
  let generic_ref = metadata_ref("Box", [int_ref()])
  assert_true(
    expect_ok(@core.TypeDesc::structure(generic_ref, 1, [])).type_ref() ==
    generic_ref,
  )
  assert_true(
    metadata_error(
      @core.TypeDesc::structure(generic_ref, 0, []),
      @core.ErrorCode::InvalidArity,
    ),
  )
  assert_true(
    metadata_error(
      @core.TypeDesc::builtin(type_ref),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
}

///|
test "RF-META-01/builtin-descriptors use core defined kind and arity" {
  for
    tag in [
      @core.BuiltinTag::Unit,
      @core.BuiltinTag::Bool,
      @core.BuiltinTag::Int,
      @core.BuiltinTag::Int64,
      @core.BuiltinTag::Double,
      @core.BuiltinTag::String,
    ] {
    let desc = expect_ok(
      @core.TypeDesc::builtin(expect_ok(@core.TypeRef::builtin(tag, []))),
    )
    assert_true(desc.kind() == @core.TypeKind::Scalar)
    assert_eq(desc.declaration_arity(), 0)
    assert_true(metadata_error(desc.fields(), @core.ErrorCode::KindMismatch))
    assert_true(metadata_error(desc.cases(), @core.ErrorCode::KindMismatch))
  }
  for
    (tag, kind, arity, args) in [
      (@core.BuiltinTag::Array, @core.TypeKind::Array, 1, [int_ref()]),
      (@core.BuiltinTag::Option, @core.TypeKind::Option, 1, [int_ref()]),
      (
        @core.BuiltinTag::Result,
        @core.TypeKind::Result,
        2,
        [int_ref(), int_ref()],
      ),
    ] {
    let ref_value = expect_ok(@core.TypeRef::builtin(tag, args))
    let desc = expect_ok(@core.TypeDesc::builtin(ref_value))
    assert_true(desc.kind() == kind)
    assert_eq(desc.declaration_arity(), arity)
    assert_true(desc.type_ref() == ref_value)
    assert_true(
      metadata_error(desc.lookup_field(1), @core.ErrorCode::KindMismatch),
    )
    assert_true(
      metadata_error(desc.lookup_case(1), @core.ErrorCode::KindMismatch),
    )
  }
}

///|
test "RF-META-01/duplicate-members independent IDs and names" {
  let ref_value = metadata_ref("Record", [])
  for
    fields in [
      [metadata_field(1, "a"), metadata_field(1, "b")],
      [metadata_field(1, "a"), metadata_field(2, "a")],
    ] {
    assert_true(
      metadata_error(
        @core.TypeDesc::structure(ref_value, 0, fields),
        @core.ErrorCode::DuplicateMember,
      ),
    )
    assert_true(
      metadata_error(
        @core.CasePayload::named(fields),
        @core.ErrorCode::DuplicateMember,
      ),
    )
  }
  let unit = @core.CasePayload::unit()
  for
    cases in [
      [metadata_case(1, "A", unit), metadata_case(1, "B", unit)],
      [metadata_case(1, "A", unit), metadata_case(2, "A", unit)],
    ] {
    assert_true(
      metadata_error(
        @core.TypeDesc::enumeration(ref_value, 0, cases),
        @core.ErrorCode::DuplicateMember,
      ),
    )
  }
  let duplicate = [metadata_field(1, "a"), metadata_field(1, "b")]
  assert_true(
    metadata_error(
      @core.TypeDesc::structure(ref_value, 1, duplicate),
      @core.ErrorCode::InvalidArity,
    ),
  )
}

///|
test "RF-VIS-01/public-empty-enum and case local FieldId reuse" {
  let empty = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("Hidden", []), 0, []),
  )
  assert_true(empty.kind() == @core.TypeKind::Enum)
  assert_eq(expect_ok(empty.cases()).length(), 0)
  for id in [-1, 0, 1] {
    assert_true(
      metadata_error(empty.lookup_case(id), @core.ErrorCode::UnknownCase),
    )
  }
  assert_true(
    metadata_error(empty.lookup_field(-1), @core.ErrorCode::KindMismatch),
  )
  assert_true(metadata_error(empty.fields(), @core.ErrorCode::KindMismatch))
  let payload_a = expect_ok(
    @core.CasePayload::named([metadata_field(7, "first")]),
  )
  let payload_b = expect_ok(
    @core.CasePayload::named([metadata_field(7, "second")]),
  )
  let desc = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("Event", []), 0, [
      metadata_case(1, "A", payload_a),
      metadata_case(2, "B", payload_b),
    ]),
  )
  let a = expect_ok(desc.lookup_case(1)).payload()
  let b = expect_ok(desc.lookup_case(2)).payload()
  assert_eq(expect_ok(a.lookup_field(7)).name(), "first")
  assert_eq(expect_ok(b.lookup_field(7)).name(), "second")
  assert_true(metadata_error(a.lookup_field(99), @core.ErrorCode::UnknownField))
  assert_true(
    metadata_error(desc.lookup_case(99), @core.ErrorCode::UnknownCase),
  )
}

///|
test "RF-META-01/ordered-structural-equality and collection isolation" {
  let ref_value = metadata_ref("Record", [])
  let fields = [metadata_field(9, "first"), metadata_field(2, "second")]
  let original = expect_ok(@core.TypeDesc::structure(ref_value, 0, fields))
  let same = expect_ok(@core.TypeDesc::structure(ref_value, 0, fields))
  let reversed = expect_ok(
    @core.TypeDesc::structure(ref_value, 0, [fields[1], fields[0]]),
  )
  assert_true(original == same && original != reversed)
  fields.clear()
  let returned = expect_ok(original.fields())
  assert_eq(returned[0].id(), 9)
  assert_eq(returned[1].id(), 2)
  returned.clear()
  assert_true(original == same)
  let named_fields = [metadata_field(1, "value")]
  let payload = expect_ok(@core.CasePayload::named(named_fields))
  named_fields.clear()
  expect_ok(payload.fields()).clear()
  assert_eq(expect_ok(payload.fields()).length(), 1)
  let items = [int_ref()]
  let tuple = expect_ok(@core.CasePayload::tuple(items))
  items.clear()
  expect_ok(tuple.items()).clear()
  assert_eq(expect_ok(tuple.items()).length(), 1)
  let cases = [
    metadata_case(7, "First", payload),
    metadata_case(2, "Second", tuple),
  ]
  let enumeration = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("Event", []), 0, cases),
  )
  let enum_same = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("Event", []), 0, cases),
  )
  let enum_reversed = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("Event", []), 0, [
      cases[1],
      cases[0],
    ]),
  )
  assert_true(enumeration == enum_same && enumeration != enum_reversed)
  cases.clear()
  expect_ok(enumeration.cases()).clear()
  assert_true(enumeration == enum_same)
  assert_eq(expect_ok(enumeration.cases())[0].id(), 7)
  assert_true(
    original !=
    expect_ok(
      @core.TypeDesc::structure(
        metadata_ref("Other", []),
        0,
        expect_ok(original.fields()),
      ),
    ),
  )
}

///|
test "RF-META-01/collection-boundaries exact10000 rejected10001 and error precedence" {
  let fields : Array[@core.FieldDesc] = []
  let cases : Array[@core.CaseDesc] = []
  for i = 1; i <= 10000; i = i + 1 {
    fields.push(metadata_field(i, "field\{i}"))
    cases.push(metadata_case(i, "Case\{i}", @core.CasePayload::unit()))
  }
  let ref_value = metadata_ref("Wide", [])
  assert_eq(
    expect_ok(
      expect_ok(@core.TypeDesc::structure(ref_value, 0, fields)).fields(),
    ).length(),
    10000,
  )
  assert_eq(
    expect_ok(
      expect_ok(@core.TypeDesc::enumeration(ref_value, 0, cases)).cases(),
    ).length(),
    10000,
  )
  assert_eq(
    expect_ok(expect_ok(@core.CasePayload::named(fields)).fields()).length(),
    10000,
  )
  let items = Array::make(10000, int_ref())
  assert_eq(
    expect_ok(expect_ok(@core.CasePayload::tuple(items)).items()).length(),
    10000,
  )
  fields.push(fields[0])
  cases.push(cases[0])
  items.push(int_ref())
  assert_true(
    metadata_error(
      @core.TypeDesc::structure(ref_value, 0, fields),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_true(
    metadata_error(
      @core.TypeDesc::enumeration(ref_value, 0, cases),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_true(
    metadata_error(
      @core.CasePayload::named(fields),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_true(
    metadata_error(
      @core.CasePayload::tuple(items),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_true(
    metadata_error(
      @core.TypeDesc::structure(int_ref(), -1, fields),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_true(
    metadata_error(
      @core.TypeDesc::enumeration(int_ref(), -1, cases),
      @core.ErrorCode::LimitExceeded,
    ),
  )
}
