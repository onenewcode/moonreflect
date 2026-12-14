///|
test "RF-REG-01 builtin roots synthesize the least closure and detach input arrays" {
  let leaf = reg_ref("Leaf", [])
  let child = expect_ok(@core.TypeRef::builtin(@core.Option, [leaf]))
  let rows = expect_ok(@core.TypeRef::builtin(@core.Array, [child]))
  let either = expect_ok(@core.TypeRef::builtin(@core.Result, [child, child]))
  let unrelated = expect_ok(@core.TypeRef::builtin(@core.Array, [int_ref()]))
  let record = reg_struct(reg_ref("Record", []), [reg_field(1, "rows", rows)])
  let descriptors = [record]
  let roots = [either, rows, int_ref(), either]
  let builder = reg_limits(11, 5)
  expect_ok(builder.add_batch_with_roots(descriptors, roots))
  descriptors[0] = reg_struct(leaf, [])
  roots[0] = unrelated
  roots.clear()
  assert_true(reg_error(builder.freeze(), @core.UnresolvedType))
  let retry = builder
  expect_ok(retry.add_batch([reg_struct(leaf, [])]))
  expect_ok(retry.add_batch_with_roots([record], [rows, either]))
  let registry = expect_ok(builder.freeze())
  let ordered = registry.descriptors()
  assert_eq(ordered.length(), 11)
  for offset, identity in [rows, child, either, leaf, record.type_ref()] {
    let desc = expect_ok(registry.lookup(identity))
    assert_true(desc.type_ref() == identity)
    assert_true(desc == ordered[offset + 6])
  }
  assert_true(reg_error(registry.lookup(unrelated), @core.UnknownType))
  let reversed = reg_limits(11, 5)
  expect_ok(
    reversed.add_batch_with_roots([reg_struct(leaf, []), record], [rows, either]),
  )
  assert_true(expect_ok(reversed.freeze()).descriptors() == ordered)
  for limits in [(10, 5), (11, 4)] {
    let limited = reg_limits(limits.0, limits.1)
    expect_ok(
      limited.add_batch_with_roots([record, reg_struct(leaf, [])], [
        either, rows,
      ]),
    )
    assert_true(reg_error(limited.freeze(), @core.LimitExceeded))
    expect_ok(limited.add_batch_with_roots([], [rows]))
  }
}

///|
test "RF-REG-01 builtin root arguments require full Named instantiation" {
  let exact = reg_ref("Box", [int_ref()])
  let tag = expect_ok(@core.TypeRef::builtin(@core.String, []))
  let other = reg_ref("Box", [tag])
  let root = expect_ok(@core.TypeRef::builtin(@core.Array, [exact]))
  let wrong = @registry.RegistryBuilder::new()
  expect_ok(
    wrong.add_batch_with_roots([reg_struct(reg_ref("Box", []), [])], [root]),
  )
  assert_true(reg_error(wrong.freeze(), @core.InvalidArity))
  let builder = reg_limits(9, 3)
  expect_ok(builder.add_batch_with_roots([reg_struct(other, [])], [root]))
  assert_true(reg_error(builder.freeze(), @core.UnresolvedType))
  expect_ok(builder.add_batch([reg_struct(exact, [])]))
  let registry = expect_ok(builder.freeze())
  assert_true(expect_ok(registry.lookup(exact)).type_ref() == exact)
  assert_true(expect_ok(registry.lookup(root)).type_ref() == root)
}

