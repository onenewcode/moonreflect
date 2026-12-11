///|
fn reg_ref(name : String, args : Array[@core.TypeRef]) -> @core.TypeRef {
  expect_ok(
    @core.TypeRef::named(
      expect_ok(@core.TypeKey::new("test.registry", name, 1)),
      args,
    ),
  )
}

///|
fn reg_struct(
  ref_value : @core.TypeRef,
  fields : Array[@core.FieldDesc],
) -> @core.TypeDesc {
  expect_ok(
    @core.TypeDesc::structure(ref_value, ref_value.args().length(), fields),
  )
}

///|
fn reg_field(
  id : Int32,
  name : String,
  ref_value : @core.TypeRef,
) -> @core.FieldDesc {
  expect_ok(@core.FieldDesc::new(id, name, ref_value))
}

///|
fn[T] reg_error(
  result : Result[T, @core.ReflectError],
  code : @core.ErrorCode,
) -> Bool {
  match result {
    Err(error) => error.code() == code && error.path().is_empty()
    Ok(_) => false
  }
}

///|
fn reg_limits(nodes : Int32, edges : Int32) -> @registry.RegistryBuilder {
  @registry.RegistryBuilder::with_limits(
    expect_ok(@registry.GraphLimits::new(nodes, edges)),
  )
}

///|
test "RF-REG-01 empty registry core scalars and absent containers" {
  let builder = @registry.RegistryBuilder::new()
  let registry = expect_ok(builder.freeze())
  let tags = [
    @core.BuiltinTag::Unit,
    @core.BuiltinTag::Bool,
    @core.BuiltinTag::Int,
    @core.BuiltinTag::Int64,
    @core.BuiltinTag::Double,
    @core.BuiltinTag::String,
  ]
  assert_eq(registry.descriptors().length(), 6)
  for i, tag in tags {
    let ref_value = expect_ok(@core.TypeRef::builtin(tag, []))
    assert_true(expect_ok(registry.lookup(ref_value)).type_ref() == ref_value)
    assert_true(registry.descriptors()[i].type_ref() == ref_value)
  }
  let array = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Array, [int_ref()]),
  )
  assert_true(reg_error(registry.lookup(array), @core.ErrorCode::UnknownType))
  assert_true(
    reg_error(
      registry.lookup(reg_ref("Missing", [])),
      @core.ErrorCode::UnknownType,
    ),
  )
}

///|
test "RF-REG-01 add idempotence conflicts and atomic rollback" {
  let a = reg_ref("A", [])
  let b = reg_ref("B", [])
  let empty_a = reg_struct(a, [])
  let field_a = reg_struct(a, [reg_field(1, "value", int_ref())])
  let empty_b = reg_struct(b, [])
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([empty_a, empty_a]))
  expect_ok(builder.add_batch([empty_a]))
  assert_true(
    reg_error(
      builder.add_batch([empty_b, field_a]),
      @core.ErrorCode::DescriptorConflict,
    ),
  )
  let builtin = expect_ok(@core.TypeDesc::builtin(int_ref()))
  assert_true(
    reg_error(
      builder.add_batch([empty_b, builtin]),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 7)
  assert_true(expect_ok(registry.lookup(a)) == empty_a)
  assert_true(reg_error(registry.lookup(b), @core.ErrorCode::UnknownType))
  let fresh = @registry.RegistryBuilder::new()
  assert_true(
    reg_error(
      fresh.add_batch([empty_a, field_a]),
      @core.ErrorCode::DescriptorConflict,
    ),
  )
  assert_eq(expect_ok(fresh.freeze()).descriptors().length(), 6)
}

///|
test "RF-REG-01 frozen state shared aliases and error precedence" {
  let builder = @registry.RegistryBuilder::new()
  let builder_alias = builder
  ignore(expect_ok(builder.freeze()))
  assert_true(
    reg_error(builder_alias.add_batch([]), @core.ErrorCode::RegistryFrozen),
  )
  assert_true(
    reg_error(builder_alias.freeze(), @core.ErrorCode::RegistryFrozen),
  )
  let builtin = expect_ok(@core.TypeDesc::builtin(int_ref()))
  assert_true(
    reg_error(
      builder_alias.add_batch(Array::make(10001, builtin)),
      @core.ErrorCode::RegistryFrozen,
    ),
  )
}

