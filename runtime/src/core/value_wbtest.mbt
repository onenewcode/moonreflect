///|
fn[T] value_ok(result : Result[T, ReflectError]) -> T {
  match result {
    Ok(value) => value
    Err(_) => abort("invalid value test setup")
  }
}

///|
fn[T] value_error(result : Result[T, ReflectError], code : ErrorCode) -> Bool {
  result is Err(error) && error.code() == code && error.path().is_empty()
}

///|
test "scalar factories fix identity and every wrong scalar query fails" {
  let values = [
    Value::unit(),
    Value::bool(true),
    Value::int(-42),
    Value::int64(9007199254740993L),
    Value::double(1.25),
    value_ok(Value::string("文本😀")),
  ]
  let tags = [BuiltinTag::Unit, Bool, Int, Int64, Double, String]
  for i, value in values {
    assert_eq(value.kind(), TypeKind::Scalar)
    assert_true(value.type_ref() == value_ok(TypeRef::builtin(tags[i], [])))
    let queries = [
      value.as_unit().map(fn(_) { () }),
      value.as_bool().map(fn(_) { () }),
      value.as_int().map(fn(_) { () }),
      value.as_int64().map(fn(_) { () }),
      value.as_double().map(fn(_) { () }),
      value.as_string().map(fn(_) { () }),
    ]
    for j, query in queries {
      if i == j {
        assert_true(query is Ok(_))
      } else {
        assert_true(value_error(query, TypeMismatch))
      }
    }
  }
  assert_eq(value_ok(values[0].as_unit()), ())
  assert_eq(value_ok(values[1].as_bool()), true)
  assert_eq(value_ok(values[2].as_int()), -42)
  assert_eq(value_ok(values[3].as_int64()), 9007199254740993L)
  assert_eq(value_ok(values[4].as_double()), 1.25)
  assert_eq(value_ok(values[5].as_string()), "文本😀")
}

///|
test "scalar double preserves special values and signed zero" {
  assert_true(value_ok(Value::double(0.0 / 0.0).as_double()).is_nan())
  assert_true(value_ok(Value::double(1.0 / 0.0).as_double()).is_pos_inf())
  assert_true(value_ok(Value::double(-1.0 / 0.0).as_double()).is_neg_inf())
  let negative_zero = value_ok(Value::double(-0.0).as_double())
  assert_true((1.0 / negative_zero).is_neg_inf())
  assert_true((1.0 / value_ok(Value::double(0.0).as_double())).is_pos_inf())
}

///|
test "scalar string UTF8 exact byte boundaries for every width" {
  assert_eq(value_ok(value_ok(Value::string("")).as_string()), "")
  for
    (character, count, suffix) in [
      ('a', 1048576, ""),
      ('é', 524288, ""),
      ('界', 349525, "a"),
      ('😀', 262144, ""),
    ] {
    let exact = String::make(count, character) + suffix
    assert_eq(value_ok(value_ok(Value::string(exact)).as_string()), exact)
    assert_true(value_error(Value::string(exact + "a"), LimitExceeded))
  }
}

///|
test "scalar string preserves isolated surrogates and budgets replacement width" {
  for code in [0xd800, 0xdc00] {
    let lone = String::from_array([code.unsafe_to_char()])
    let exact = String::make(1048573, 'a') + lone
    assert_eq(value_ok(value_ok(Value::string(exact)).as_string()), exact)
    assert_true(value_error(Value::string(exact + "a"), LimitExceeded))
    let followed = lone + "x"
    assert_eq(value_ok(value_ok(Value::string(followed)).as_string()), followed)
  }
}
