///|
test "failed transactions leave all internal builder indexes unchanged" {
  let builder = RegistryBuilder::new()
  let key = @core.TypeKey::new("test.registry", "Root", 1).unwrap()
  let type_ref = @core.TypeRef::named(key, []).unwrap()
  let first = @core.TypeDesc::structure(type_ref, 0, []).unwrap()
  let conflict = @core.TypeDesc::enumeration(type_ref, 0, []).unwrap()
  assert_true(builder.add_batch([first, conflict]) is Err(_))
  assert_eq(builder.registration.roots.length(), 0)
  assert_eq(builder.registration.declarations.length(), 0)
  assert_eq(builder.registration.nodes, 0)
  assert_eq(builder.registration.edges, 0)
  assert_false(builder.frozen)
  assert_true(builder.add_batch([first]) is Ok(_))
  assert_eq(builder.registration.roots.length(), 1)
  assert_eq(builder.registration.declarations.length(), 1)
}

///|
test "freeze failure leaves Open and does not commit synthesized builtins" {
  let builder = RegistryBuilder::with_limits(GraphLimits::new(6, 0).unwrap())
  let key = @core.TypeKey::new("test.registry", "Root", 1).unwrap()
  let type_ref = @core.TypeRef::named(key, []).unwrap()
  let desc = @core.TypeDesc::structure(type_ref, 0, []).unwrap()
  assert_true(builder.add_batch([desc]) is Ok(_))
  assert_true(builder.freeze() is Err(e) && e.code() == @core.LimitExceeded)
  assert_false(builder.frozen)
  assert_eq(builder.registration.roots.length(), 1)
  assert_eq(builder.registration.declarations.length(), 1)
  assert_eq(builder.registration.nodes, 1)
  assert_eq(builder.registration.edges, 0)
  assert_true(builder.add_batch([desc]) is Ok(_))
}

///|
test "memoized comparison traverses shared equal prefixes without expansion" {
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let text = @core.TypeRef::builtin(@core.String, []).unwrap()
  let key = @core.TypeKey::new("test.registry", "Shared", 1).unwrap()
  let mut a = integer
  let mut b = text
  for _ in 0..<30 {
    a = @core.TypeRef::named(key, [a, a]).unwrap()
    b = @core.TypeRef::named(key, [b, b]).unwrap()
  }
  let memo : Map[(@core.TypeRef, @core.TypeRef), Int32] = Map([])
  assert_true(compare_ref(a, b, memo) < 0)
  assert_eq(memo.length(), 31)
  assert_true(compare_ref(a, b, memo) < 0)
  assert_eq(memo.length(), 31)
}

///|
test "ASCII lexicographic order differs from length order" {
  assert_true(compare_ascii("test.registry", "test.z") < 0)
  assert_true(compare_ascii("A10", "A2") < 0)
  assert_true(compare_ascii("A", "A0") < 0)
  assert_eq(compare_ascii("Same", "Same"), 0)
}

///|
test "different declaration kinds reject without panicking" {
  let key = @core.TypeKey::new("test.registry", "Generic", 1).unwrap()
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let text = @core.TypeRef::builtin(@core.String, []).unwrap()
  let a = @core.TypeDesc::structure(
    @core.TypeRef::named(key, [integer]).unwrap(),
    1,
    [],
  ).unwrap()
  let b = @core.TypeDesc::enumeration(
    @core.TypeRef::named(key, [text]).unwrap(),
    1,
    [],
  ).unwrap()
  assert_false(same_skeleton(a, b))
  assert_false(same_skeleton(b, a))
  let builder = RegistryBuilder::new()
  assert_true(builder.add_batch([a]) is Ok(_))
  assert_true(
    builder.add_batch([b]) is Err(e) && e.code() == @core.DescriptorConflict,
  )
  assert_eq(builder.registration.roots.length(), 1)
}

///|
test "structural comparison skips deeply shared equal prefixes" {
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let text = @core.TypeRef::builtin(@core.String, []).unwrap()
  let key = @core.TypeKey::new("test.registry", "Shared", 1).unwrap()
  let mut shared = integer
  for _ in 0..<30 {
    shared = @core.TypeRef::named(key, [shared, shared]).unwrap()
  }
  let a = @core.TypeRef::named(key, [shared, integer]).unwrap()
  let b = @core.TypeRef::named(key, [shared, text]).unwrap()
  let memo : Map[(@core.TypeRef, @core.TypeRef), Int32] = Map([])
  assert_true(compare_ref(a, b, memo) < 0)
  assert_eq(memo.length(), 2)
}