///|
test "RF-REG-01 failed freeze remains open and missing refs can be repaired" {
  let a = reg_ref("A", [])
  let b = reg_ref("B", [])
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([reg_struct(a, [reg_field(1, "next", b)])]))
  assert_true(reg_error(builder.freeze(), @core.ErrorCode::UnresolvedType))
  expect_ok(builder.add_batch([reg_struct(b, [reg_field(1, "back", a)])]))
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 8)
  assert_true(expect_ok(registry.lookup(b)).type_ref() == b)
}

///|
test "RF-REG-01 finite self recursion and builtin closure" {
  let node = reg_ref("Node", [])
  let array = expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Array, [node]))
  let option = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Option, [array]),
  )
  let result = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Result, [option, int_ref()]),
  )
  let builder = @registry.RegistryBuilder::new()
  expect_ok(
    builder.add_batch([reg_struct(node, [reg_field(1, "children", result)])]),
  )
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 10)
  for ref_value in [node, array, option, result] {
    assert_true(expect_ok(registry.lookup(ref_value)).type_ref() == ref_value)
  }
}

///|
test "RF-ID-01 generic args are public graph edges" {
  let secret = reg_ref("Secret", [])
  let box = reg_ref("Box", [secret])
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([reg_struct(box, [])]))
  assert_true(reg_error(builder.freeze(), @core.ErrorCode::UnresolvedType))
  expect_ok(builder.add_batch([reg_struct(secret, [])]))
  assert_eq(expect_ok(builder.freeze()).descriptors().length(), 8)
}

///|
test "RF-ID-01 referenced wrong arity differs from missing instance" {
  let one = reg_ref("Box", [int_ref()])
  let wrong = reg_ref("Box", [])
  let missing = reg_ref("Box", [
    expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::String, [])),
  ])
  for
    (target, code) in [
      (wrong, @core.ErrorCode::InvalidArity),
      (missing, @core.ErrorCode::UnresolvedType),
    ] {
    let builder = @registry.RegistryBuilder::new()
    expect_ok(
      builder.add_batch([
        reg_struct(one, []),
        reg_struct(reg_ref("Root", []), [reg_field(1, "box", target)]),
      ]),
    )
    assert_true(reg_error(builder.freeze(), code))
  }
}

///|
test "RF-ID-01 declaration arity and struct skeleton consistency across instances" {
  let int_box = reg_ref("Box", [int_ref()])
  let string_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::String, []),
  )
  let string_box = reg_ref("Box", [string_ref])
  let builder = @registry.RegistryBuilder::new()
  expect_ok(
    builder.add_batch([reg_struct(int_box, [reg_field(1, "value", int_ref())])]),
  )
  let unrelated = reg_struct(reg_ref("Unrelated", []), [])
  for
    bad in [
      reg_struct(string_box, []),
      reg_struct(string_box, [reg_field(2, "value", string_ref)]),
      reg_struct(string_box, [reg_field(1, "other", string_ref)]),
      expect_ok(@core.TypeDesc::enumeration(string_box, 1, [])),
    ] {
    assert_true(
      reg_error(
        builder.add_batch([unrelated, bad]),
        @core.ErrorCode::DescriptorConflict,
      ),
    )
  }
  assert_true(
    reg_error(
      builder.add_batch([reg_struct(reg_ref("Box", []), [])]),
      @core.ErrorCode::InvalidArity,
    ),
  )
  expect_ok(
    builder.add_batch([
      reg_struct(string_box, [reg_field(1, "value", string_ref)]),
    ]),
  )
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 8)
  assert_true(
    reg_error(
      registry.lookup(unrelated.type_ref()),
      @core.ErrorCode::UnknownType,
    ),
  )
}

