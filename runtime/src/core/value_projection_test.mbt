///|
test "ordered generic identities keep a repeated nonzero node distinct from the first" {
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let text = @core.TypeRef::builtin(@core.String, []).unwrap()
  let key = @core.TypeKey::new("value.projection", "Generic", 1).unwrap()
  let right = @core.TypeRef::named(key, [integer, text, text]).unwrap()
  let left = @core.TypeRef::named(key, [integer, text, integer]).unwrap()
  let rebuilt = @core.TypeRef::named(key, [
    integer,
    text,
    @core.TypeRef::builtin(@core.String, []).unwrap(),
  ]).unwrap()
  assert_true(right != left)
  assert_true(right == rebuilt)
  assert_eq(Hash::hash(right), Hash::hash(rebuilt))
  let descriptor = @core.TypeDesc::structure(left, 3, []).unwrap()
  let child = @core.Value::structure(descriptor, []).unwrap()
  let array = @core.TypeRef::builtin(@core.Array, [right]).unwrap()
  match @core.Value::array(array, [child]) {
    Err(error) => {
      assert_eq(error.code(), @core.TypeMismatch)
      assert_eq(error.path(), [@core.Index(0)])
    }
    Ok(_) => fail("reused the wrong interned argument")
  }
}

///|
test "projection order precedes an earlier bad child and reports the first bad identity" {
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let items = @core.TypeRef::builtin(@core.Array, [integer]).unwrap()
  let first = @core.FieldDesc::new(31, "first", items).unwrap()
  let second = @core.FieldDesc::new(17, "second", items).unwrap()
  let aliases = @core.CasePayload::named([first, second]).unwrap()
  let case = @core.CaseDesc::new(5, "Pair", aliases).unwrap()
  let key = @core.TypeKey::new("value.projection", "Pair", 1).unwrap()
  let named = @core.TypeRef::named(key, []).unwrap()
  let desc = @core.TypeDesc::enumeration(named, 0, [case]).unwrap()
  let row = @core.Value::array(items, [@core.Value::int(3)]).unwrap()
  let bad = @core.Value::bool(true)
  match @core.Value::enum_named(desc, 5, [(31, bad), (99, row)]) {
    Err(error) => {
      assert_eq(error.code(), @core.TypeMismatch)
      assert_eq(error.path(), [@core.Case(5)])
    }
    Ok(_) => fail("accepted an undeclared field")
  }
  match @core.Value::enum_named(desc, 5, [(31, bad), (17, bad)]) {
    Err(error) => {
      assert_eq(error.code(), @core.TypeMismatch)
      assert_eq(error.path(), [@core.Case(5), @core.Field(31)])
    }
    Ok(_) => fail("accepted two mismatched child types")
  }
  match @core.Value::enum_named(desc, 5, [(31, row), (17, bad)]) {
    Err(error) => {
      assert_eq(error.code(), @core.TypeMismatch)
      assert_eq(error.path(), [@core.Case(5), @core.Field(17)])
    }
    Ok(_) => fail("accepted a mismatched second type")
  }
  let value = @core.Value::enum_named(desc, 5, [(31, row), (17, row)]).unwrap()
  assert_eq(value.node_count(), 5)
  assert_eq(value.depth(), 2)
  assert_eq(value.get_field(17).unwrap().get_index(0).unwrap().as_int(), Ok(3))
}

///|
test "tuple reads preserve each scalar and reveal only the selected case" {
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let payload = @core.CasePayload::tuple([integer, integer]).unwrap()
  let case = @core.CaseDesc::new(11, "Two", payload).unwrap()
  let other = @core.CaseDesc::new(12, "Empty", @core.CasePayload::unit()).unwrap()
  let key = @core.TypeKey::new("value.projection", "Choice", 2).unwrap()
  let named = @core.TypeRef::named(key, []).unwrap()
  let desc = @core.TypeDesc::enumeration(named, 0, [case, other]).unwrap()
  let source = [@core.Value::int(37), @core.Value::int(-23)]
  let value = @core.Value::enum_tuple(desc, 11, source).unwrap()
  source.clear()
  let exported = value.items().unwrap()
  assert_eq(exported[1].as_int(), Ok(-23))
  exported[1] = @core.Value::unit()
  assert_true(value.type_ref() == named)
  assert_eq(value.kind(), @core.Enum)
  assert_eq(value.case_id(), Ok(11))
  assert_eq(value.get_index(0).unwrap().as_int(), Ok(37))
  assert_eq(value.get_index(1).unwrap().as_int(), Ok(-23))
  for query in [12, 13] {
    match value.get_case(query) {
      Err(error) => {
        assert_eq(error.code(), @core.UnknownCase)
        assert_eq(error.path(), [@core.Case(query)])
      }
      Ok(_) => fail("exposed an unselected case")
    }
  }
  for index in [-1, 2] {
    match value.get_index(index) {
      Err(error) => {
        assert_eq(error.code(), @core.IndexOutOfBounds)
        assert_eq(error.path(), [@core.Case(11), @core.Index(index)])
      }
      Ok(_) => fail("accepted an index outside the tuple")
    }
  }
  assert_eq(value.get_case(11).unwrap().items().unwrap()[1].as_int(), Ok(-23))
}
