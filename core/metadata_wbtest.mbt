///|
fn[T] meta_ok(result : Result[T, ReflectError]) -> T {
  match result {
    Ok(value) => value
    Err(_) => abort("invalid metadata test setup")
  }
}

///|
fn meta_ref(name : String) -> TypeRef {
  meta_ok(TypeRef::named(meta_ok(TypeKey::new("test.metadata", name, 1)), []))
}

///|
fn meta_field(id : Int32, name : String) -> FieldDesc {
  meta_ok(FieldDesc::new(id, name, meta_ok(TypeRef::builtin(Int, []))))
}

///|
test "metadata fields payload forms and shape failures" {
  let field = meta_field(1, "公开字段")
  assert_eq(field.id(), 1)
  assert_eq(field.name(), "公开字段")
  assert_true(field.type_ref() == meta_ok(TypeRef::builtin(Int, [])))
  assert_true(
    FieldDesc::new(0, "a", field.type_ref()) is Err(e) &&
    e.code() == InvalidDescriptor,
  )
  assert_true(
    FieldDesc::new(1, "", field.type_ref()) is Err(e) &&
    e.code() == InvalidDescriptor,
  )
  let unit = CasePayload::unit()
  let empty_named = meta_ok(CasePayload::named([]))
  assert_true(unit != empty_named)
  assert_eq(unit.kind(), PayloadKind::Unit)
  assert_eq(empty_named.kind(), PayloadKind::Named)
  assert_true(unit.fields() is Err(e) && e.code() == KindMismatch)
  assert_true(unit.items() is Err(e) && e.code() == KindMismatch)
  assert_true(unit.lookup_field(1) is Err(e) && e.code() == KindMismatch)
  assert_true(CasePayload::tuple([]) is Err(e) && e.code() == InvalidDescriptor)
  let tuple = meta_ok(CasePayload::tuple([field.type_ref()]))
  assert_eq(tuple.kind(), PayloadKind::Tuple)
  assert_true(tuple.fields() is Err(e) && e.code() == KindMismatch)
  assert_true(empty_named.items() is Err(e) && e.code() == KindMismatch)
  assert_true(
    empty_named.lookup_field(-1) is Err(e) && e.code() == UnknownField,
  )
}

///|
test "member order uniqueness scopes and error priority" {
  let a = meta_field(2, "second")
  let b = meta_field(1, "first")
  let reference = meta_ref("Record")
  let structure = meta_ok(TypeDesc::structure(reference, 0, [a, b]))
  assert_eq(structure.kind(), TypeKind::Struct)
  assert_true(structure.type_ref() == reference)
  assert_eq(structure.declaration_arity(), 0)
  assert_true(meta_ok(structure.fields()) == [a, b])
  assert_true(structure.lookup_field(2) == Ok(a))
  assert_true(structure.lookup_field(0) is Err(e) && e.code() == UnknownField)
  assert_true(structure.lookup_case(1) is Err(e) && e.code() == KindMismatch)
  assert_true(structure.cases() is Err(e) && e.code() == KindMismatch)
  assert_true(
    TypeDesc::structure(reference, 0, [a, meta_field(2, "other")]) is Err(e) &&
    e.code() == DuplicateMember,
  )
  assert_true(
    CasePayload::named([a, meta_field(3, "second")]) is Err(e) &&
    e.code() == DuplicateMember,
  )
  let case_a = meta_ok(CaseDesc::new(2, "A", meta_ok(CasePayload::named([a]))))
  let case_b = meta_ok(CaseDesc::new(1, "B", meta_ok(CasePayload::named([a]))))
  let enumeration = meta_ok(
    TypeDesc::enumeration(reference, 0, [case_a, case_b]),
  )
  assert_eq(enumeration.kind(), TypeKind::Enum)
  assert_true(meta_ok(enumeration.cases()) == [case_a, case_b])
  assert_true(enumeration.lookup_case(1) == Ok(case_b))
  assert_true(enumeration.lookup_case(-1) is Err(e) && e.code() == UnknownCase)
  assert_true(enumeration.fields() is Err(e) && e.code() == KindMismatch)
  assert_true(enumeration.lookup_field(2) is Err(e) && e.code() == KindMismatch)
  assert_true(
    TypeDesc::enumeration(reference, 0, [case_a, case_a]) is Err(e) &&
    e.code() == DuplicateMember,
  )
  assert_true(
    TypeDesc::enumeration(reference, 0, [
      case_a,
      meta_ok(CaseDesc::new(3, "A", CasePayload::unit())),
    ])
    is Err(e) &&
    e.code() == DuplicateMember,
  )
  assert_true(
    CaseDesc::new(-1, "A", CasePayload::unit()) is Err(e) &&
    e.code() == InvalidDescriptor,
  )
  assert_true(
    CaseDesc::new(1, "", CasePayload::unit()) is Err(e) &&
    e.code() == InvalidDescriptor,
  )
  assert_true(
    TypeDesc::structure(reference, -1, [a, a]) is Err(e) &&
    e.code() == InvalidArity,
  )
  assert_true(
    TypeDesc::structure(meta_ok(TypeRef::builtin(Int, [])), -1, [a, a])
    is Err(e) &&
    e.code() == InvalidDescriptor,
  )
}

