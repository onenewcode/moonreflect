///|
fn key(name : String) -> TypeKey {
  match TypeKey::new("test.identity", name, 1) {
    Ok(key) => key
    Err(_) => abort("invalid test key")
  }
}

///|
fn builtin(tag : BuiltinTag, args : Array[TypeRef]) -> TypeRef {
  match TypeRef::builtin(tag, args) {
    Ok(value) => value
    Err(_) => abort("invalid test builtin")
  }
}

///|
fn named(key : TypeKey, args : Array[TypeRef]) -> TypeRef {
  match TypeRef::named(key, args) {
    Ok(value) => value
    Err(_) => abort("invalid test named")
  }
}

///|
test "key grammar and structural identity" {
  let original = key("Box")
  assert_eq(original.namespace_name(), "test.identity")
  assert_eq(original.name(), "Box")
  assert_eq(original.schema_version(), 1)
  assert_eq(TypeKey::new("test.identity", "Box", 1), Ok(original))
  for
    ns in [
      "", "Test", ".test", "test.", "test..name", "test-name", "test.é", "test.1x",
    ] {
    assert_true(
      TypeKey::new(ns, "Box", 1) is Err(error) && error.code() == InvalidTypeKey,
    )
  }
  for name in ["", "box", "1Box", "Box-Name", "É", "Box.Thing"] {
    assert_true(
      TypeKey::new("test", name, 1) is Err(error) &&
      error.code() == InvalidTypeKey,
    )
  }
  assert_true(
    TypeKey::new("test", "Box", 0) is Err(error) &&
    error.code() == InvalidTypeKey,
  )
  assert_true(
    TypeKey::new("test", "Box", -1) is Err(error) &&
    error.code() == InvalidTypeKey,
  )
  assert_true(TypeKey::new("a0_.b", "B0_x", 2147483647) is Ok(_))
  assert_true(TypeKey::new("other", "Box", 1) != Ok(original))
  assert_true(TypeKey::new("test.identity", "Box", 2) != Ok(original))
}

///|
test "builtins generic identity and array isolation" {
  let int = builtin(Int, [])
  let text = builtin(String, [])
  assert_eq(int.builtin_tag(), Some(Int))
  assert_eq(int.type_key(), None)
  for tag in [BuiltinTag::Unit, Bool, Int, Int64, Double, String] {
    assert_true(TypeRef::builtin(tag, []) is Ok(_))
    assert_true(
      TypeRef::builtin(tag, [int]) is Err(error) && error.code() == InvalidArity,
    )
  }
  for tag in [BuiltinTag::Array, Option] {
    assert_true(
      TypeRef::builtin(tag, []) is Err(error) && error.code() == InvalidArity,
    )
    assert_true(TypeRef::builtin(tag, [int]) is Ok(_))
    assert_true(
      TypeRef::builtin(tag, [int, int]) is Err(error) &&
      error.code() == InvalidArity,
    )
  }
  assert_true(TypeRef::builtin(Result, [int, text]) is Ok(_))
  assert_true(
    TypeRef::builtin(Result, [int]) is Err(error) &&
    error.code() == InvalidArity,
  )
  let args = [int]
  let box = named(key("Box"), args)
  args[0] = text
  assert_true(box.args()[0] == int)
  let returned = box.args()
  returned[0] = text
  assert_true(box.args()[0] == int)
  assert_true(box == named(key("Box"), [builtin(Int, [])]))
  assert_true(box != named(key("Box"), [text]))
  assert_true(
    named(key("Pair"), [int, text]) != named(key("Pair"), [text, int]),
  )
  assert_eq(box.type_key(), Some(key("Box")))
  assert_eq(box.builtin_tag(), None)
  assert_true(int != named(key("Int"), []))
}

///|
test "depth and single node argument budget boundaries" {
  let mut current = builtin(Int, [])
  for expected = 1; expected <= 64; expected = expected + 1 {
    current = builtin(Option, [current])
    assert_eq(current.depth(), expected)
  }
  assert_true(
    TypeRef::builtin(Option, [current]) is Err(error) &&
    error.code() == LimitExceeded,
  )
  let leaf = builtin(Int, [])
  let args = Array::make(10000, leaf)
  let accepted = TypeRef::named(key("Many"), args)
  assert_true(accepted is Ok(_))
  args.push(leaf)
  assert_true(
    TypeRef::named(key("Many"), args) is Err(error) &&
    error.code() == LimitExceeded,
  )
  assert_true(
    TypeRef::builtin(Int, args) is Err(error) && error.code() == InvalidArity,
  )
}

///|
test "canonical equality handles repeated DAG without tree expansion" {
  let mut a = builtin(Int, [])
  let mut b = builtin(Int, [])
  for _ in 0..<64 {
    a = builtin(Result, [a, a])
    b = builtin(Result, [b, b])
  }
  assert_true(a == b)
  assert_eq(a.canonical.length(), 65)
  assert_eq(b.canonical.length(), 65)
  let repeated = named(key("Many"), Array::make(10000, builtin(Int, [])))
  assert_eq(repeated.canonical.length(), 2)
}

///|
test "error paths are detached and matchable" {
  let source = [Field(1), Case(2), Index(3)]
  let error = ReflectError::new(TypeMismatch, source)
  source[0] = Field(99)
  assert_eq(error.code(), TypeMismatch)
  assert_eq(error.path(), [Field(1), Case(2), Index(3)])
  let returned = error.path()
  returned.clear()
  assert_eq(error.path(), [Field(1), Case(2), Index(3)])
}

