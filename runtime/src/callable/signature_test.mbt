///|
fn[T] setup_error(
  result : Result[T, @callable.CallError],
  expected : @callable.CallCode,
  position : Int32?,
) -> Unit raise {
  guard result is Err(error) else { fail("accepted invalid setup") }
  assert_eq(error.code(), expected)
  assert_eq(error.argument_index(), position)
  assert_eq(error.stage(), @callable.Registration)
  assert_eq(error.execution(), @callable.NotStarted)
  error.path().push(@core.Index(1))
  assert_true(error.path().is_empty())
}

///|
test "callable identity validates tokens and compares all components" {
  let key = @callable.CallableKey::new("shop.v2_api", "reserve_1", 2).unwrap()
  let equal = @callable.CallableKey::new("shop.v2_api", "reserve_1", 2).unwrap()
  assert_true(key == equal)
  assert_eq(Hash::hash(key), Hash::hash(equal))
  assert_eq(key.namespace_name(), "shop.v2_api")
  assert_eq(key.name(), "reserve_1")
  assert_eq(key.version(), 2)
  for
    (namespace_name, name, version) in [
      ("shop", "reserve_1", 2),
      ("shop.v2_api", "reserve", 2),
      ("shop.v2_api", "reserve_1", 1),
    ] {
    assert_true(
      key != @callable.CallableKey::new(namespace_name, name, version).unwrap(),
    )
  }
  for
    (namespace_name, name, version) in [
      ("", "read", 1),
      ("shop.", "read", 1),
      ("bad..name", "read", 1),
      ("A", "read", 1),
      ("x", "read", 0),
      ("x", "read", -1),
    ] {
    setup_error(
      @callable.CallableKey::new(namespace_name, name, version),
      InvalidCallable,
      None,
    )
  }
  let unit = @core.TypeRef::builtin(@core.Unit, []).unwrap()
  for token in ["", "a.b", "0start", "_start", "isUpper", "ä", "x-"] {
    setup_error(
      @callable.CallableKey::new("shop", token, 1),
      InvalidCallable,
      None,
    )
    setup_error(@callable.Parameter::new(1, token, unit), InvalidCallable, None)
  }
  setup_error(@callable.Parameter::new(0, "x", unit), InvalidCallable, None)
  setup_error(@callable.Parameter::new(-1, "x", unit), InvalidCallable, None)
}

///|
test "caller cannot change signature order, parameter IDs or exposed types" {
  let key = @callable.CallableKey::new("shop", "reserve", 1).unwrap()
  let result = @core.TypeRef::builtin(@core.Bool, []).unwrap()
  let problem = @core.TypeRef::builtin(@core.String, []).unwrap()
  let receiver = @core.TypeRef::named(
    @core.TypeKey::new("shop", "Store", 1).unwrap(),
    [],
  ).unwrap()
  let item = @callable.Parameter::new(10, "item", problem).unwrap()
  let flag = @callable.Parameter::new(1, "flag", result).unwrap()
  let inputs = [item, flag]
  let desc = @callable.CallableDesc::new(
    key,
    inputs,
    result,
    problem,
    Some(receiver),
  ).unwrap()
  inputs.clear()
  desc.parameters().clear()
  assert_true(desc.key() == key && desc.is_synchronous())
  assert_true(desc.result_type() == result && desc.business_type() == problem)
  assert_true(desc.receiver_type() == Some(receiver))
  let params = desc.parameters()
  assert_eq(params.length(), 2)
  assert_eq(params[0].id(), 10)
  assert_eq(params[0].name(), "item")
  assert_true(params[0].type_ref() == problem)
  assert_eq(params[1].id(), 1)
  for
    repeated in [
      @callable.Parameter::new(10, "new", result).unwrap(),
      @callable.Parameter::new(20, "flag", result).unwrap(),
    ] {
    setup_error(
      @callable.CallableDesc::new(
        key,
        [item, flag, repeated],
        result,
        problem,
        None,
      ),
      InvalidCallable,
      Some(2),
    )
  }
  let full = Array::makei(256, i => {
    @callable.Parameter::new(i + 1, "p\{i}", result).unwrap()
  })
  let large = @callable.CallableDesc::new(key, full, result, problem, None).unwrap()
  assert_eq(large.parameters().length(), 256)
  assert_true(large.receiver_type() is None)
  full.push(item)
  setup_error(
    @callable.CallableDesc::new(key, full, result, problem, None),
    LimitExceeded,
    None,
  )
}

///|
test "limits include both edges and cancellation is monotone across aliases" {
  let limits = @callable.CallLimits::default()
  assert_eq(limits.max_arguments(), 256)
  let defaults = limits.snapshot_limits()
  assert_eq(defaults.max_depth(), 64)
  assert_eq(defaults.max_nodes(), 100000)
  assert_eq(defaults.max_children(), 10000)
  assert_eq(defaults.max_text_bytes(), 1048576)
  let tight = @access.SnapshotLimits::new(0, 2, 0, 4).unwrap()
  for maximum in [0, 256] {
    let custom = @callable.CallLimits::new(maximum, tight).unwrap()
    assert_eq(custom.max_arguments(), maximum)
    assert_eq(custom.snapshot_limits().max_nodes(), 2)
    assert_eq(custom.snapshot_limits().max_text_bytes(), 4)
  }
  for invalid in [-1, 257] {
    setup_error(@callable.CallLimits::new(invalid, tight), LimitExceeded, None)
  }
  let token = @callable.CancelToken::new()
  let other = token
  assert_false(other.is_cancelled())
  token.cancel()
  other.cancel()
  assert_true(other.is_cancelled() && token.is_cancelled())
  assert_false(@callable.CancelToken::new().is_cancelled())
}

///|
test "diagnostic categories, phases and entry receipts compare distinctly" {
  let codes : Array[@callable.CallCode] = [
    InvalidCallable,
    CallableConflict,
    RegistryFrozen,
    UnknownType,
    CallableUnavailable,
    ArgumentCountMismatch,
    KindMismatch,
    TypeMismatch,
    UnknownField,
    UnknownCase,
    IndexOutOfBounds,
    ProjectionUnavailable,
    UnsupportedType,
    InvalidAdapter,
    LimitExceeded,
    CallInProgress,
    Cancelled,
  ]
  for i, code in codes {
    for j, other in codes {
      assert_eq(code == other, i == j)
      assert_eq(@debug.to_string(code) == @debug.to_string(other), i == j)
    }
  }
  let stages : Array[@callable.CallStage] = [
    Registration,
    Resolve,
    Arguments,
    Receiver,
    Execute,
    Return,
    BusinessProjection,
  ]
  for i, stage in stages {
    for j, other in stages {
      assert_eq(stage == other, i == j)
      assert_eq(@debug.to_string(stage) == @debug.to_string(other), i == j)
    }
  }
  assert_true(@callable.NotStarted != @callable.Entered)
  assert_eq(@debug.to_string(@callable.Entered), "Entered")
  guard @callable.CallableKey::new("secret_sentinel", "?", 1) is Err(error) else {
    fail("invalid key")
  }
  let diagnostic = @debug.to_string(error)
  assert_true(diagnostic.contains("Registration"))
  assert_true(diagnostic.contains("InvalidCallable"))
  assert_true(diagnostic.contains("NotStarted"))
  assert_false(diagnostic.contains("secret_sentinel"))
}