///|
test "RF-ID-01 enum skeleton payload distinctions and case local ids" {
  let a = reg_ref("Event", [int_ref()])
  let b = reg_ref("Event", [
    expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::String, [])),
  ])
  let unit = @core.CasePayload::unit()
  let named = expect_ok(@core.CasePayload::named([]))
  let tuple1 = expect_ok(@core.CasePayload::tuple([int_ref()]))
  let tuple2 = expect_ok(@core.CasePayload::tuple([int_ref(), int_ref()]))
  let base = expect_ok(
    @core.TypeDesc::enumeration(a, 1, [
      metadata_case(1, "A", unit),
      metadata_case(2, "B", tuple1),
    ]),
  )
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([base]))
  for
    cases in [
      [metadata_case(1, "A", named), metadata_case(2, "B", tuple1)],
      [metadata_case(1, "A", unit), metadata_case(2, "B", tuple2)],
      [metadata_case(2, "B", tuple1), metadata_case(1, "A", unit)],
      [metadata_case(3, "A", unit), metadata_case(2, "B", tuple1)],
      [metadata_case(1, "Other", unit), metadata_case(2, "B", tuple1)],
    ] {
    assert_true(
      reg_error(
        builder.add_batch([expect_ok(@core.TypeDesc::enumeration(b, 1, cases))]),
        @core.ErrorCode::DescriptorConflict,
      ),
    )
  }
  expect_ok(
    builder.add_batch([
      expect_ok(
        @core.TypeDesc::enumeration(b, 1, [
          metadata_case(1, "A", unit),
          metadata_case(2, "B", tuple1),
        ]),
      ),
    ]),
  )
  ignore(expect_ok(builder.freeze()))
}

///|
test "RF-META-01 input and registry arrays remain isolated" {
  let root = reg_ref("Root", [])
  let original = reg_struct(root, [reg_field(1, "value", int_ref())])
  let input = [original]
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch(input))
  input.clear()
  let registry = expect_ok(builder.freeze())
  let returned = registry.descriptors()
  returned.clear()
  expect_ok(expect_ok(registry.lookup(root)).fields()).clear()
  assert_eq(registry.descriptors().length(), 7)
  assert_true(expect_ok(registry.lookup(root)) == original)
}

///|
test "RF-REG-01 strict budget validation and mandatory six scalars" {
  for (nodes, edges) in [(-1, 0), (0, -1), (10001, 0), (0, 100001)] {
    assert_true(
      reg_error(
        @registry.GraphLimits::new(nodes, edges),
        @core.ErrorCode::LimitExceeded,
      ),
    )
  }
  for nodes = 0; nodes < 6; nodes = nodes + 1 {
    let builder = reg_limits(nodes, 0)
    assert_true(reg_error(builder.freeze(), @core.ErrorCode::LimitExceeded))
    assert_true(reg_error(builder.freeze(), @core.ErrorCode::LimitExceeded))
    expect_ok(builder.add_batch([]))
  }
  assert_eq(expect_ok(reg_limits(6, 0).freeze()).descriptors().length(), 6)
}

///|
test "RF-REG-01 direct edge budgets duplicate references counted and rollback" {
  let a = reg_ref("A", [])
  let b = reg_ref("B", [])
  let wide = reg_struct(a, [
    reg_field(1, "a", int_ref()),
    reg_field(2, "b", int_ref()),
  ])
  let builder = reg_limits(8, 2)
  expect_ok(builder.add_batch([wide, wide]))
  assert_true(
    reg_error(
      builder.add_batch([reg_struct(b, [reg_field(1, "a", int_ref())])]),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_eq(expect_ok(builder.freeze()).descriptors().length(), 7)
  let small = reg_limits(8, 1)
  assert_true(
    reg_error(small.add_batch([wide]), @core.ErrorCode::LimitExceeded),
  )
  assert_eq(expect_ok(small.freeze()).descriptors().length(), 6)
}

///|
test "RF-REG-01 synthesized nodes and edges count at freeze" {
  let root = reg_ref("Root", [])
  let array = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Array, [int_ref()]),
  )
  let desc = reg_struct(root, [reg_field(1, "items", array)])
  let exact = reg_limits(8, 2)
  expect_ok(exact.add_batch([desc]))
  assert_eq(expect_ok(exact.freeze()).descriptors().length(), 8)
  for builder in [reg_limits(7, 2), reg_limits(8, 1)] {
    expect_ok(builder.add_batch([desc]))
    assert_true(reg_error(builder.freeze(), @core.ErrorCode::LimitExceeded))
    expect_ok(builder.add_batch([]))
  }
}

