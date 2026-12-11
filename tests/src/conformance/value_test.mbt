///|
fn[T] value_error(
  result : Result[T, @core.ReflectError],
  code : @core.ErrorCode,
) -> Bool {
  match result {
    Err(error) => error.code() == code && error.path().is_empty()
    Ok(_) => false
  }
}

///|
test "RF-VAL-01 scalar identities and all tag mismatches" {
  let values = [
    @core.Value::unit(),
    @core.Value::bool(true),
    @core.Value::int(-2147483648),
    @core.Value::int64(9007199254740993L),
    @core.Value::double(1.25),
    expect_ok(@core.Value::string("你好 😀")),
  ]
  let tags = [
    @core.BuiltinTag::Unit,
    @core.BuiltinTag::Bool,
    @core.BuiltinTag::Int,
    @core.BuiltinTag::Int64,
    @core.BuiltinTag::Double,
    @core.BuiltinTag::String,
  ]
  for i, value in values {
    assert_eq(value.kind(), @core.TypeKind::Scalar)
    assert_true(
      value.type_ref() == expect_ok(@core.TypeRef::builtin(tags[i], [])),
    )
    assert_eq(value.type_ref().args().length(), 0)
    // Every accessor is checked against every other scalar tag.
    if i != 0 {
      assert_true(value_error(value.as_unit(), @core.ErrorCode::TypeMismatch))
    }
    if i != 1 {
      assert_true(value_error(value.as_bool(), @core.ErrorCode::TypeMismatch))
    }
    if i != 2 {
      assert_true(value_error(value.as_int(), @core.ErrorCode::TypeMismatch))
    }
    if i != 3 {
      assert_true(value_error(value.as_int64(), @core.ErrorCode::TypeMismatch))
    }
    if i != 4 {
      assert_true(value_error(value.as_double(), @core.ErrorCode::TypeMismatch))
    }
    if i != 5 {
      assert_true(value_error(value.as_string(), @core.ErrorCode::TypeMismatch))
    }
  }
  ignore(expect_ok(values[0].as_unit()))
  assert_eq(expect_ok(values[1].as_bool()), true)
  assert_eq(expect_ok(values[2].as_int()), -2147483648)
  assert_eq(expect_ok(values[3].as_int64()), 9007199254740993L)
  assert_eq(expect_ok(values[4].as_double()), 1.25)
  assert_eq(expect_ok(values[5].as_string()), "你好 😀")
  assert_eq(expect_ok(@core.Value::bool(false).as_bool()), false)
  assert_eq(expect_ok(@core.Value::int(2147483647).as_int()), 2147483647)
}

///|
test "RF-VAL-01 Int64 preserves values beyond Double precision and limits" {
  for
    number in [
      9007199254740992L, 9007199254740993L, -9007199254740993L, 9223372036854775807L,
      -9223372036854775808L,
    ] {
    assert_eq(expect_ok(@core.Value::int64(number).as_int64()), number)
  }
  assert_true(
    expect_ok(@core.Value::int64(9007199254740992L).as_int64()) !=
    expect_ok(@core.Value::int64(9007199254740993L).as_int64()),
  )
}

///|
test "RF-VAL-01 Double preserves NaN infinity and negative zero" {
  let nan = 0.0 / 0.0
  let positive_inf = 1.0 / 0.0
  let negative_inf = -1.0 / 0.0
  assert_true(expect_ok(@core.Value::double(nan).as_double()).is_nan())
  assert_true(
    expect_ok(@core.Value::double(positive_inf).as_double()).is_pos_inf(),
  )
  assert_true(
    expect_ok(@core.Value::double(negative_inf).as_double()).is_neg_inf(),
  )
  let negative_zero = expect_ok(@core.Value::double(-0.0).as_double())
  let positive_zero = expect_ok(@core.Value::double(0.0).as_double())
  assert_eq(negative_zero, 0.0)
  assert_true((1.0 / negative_zero).is_neg_inf())
  assert_true((1.0 / positive_zero).is_pos_inf())
}

///|
test "RF-VAL-01 String exact UTF8 boundary for ASCII and multibyte mixtures" {
  for
    text in [
      "a".repeat(1048576),
      "é".repeat(524288),
      "界".repeat(349525) + "a",
      "😀".repeat(262144),
      // 2 + 3 + 4 = 9 bytes; 116508 * 9 + 4 = 1048576.
      "é界😀".repeat(116508) + "abcd",
    ] {
    assert_eq(expect_ok(expect_ok(@core.Value::string(text)).as_string()), text)
    assert_true(
      value_error(
        @core.Value::string(text + "a"),
        @core.ErrorCode::LimitExceeded,
      ),
    )
  }
  for text in ["", "a", "é", "界", "😀", "aé界😀\u0000"] {
    assert_eq(expect_ok(expect_ok(@core.Value::string(text)).as_string()), text)
  }
}

///|
test "RF-VAL-01 String isolated surrogates count replacement width and retain source" {
  // This standard-library operation intentionally splits a valid pair to build
  // malformed language strings; no object cast or runtime layout is involved.
  let high = "😀".unsafe_substring(start=0, end=1)
  let low = "😀".unsafe_substring(start=1, end=2)
  assert_eq(high.length(), 1)
  assert_eq(low.length(), 1)
  for text in [high, low, high + "a", high + low] {
    assert_eq(expect_ok(expect_ok(@core.Value::string(text)).as_string()), text)
  }
  // Lone high/low cost three bytes, high followed by ASCII costs four,
  // and the reconstructed valid pair costs four rather than six.
  for
    text in [
      high.repeat(349525) + "a",
      low.repeat(349525) + "a",
      (high + "a").repeat(262144),
      (high + low).repeat(262144),
    ] {
    assert_eq(expect_ok(expect_ok(@core.Value::string(text)).as_string()), text)
    assert_true(
      value_error(
        @core.Value::string(text + "a"),
        @core.ErrorCode::LimitExceeded,
      ),
    )
  }
}