///|
test "canonical node budget exact boundary" {
  let children : Array[TypeRef] = []
  for i in 0..<9999 {
    children.push(named(key("Leaf\{i}"), []))
  }
  let exact = named(key("Root"), children)
  assert_eq(exact.canonical.length(), 10000)
  children.push(named(key("Leaf9999"), []))
  assert_true(
    TypeRef::named(key("Root"), children) is Err(error) &&
    error.code() == LimitExceeded,
  )
}

///|
test "canonical edge budget exact boundary" {
  let leaf = builtin(Int, [])
  let children : Array[TypeRef] = []
  for i in 0..<9 {
    children.push(named(key("Wide\{i}"), Array::make(10000, leaf)))
  }
  children.push(named(key("WideLast"), Array::make(9990, leaf)))
  let exact = named(key("Root"), children)
  assert_eq(exact.edge_count, 100000)
  children[9] = named(key("WideLast"), Array::make(9991, leaf))
  assert_true(
    TypeRef::named(key("Root"), children) is Err(error) &&
    error.code() == LimitExceeded,
  )
}

///|
test "canonical merge work exact boundary and early rejection" {
  let leaf = builtin(Int, [])
  let wide = named(key("Wide"), Array::make(10000, leaf))
  let args = Array::make(99, wide)
  for _ in 0..<4851 {
    args.push(leaf)
  }
  // 1 + 99 * (1 + 2 + 10000) + 4851 * (1 + 1) = 1000000.
  assert_true(TypeRef::named(key("Exact"), args) is Ok(_))
  // Change one wide argument cost by -1 and add a leaf costing +2.
  args[0] = named(key("SlightlyNarrower"), Array::make(9999, leaf))
  args.push(leaf)
  assert_true(
    TypeRef::named(key("Over"), args) is Err(error) &&
    error.code() == LimitExceeded,
  )
  // This used to allocate a million translated edges before discovering sharing.
  assert_true(
    TypeRef::named(key("Repeated"), Array::make(100, wide)) is Err(error) &&
    error.code() == LimitExceeded,
  )
}

///|
test "canonical equality independent of sharing and construction history" {
  let shared = named(key("Leaf"), [builtin(Int, [])])
  let a = named(key("Root"), [shared, shared, builtin(String, [])])
  let b = named(key("Root"), [
    named(key("Leaf"), [builtin(Int, [])]),
    named(key("Leaf"), [builtin(Int, [])]),
    builtin(String, []),
  ])
  assert_true(a == b)
  assert_true(a != named(key("Root"), [shared, builtin(String, []), shared]))
}

///|
test "canonical hashing matches equality across sharing histories" {
  let leaf = named(key("Leaf"), [builtin(Int, [])])
  let a = named(key("Root"), [leaf, leaf])
  let b = named(key("Root"), [
    named(key("Leaf"), [builtin(Int, [])]),
    named(key("Leaf"), [builtin(Int, [])]),
  ])
  assert_true(a == b)
  assert_eq(Hash::hash(a), Hash::hash(b))
  let index : Map[TypeRef, Int32] = Map([])
  index.set(a, 7)
  assert_eq(index.get(b), Some(7))
  index.set(b, 9)
  assert_eq(index.length(), 1)
  assert_eq(index.get(a), Some(9))
  assert_eq(index.get(named(key("Other"), [leaf, leaf])), None)
}

///|
test "ordered edge translation rejects forward references and holes" {
  let translation : FixedArray[Int32] = [2, 0, 1, -1]
  let source : ReadOnlyArray[Int32] = [2, 0, 1, 2]
  let result = translated_edges(source, 3, translation, 3).unwrap()
  assert_eq(result, [1, 2, 0, 1])
  result[0] = 99
  assert_eq(translation, [2, 0, 1, -1])
  assert_true(translated_edges([-1], 3, translation, 3) is None)
  assert_true(translated_edges([2], 2, translation, 3) is None)
  assert_true(translated_edges([4], 5, translation, 3) is None)
  assert_true(translated_edges([3], 4, translation, 3) is None)
  assert_true(translated_edges([1, 0], 2, translation, 2) is None)
  assert_eq(translated_edges([], 0, [], 0).unwrap().length(), 0)
}

///|
test "normalization preflight records the first rejection and exact work" {
  let leaf = builtin(Int, [])
  let pair = builtin(Result, [leaf, leaf])
  let args : ReadOnlyArray[TypeRef] = [leaf, pair, leaf]
  let profile = FixedArray::make(3, -1)
  assert_true(prepare_arguments(args, profile) is Prepared(2))
  assert_eq(profile, [999995, 999991, 999990])
  let wide = named(key("Wide"), Array::make(10000, leaf))
  let many = ReadOnlyArray::from_array(Array::make(100, wide))
  let charges = FixedArray::make(100, -1)
  assert_true(prepare_arguments(many, charges) is AtLimit(99))
  assert_eq(charges[98], 9701)
  assert_eq(charges[99], -1)
  assert_eq(edges_after_insert(9999, 99999, 1), Some(100000))
  assert_eq(edges_after_insert(10000, 0, 0), None)
  assert_eq(edges_after_insert(9999, 100000, 1), None)
  assert_eq(edges_after_insert(1, 1, 2147483647), None)
}