///|
test "RF-REG-01 mixed transactions rollback both inputs and retain prior roots" {
  let int_type = int_ref()
  let rows = expect_ok(@core.TypeRef::builtin(@core.Array, [int_type]))
  let optional = expect_ok(@core.TypeRef::builtin(@core.Option, [int_type]))
  let pair = expect_ok(
    @core.TypeRef::builtin(@core.Result, [int_type, int_type]),
  )
  let stable = reg_struct(reg_ref("Stable", []), [])
  let extra = reg_struct(reg_ref("Extra", []), [])
  let builder = reg_limits(9, 2)
  expect_ok(builder.add_batch_with_roots([stable], [rows]))
  let conflict = reg_struct(stable.type_ref(), [reg_field(1, "id", int_type)])
  assert_true(
    reg_error(
      builder.add_batch_with_roots([extra, conflict], [extra.type_ref()]),
      @core.DescriptorConflict,
    ),
  )
  assert_true(
    reg_error(
      builder.add_batch_with_roots([expect_ok(@core.TypeDesc::builtin(rows))], [
        rows,
      ]),
      @core.InvalidDescriptor,
    ),
  )
  assert_true(
    reg_error(
      builder.add_batch_with_roots([extra], [optional, stable.type_ref()]),
      @core.InvalidDescriptor,
    ),
  )
  assert_true(
    reg_error(
      builder.add_batch_with_roots([extra], [pair, stable.type_ref()]),
      @core.LimitExceeded,
    ),
  )
  expect_ok(builder.add_batch_with_roots([stable], [rows, optional, optional]))
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 9)
  assert_true(expect_ok(registry.lookup(stable.type_ref())) == stable)
  assert_true(expect_ok(registry.lookup(rows)).type_ref() == rows)
  assert_true(expect_ok(registry.lookup(optional)).type_ref() == optional)
  assert_true(reg_error(registry.lookup(extra.type_ref()), @core.UnknownType))
  assert_true(reg_error(registry.lookup(pair), @core.UnknownType))
}

///|
test "RF-REG-01 builtin roots share the registration budget with Named submissions" {
  let rows = expect_ok(@core.TypeRef::builtin(@core.Array, [int_ref()]))
  let named = reg_struct(reg_ref("One", []), [])
  let limited = reg_limits(1, 1)
  assert_true(
    reg_error(
      limited.add_batch_with_roots([named], [rows]),
      @core.LimitExceeded,
    ),
  )
  expect_ok(limited.add_batch_with_roots([], [rows, rows]))
  expect_ok(limited.add_batch_with_roots([], [rows]))
  assert_true(reg_error(limited.add_batch([named]), @core.LimitExceeded))
  assert_true(reg_error(limited.freeze(), @core.LimitExceeded))
  let zero = reg_limits(0, 0)
  for tag in [@core.BuiltinTag::Unit, Bool, Int, Int64, Double, String] {
    expect_ok(
      zero.add_batch_with_roots([], [expect_ok(@core.TypeRef::builtin(tag, []))]),
    )
  }
  assert_true(
    reg_error(zero.add_batch_with_roots([], [rows]), @core.LimitExceeded),
  )
}

///|
test "RF-REG-01 each root batch length is inclusive and checked after Frozen" {
  let desc = reg_struct(reg_ref("Sized", []), [])
  let rows = expect_ok(@core.TypeRef::builtin(@core.Array, [int_ref()]))
  let descriptors = Array::make(10000, desc)
  let roots = Array::make(10000, rows)
  let builder = reg_limits(8, 1)
  expect_ok(builder.add_batch_with_roots([], []))
  expect_ok(builder.add_batch_with_roots(descriptors, roots))
  descriptors.push(desc)
  roots.push(desc.type_ref())
  assert_true(
    reg_error(
      builder.add_batch_with_roots(descriptors, [desc.type_ref()]),
      @core.LimitExceeded,
    ),
  )
  assert_true(
    reg_error(
      builder.add_batch_with_roots(
        [expect_ok(@core.TypeDesc::builtin(rows))],
        roots,
      ),
      @core.LimitExceeded,
    ),
  )
  let registry = expect_ok(builder.freeze())
  assert_eq(registry.descriptors().length(), 8)
  assert_true(expect_ok(registry.lookup(rows)).type_ref() == rows)
  assert_true(
    reg_error(
      builder.add_batch_with_roots(descriptors, roots),
      @core.RegistryFrozen,
    ),
  )
  assert_true(
    reg_error(builder.add_batch_with_roots([], []), @core.RegistryFrozen),
  )
}