///|
test "RF-REG-01 enum payload and type args edges have exact budgets" {
  let ref_value = reg_ref("Event", [int_ref()])
  let payload = expect_ok(
    @core.CasePayload::named([reg_field(1, "x", int_ref())]),
  )
  let desc = expect_ok(
    @core.TypeDesc::enumeration(ref_value, 1, [
      metadata_case(1, "Unit", @core.CasePayload::unit()),
      metadata_case(
        2,
        "Tuple",
        expect_ok(@core.CasePayload::tuple([int_ref(), int_ref()])),
      ),
      metadata_case(3, "Named", payload),
    ]),
  )
  let exact = reg_limits(7, 4)
  expect_ok(exact.add_batch([desc]))
  assert_eq(expect_ok(exact.freeze()).descriptors().length(), 7)
  assert_true(
    reg_error(
      reg_limits(7, 3).add_batch([desc]),
      @core.ErrorCode::LimitExceeded,
    ),
  )
}

///|
test "RF-REG-01 batch length cap precedence and rollback" {
  let desc = reg_struct(reg_ref("A", []), [])
  let builder = @registry.RegistryBuilder::new()
  assert_true(
    reg_error(
      builder.add_batch(Array::make(10001, desc)),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  expect_ok(builder.add_batch(Array::make(10000, desc)))
  assert_eq(expect_ok(builder.freeze()).descriptors().length(), 7)
}

///|
test "RF-REG-01 default node budget exact10000 plus one fails without freezing" {
  let roots : Array[@core.TypeDesc] = []
  for i = 0; i < 9994; i = i + 1 {
    roots.push(reg_struct(reg_ref("N\{i}", []), []))
  }
  let exact = @registry.RegistryBuilder::new()
  expect_ok(exact.add_batch(roots))
  assert_eq(expect_ok(exact.freeze()).descriptors().length(), 10000)
  let over = @registry.RegistryBuilder::new()
  roots.push(reg_struct(reg_ref("Extra", []), []))
  expect_ok(over.add_batch(roots))
  assert_true(reg_error(over.freeze(), @core.ErrorCode::LimitExceeded))
  expect_ok(over.add_batch([]))
}

///|
test "RF-REG-01 default edge budget exact100000 plus one rejected atomically" {
  let fields : Array[@core.FieldDesc] = []
  for i = 1; i <= 10000; i = i + 1 {
    fields.push(reg_field(i, "field\{i}", int_ref()))
  }
  let roots : Array[@core.TypeDesc] = []
  for i = 0; i < 10; i = i + 1 {
    roots.push(reg_struct(reg_ref("Wide\{i}", []), fields))
  }
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch(roots))
  let extra = reg_ref("Extra", [])
  assert_true(
    reg_error(
      builder.add_batch([reg_struct(extra, [reg_field(1, "value", int_ref())])]),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 16)
  assert_true(reg_error(registry.lookup(extra), @core.ErrorCode::UnknownType))
}

///|
test "RF-REG-01 normalized ordering independent of insertion with numeric versions and args" {
  let a2 = expect_ok(
    @core.TypeRef::named(expect_ok(@core.TypeKey::new("test.a", "A", 2)), []),
  )
  let a10 = expect_ok(
    @core.TypeRef::named(expect_ok(@core.TypeKey::new("test.a", "A", 10)), []),
  )
  let z = expect_ok(
    @core.TypeRef::named(expect_ok(@core.TypeKey::new("test.z", "A", 1)), []),
  )
  let box_int = reg_ref("Box", [int_ref()])
  let string_ref = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::String, []),
  )
  let box_string = reg_ref("Box", [string_ref])
  let expected = [a2, a10, box_int, box_string, z]
  let forward = @registry.RegistryBuilder::new()
  let reverse = @registry.RegistryBuilder::new()
  expect_ok(forward.add_batch(expected.map(fn(r) { reg_struct(r, []) })))
  expect_ok(
    reverse.add_batch([
      reg_struct(z, []),
      reg_struct(box_string, []),
      reg_struct(box_int, []),
      reg_struct(a10, []),
      reg_struct(a2, []),
    ]),
  )
  let first = expect_ok(forward.freeze()).descriptors()
  let second = expect_ok(reverse.freeze()).descriptors()
  assert_true(first == second)
  for i, ref_value in expected {
    let actual = first[i + 6].type_ref()
    assert_eq(actual.type_key(), ref_value.type_key())
    assert_true(actual == ref_value)
  }
}

