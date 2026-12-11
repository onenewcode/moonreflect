///|
fn[T] expect_ok(result : Result[T, @core.ReflectError]) -> T {
  match result {
    Ok(value) => value
    Err(_) => abort("expected successful public identity construction")
  }
}

///|
fn int_ref() -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Int, []))
}

///|
test "RF-ID-01/nominal-key ASCII tokens and structured equality" {
  let key = expect_ok(@core.TypeKey::new("example.model", "Box", 1))
  assert_eq(key.namespace_name(), "example.model")
  assert_eq(key.name(), "Box")
  assert_eq(key.schema_version(), 1)
  assert_true(key == expect_ok(@core.TypeKey::new("example.model", "Box", 1)))
  assert_true(key != expect_ok(@core.TypeKey::new("other.model", "Box", 1)))
  assert_true(key != expect_ok(@core.TypeKey::new("example.model", "Box", 2)))
  assert_true(key != expect_ok(@core.TypeKey::new("example.model", "Other", 1)))
  for namespace_name in ["", ".a", "a.", "a..b", "A", "a-b", "a.1b", "é"] {
    assert_true(
      match @core.TypeKey::new(namespace_name, "Box", 1) {
        Err(error) =>
          error.code() == @core.ErrorCode::InvalidTypeKey &&
          error.path().is_empty()
        _ => false
      },
    )
  }
  for name in ["", "box", "1Box", "Box-", "Böx"] {
    assert_true(
      match @core.TypeKey::new("example", name, 1) {
        Err(error) =>
          error.code() == @core.ErrorCode::InvalidTypeKey &&
          error.path().is_empty()
        _ => false
      },
    )
  }
  for version in [0, -1] {
    assert_true(
      match @core.TypeKey::new("example", "Box", version) {
        Err(error) =>
          error.code() == @core.ErrorCode::InvalidTypeKey &&
          error.path().is_empty()
        _ => false
      },
    )
  }
  ignore(expect_ok(@core.TypeKey::new("a_1.b2", "Box_2", 2147483647)))
}

///|
test "RF-ID-01/builtin-arity every tag and disjoint Named identity" {
  let scalar_tags = [
    @core.BuiltinTag::Unit,
    @core.BuiltinTag::Bool,
    @core.BuiltinTag::Int,
    @core.BuiltinTag::Int64,
    @core.BuiltinTag::Double,
    @core.BuiltinTag::String,
  ]
  for tag in scalar_tags {
    let scalar = expect_ok(@core.TypeRef::builtin(tag, []))
    assert_true(scalar.builtin_tag() == Some(tag))
    assert_true(scalar.type_key() == None)
    assert_eq(scalar.args().length(), 0)
    assert_true(
      match @core.TypeRef::builtin(tag, [int_ref()]) {
        Err(error) =>
          error.code() == @core.ErrorCode::InvalidArity &&
          error.path().is_empty()
        _ => false
      },
    )
  }
  for tag in [@core.BuiltinTag::Array, @core.BuiltinTag::Option] {
    ignore(expect_ok(@core.TypeRef::builtin(tag, [int_ref()])))
    for args in [[], [int_ref(), int_ref()]] {
      assert_true(
        match @core.TypeRef::builtin(tag, args) {
          Err(error) =>
            error.code() == @core.ErrorCode::InvalidArity &&
            error.path().is_empty()
          _ => false
        },
      )
    }
  }
  ignore(
    expect_ok(
      @core.TypeRef::builtin(@core.BuiltinTag::Result, [int_ref(), int_ref()]),
    ),
  )
  for args in [[], [int_ref()], [int_ref(), int_ref(), int_ref()]] {
    assert_true(
      match @core.TypeRef::builtin(@core.BuiltinTag::Result, args) {
        Err(error) =>
          error.code() == @core.ErrorCode::InvalidArity &&
          error.path().is_empty()
        _ => false
      },
    )
  }
  let named = expect_ok(
    @core.TypeRef::named(expect_ok(@core.TypeKey::new("builtin", "Int", 1)), []),
  )
  assert_true(named != int_ref())
  assert_true(named.builtin_tag() == None)
  assert_true(named.type_key() != None)
}

///|
test "RF-ID-01/generic-order and identity-alias-isolation" {
  let key = expect_ok(@core.TypeKey::new("example.model", "Box", 1))
  let string = expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::String, []))
  let args = [int_ref(), string]
  let original = expect_ok(@core.TypeRef::named(key, args))
  let same = expect_ok(@core.TypeRef::named(key, [int_ref(), string]))
  let reversed = expect_ok(@core.TypeRef::named(key, [string, int_ref()]))
  assert_true(original == same)
  assert_true(original != reversed)
  args[0] = string
  args.push(string)
  assert_true(original == same)
  let returned = original.args()
  returned[1] = int_ref()
  returned.clear()
  assert_true(original == same)
  assert_eq(original.args().length(), 2)
  let box_int = expect_ok(@core.TypeRef::named(key, [int_ref()]))
  let box_string = expect_ok(@core.TypeRef::named(key, [string]))
  assert_true(box_int != box_string)
  assert_true(box_int.type_key() == Some(key))
  assert_true(box_int.builtin_tag() == None)
}