///|
test "all builtin descriptor kinds and closed named arity" {
  let int = meta_ok(TypeRef::builtin(Int, []))
  for tag in [BuiltinTag::Unit, Bool, Int, Int64, Double, String] {
    let desc = meta_ok(TypeDesc::builtin(meta_ok(TypeRef::builtin(tag, []))))
    assert_eq(desc.kind(), TypeKind::Scalar)
    assert_eq(desc.declaration_arity(), 0)
  }
  for
    (tag, kind) in [
      (BuiltinTag::Array, TypeKind::Array),
      (BuiltinTag::Option, TypeKind::Option),
    ] {
    let desc = meta_ok(TypeDesc::builtin(meta_ok(TypeRef::builtin(tag, [int]))))
    assert_eq(desc.kind(), kind)
    assert_eq(desc.declaration_arity(), 1)
  }
  let desc = meta_ok(
    TypeDesc::builtin(meta_ok(TypeRef::builtin(Result, [int, int]))),
  )
  assert_eq(desc.kind(), TypeKind::Result)
  assert_eq(desc.declaration_arity(), 2)
  assert_true(desc.fields() is Err(e) && e.code() == KindMismatch)
  assert_true(desc.cases() is Err(e) && e.code() == KindMismatch)
  let reference = meta_ref("Empty")
  let empty_enum = meta_ok(TypeDesc::enumeration(reference, 0, []))
  assert_true(meta_ok(empty_enum.cases()).is_empty())
  assert_true(
    TypeDesc::builtin(reference) is Err(e) && e.code() == InvalidDescriptor,
  )
  let box = meta_ok(
    TypeRef::named(meta_ok(TypeKey::new("test.metadata", "Box", 1)), [int]),
  )
  assert_true(
    TypeDesc::structure(box, 0, []) is Err(e) && e.code() == InvalidArity,
  )
  assert_eq(meta_ok(TypeDesc::structure(box, 1, [])).declaration_arity(), 1)
}

///|
test "all descriptor input and output collections detached" {
  let a = meta_field(1, "a")
  let b = meta_field(2, "b")
  let fields = [a]
  let payload = meta_ok(CasePayload::named(fields))
  let desc = meta_ok(TypeDesc::structure(meta_ref("Record"), 0, fields))
  fields[0] = b
  assert_true(payload.lookup_field(1) == Ok(a))
  assert_true(desc.lookup_field(1) == Ok(a))
  meta_ok(payload.fields()).clear()
  meta_ok(desc.fields()).clear()
  assert_true(payload.lookup_field(1) == Ok(a))
  assert_true(desc.lookup_field(1) == Ok(a))
  let items = [a.type_ref()]
  let tuple = meta_ok(CasePayload::tuple(items))
  items.clear()
  meta_ok(tuple.items()).clear()
  assert_eq(meta_ok(tuple.items()).length(), 1)
  let case = meta_ok(CaseDesc::new(1, "A", payload))
  let cases = [case]
  let enumeration = meta_ok(TypeDesc::enumeration(meta_ref("Enum"), 0, cases))
  cases.clear()
  meta_ok(enumeration.cases()).clear()
  assert_true(enumeration.lookup_case(1) == Ok(case))
  assert_eq(case.id(), 1)
  assert_eq(case.name(), "A")
  assert_true(case.payload() == payload)
}

///|
test "descriptor collection budgets exact and exceeded before other errors" {
  let reference = meta_ref("Large")
  let fields : Array[FieldDesc] = []
  let cases : Array[CaseDesc] = []
  for i in 1..<=10000 {
    fields.push(meta_field(i, "f\{i}"))
    cases.push(meta_ok(CaseDesc::new(i, "C\{i}", CasePayload::unit())))
  }
  assert_true(TypeDesc::structure(reference, 0, fields) is Ok(_))
  assert_true(CasePayload::named(fields) is Ok(_))
  assert_true(TypeDesc::enumeration(reference, 0, cases) is Ok(_))
  let items = Array::make(10000, fields[0].type_ref())
  assert_true(CasePayload::tuple(items) is Ok(_))
  fields.push(fields[0])
  cases.push(cases[0])
  items.push(items[0])
  assert_true(
    TypeDesc::structure(items[0], -1, fields) is Err(e) &&
    e.code() == LimitExceeded,
  )
  assert_true(CasePayload::named(fields) is Err(e) && e.code() == LimitExceeded)
  assert_true(
    TypeDesc::enumeration(items[0], -1, cases) is Err(e) &&
    e.code() == LimitExceeded,
  )
  assert_true(CasePayload::tuple(items) is Err(e) && e.code() == LimitExceeded)
}