///|
test "RF-REG-01 deeply shared TypeRef DAG comparison does not unfold exponentially" {
  let mut left = expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Bool, []))
  let mut right = int_ref()
  for i = 0; i < 40; i = i + 1 {
    left = expect_ok(
      @core.TypeRef::builtin(@core.BuiltinTag::Result, [left, left]),
    )
    right = expect_ok(
      @core.TypeRef::builtin(@core.BuiltinTag::Result, [right, right]),
    )
  }
  let box_left = reg_ref("Box", [left])
  let box_right = reg_ref("Box", [right])
  let builder = @registry.RegistryBuilder::new()
  expect_ok(
    builder.add_batch([reg_struct(box_right, []), reg_struct(box_left, [])]),
  )
  let descriptors = expect_ok(builder.freeze()).descriptors()
  assert_eq(descriptors.length(), 88)
  assert_true(descriptors[86].type_ref() == box_left)
  assert_true(descriptors[87].type_ref() == box_right)
}

///|
test "RF-REG-01 errors follow input order rather than validation phases" {
  let a = reg_ref("A", [])
  let original = reg_struct(a, [])
  let conflict = reg_struct(a, [reg_field(1, "value", int_ref())])
  let builtin = expect_ok(@core.TypeDesc::builtin(int_ref()))
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([original]))
  assert_true(
    reg_error(
      builder.add_batch([conflict, builtin]),
      @core.ErrorCode::DescriptorConflict,
    ),
  )
  assert_true(
    reg_error(
      builder.add_batch([builtin, conflict]),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  let limited = reg_limits(6, 0)
  assert_true(
    reg_error(
      limited.add_batch([conflict, builtin]),
      @core.ErrorCode::LimitExceeded,
    ),
  )
  assert_true(
    reg_error(
      limited.add_batch([builtin, conflict]),
      @core.ErrorCode::InvalidDescriptor,
    ),
  )
  assert_eq(expect_ok(limited.freeze()).descriptors().length(), 6)
}

///|
test "RF-ID-01 struct and enum named payload ordered field skeletons" {
  let a = reg_ref("Record", [int_ref()])
  let b = reg_ref("Record", [
    expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::String, [])),
  ])
  let first = reg_field(1, "first", int_ref())
  let second = reg_field(2, "second", int_ref())
  let fields = [first, second]
  let variants = [
    [second, first],
    [reg_field(3, "first", int_ref()), second],
    [reg_field(1, "renamed", int_ref()), second],
    [first],
  ]
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([reg_struct(a, fields)]))
  for bad in variants {
    assert_true(
      reg_error(
        builder.add_batch([reg_struct(b, bad)]),
        @core.ErrorCode::DescriptorConflict,
      ),
    )
  }
  let enum_builder = @registry.RegistryBuilder::new()
  let enum_a = expect_ok(
    @core.TypeDesc::enumeration(a, 1, [
      metadata_case(1, "Named", expect_ok(@core.CasePayload::named(fields))),
    ]),
  )
  expect_ok(enum_builder.add_batch([enum_a]))
  for bad in variants {
    let desc = expect_ok(
      @core.TypeDesc::enumeration(b, 1, [
        metadata_case(1, "Named", expect_ok(@core.CasePayload::named(bad))),
      ]),
    )
    assert_true(
      reg_error(
        enum_builder.add_batch([desc]),
        @core.ErrorCode::DescriptorConflict,
      ),
    )
  }
  ignore(expect_ok(builder.freeze()))
  ignore(expect_ok(enum_builder.freeze()))
}