///|
test "RF-ID-01/Named identity includes namespace name and schema version" {
  let keys = [
    expect_ok(@core.TypeKey::new("example.model", "Box", 1)),
    expect_ok(@core.TypeKey::new("other.model", "Box", 1)),
    expect_ok(@core.TypeKey::new("example.model", "Other", 1)),
    expect_ok(@core.TypeKey::new("example.model", "Box", 2)),
  ]
  let refs = keys.map(fn(key) {
    expect_ok(@core.TypeRef::named(key, [int_ref()]))
  })
  let identities : Map[@core.TypeRef, Int32] = Map([])
  for index, ref_value in refs {
    assert_true(ref_value.type_key() == Some(keys[index]))
    assert_true(ref_value.builtin_tag() == None)
    assert_true(ref_value.args() == [int_ref()])
    for other_index, other in refs {
      assert_eq(ref_value == other, index == other_index)
    }
    identities.set(ref_value, index)
  }
  assert_eq(identities.length(), 4)
  for index, key in keys {
    let reconstructed = expect_ok(
      @core.TypeRef::named(
        expect_ok(
          @core.TypeKey::new(
            key.namespace_name(),
            key.name(),
            key.schema_version(),
          ),
        ),
        [int_ref()],
      ),
    )
    assert_true(reconstructed == refs[index])
    assert_eq(identities.get(reconstructed), Some(index))
  }
}

///|
test "RF-ID-01/depth-boundary exact64 and rejected65" {
  let mut current = int_ref()
  assert_eq(current.depth(), 0)
  for depth = 1; depth <= 64; depth = depth + 1 {
    current = expect_ok(
      @core.TypeRef::builtin(@core.BuiltinTag::Option, [current]),
    )
    assert_eq(current.depth(), depth)
  }
  assert_true(
    match @core.TypeRef::builtin(@core.BuiltinTag::Option, [current]) {
      Err(error) =>
        error.code() == @core.ErrorCode::LimitExceeded &&
        error.path().is_empty()
      _ => false
    },
  )
  let key = expect_ok(@core.TypeKey::new("example", "Deep", 1))
  assert_true(
    match @core.TypeRef::named(key, [current]) {
      Err(error) =>
        error.code() == @core.ErrorCode::LimitExceeded &&
        error.path().is_empty()
      _ => false
    },
  )
}

///|
test "RF-ID-01/named-args-boundary exact10000 and rejected10001" {
  let key = expect_ok(@core.TypeKey::new("example", "Wide", 1))
  let args : Array[@core.TypeRef] = []
  for index = 0; index < 10000; index = index + 1 {
    args.push(int_ref())
  }
  let accepted = expect_ok(@core.TypeRef::named(key, args))
  assert_eq(accepted.args().length(), 10000)
  args.push(int_ref())
  assert_true(
    match @core.TypeRef::named(key, args) {
      Err(error) =>
        error.code() == @core.ErrorCode::LimitExceeded &&
        error.path().is_empty()
      _ => false
    },
  )
  assert_eq(accepted.args().length(), 10000)
}

///|
test "RF-ERR-01/error-path-isolation and pattern matching" {
  let path = [
    @core.PathSegment::Field(7),
    @core.PathSegment::Case(3),
    @core.PathSegment::Index(2),
  ]
  let error = @core.ReflectError::new(@core.ErrorCode::TypeMismatch, path)
  path[0] = @core.PathSegment::Index(9)
  path.clear()
  assert_true(
    match error.code() {
      @core.ErrorCode::TypeMismatch => true
      _ => false
    },
  )
  let returned = error.path()
  assert_eq(returned.length(), 3)
  assert_true(
    match returned[0] {
      @core.PathSegment::Field(7) => true
      _ => false
    },
  )
  assert_true(
    match returned[1] {
      @core.PathSegment::Case(3) => true
      _ => false
    },
  )
  assert_true(
    match returned[2] {
      @core.PathSegment::Index(2) => true
      _ => false
    },
  )
  returned.clear()
  assert_eq(error.path().length(), 3)
}

///|
test "RF-ID-01/shared-wide-DAG rejected before repeated normalization" {
  let child_key = expect_ok(@core.TypeKey::new("example", "WideChild", 1))
  let parent_key = expect_ok(@core.TypeKey::new("example", "Repeated", 1))
  let child = expect_ok(
    @core.TypeRef::named(child_key, Array::make(10000, int_ref())),
  )
  // child has two canonical nodes and 10000 parameter edges. Repeating it
  // 100 times exceeds work 1 + 100 + 100 * (2 + 10000) = 1000301.
  assert_true(
    match @core.TypeRef::named(parent_key, Array::make(100, child)) {
      Err(error) =>
        error.code() == @core.ErrorCode::LimitExceeded &&
        error.path().is_empty()
      _ => false
    },
  )
  assert_eq(child.args().length(), 10000)
}
