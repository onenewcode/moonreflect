///|
fn fv_snapshot(
  value : @core.Value,
  registered : @core.TypeDesc,
) -> Result[@core.Value, @core.ReflectError] {
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([registered]))
  let registry = expect_ok(builder.freeze())
  let adapter = @access.Adapter::new(registered.type_ref(), fn(
    source : @core.Value,
    _session : @access.SnapshotSession,
  ) {
    Ok(source)
  })
  @access.snapshot(adapter, value, registry, @access.SnapshotLimits::default())
}

///|
fn fv_enum(
  type_ref : @core.TypeRef,
  payload : @core.CasePayload,
) -> @core.TypeDesc {
  expect_ok(
    @core.TypeDesc::enumeration(type_ref, 0, [
      snapshot_case(1, "Public", payload),
    ]),
  )
}

///|
test "FV-VALUE registry kind and public case override alternate factory descriptors" {
  let type_ref = snapshot_named("VerifiedShape", [])
  let structure = expect_ok(@core.TypeDesc::structure(type_ref, 0, []))
  let enumeration = fv_enum(type_ref, @core.CasePayload::unit())
  let record = expect_ok(@core.Value::structure(structure, []))
  let unit = expect_ok(@core.Value::enum_unit(enumeration, 1))
  assert_true(
    snapshot_error(fv_snapshot(record, enumeration), @core.KindMismatch, []),
  )
  assert_true(
    snapshot_error(fv_snapshot(unit, structure), @core.KindMismatch, []),
  )
  let alternate_case = expect_ok(
    @core.TypeDesc::enumeration(type_ref, 0, [
      snapshot_case(2, "Other", @core.CasePayload::unit()),
    ]),
  )
  let other = expect_ok(@core.Value::enum_unit(alternate_case, 2))
  assert_true(
    snapshot_error(fv_snapshot(other, enumeration), @core.UnknownCase, [
      @core.Case(2),
    ]),
  )
  assert_eq(expect_ok(fv_snapshot(unit, enumeration)).case_id(), Ok(1))
  assert_true(expect_ok(fv_snapshot(record, structure)).kind() == @core.Struct)
}

///|
test "FV-VALUE registry distinguishes unit tuple and empty named payloads" {
  let type_ref = snapshot_named("VerifiedPayload", [])
  let unit_desc = fv_enum(type_ref, @core.CasePayload::unit())
  let tuple_desc = fv_enum(
    type_ref,
    expect_ok(@core.CasePayload::tuple([int_ref()])),
  )
  let named_desc = fv_enum(type_ref, expect_ok(@core.CasePayload::named([])))
  let unit = expect_ok(@core.Value::enum_unit(unit_desc, 1))
  let tuple = expect_ok(
    @core.Value::enum_tuple(tuple_desc, 1, [@core.Value::int(7)]),
  )
  let named = expect_ok(@core.Value::enum_named(named_desc, 1, []))
  assert_eq(unit.node_count(), 1)
  assert_eq(unit.depth(), 0)
  assert_eq(tuple.node_count(), 2)
  assert_eq(tuple.depth(), 1)
  assert_eq(named.node_count(), 1)
  assert_eq(named.depth(), 0)
  for
    (value, registered) in [
      (unit, tuple_desc),
      (unit, named_desc),
      (tuple, unit_desc),
      (tuple, named_desc),
      (named, unit_desc),
      (named, tuple_desc),
    ] {
    assert_true(
      snapshot_error(fv_snapshot(value, registered), @core.TypeMismatch, []),
    )
  }
  assert_eq(
    expect_ok(fv_snapshot(tuple, tuple_desc)).get_index(0).unwrap().as_int(),
    Ok(7),
  )
  assert_eq(
    expect_ok(fv_snapshot(named, named_desc)).fields().unwrap().length(),
    0,
  )
}

///|
test "FV-VALUE registry checks enum child identities counts and ordered field ids" {
  let type_ref = snapshot_named("VerifiedChildren", [])
  let string_ref = snapshot_string_ref()
  let text = expect_ok(@core.Value::string("public"))
  let tuple_desc = fv_enum(
    type_ref,
    expect_ok(@core.CasePayload::tuple([int_ref()])),
  )
  let alternate_tuple = fv_enum(
    type_ref,
    expect_ok(@core.CasePayload::tuple([string_ref])),
  )
  let tuple = expect_ok(@core.Value::enum_tuple(alternate_tuple, 1, [text]))
  assert_true(
    snapshot_error(fv_snapshot(tuple, tuple_desc), @core.TypeMismatch, [
      @core.Case(1),
      @core.Index(0),
    ]),
  )
  let larger_tuple = fv_enum(
    type_ref,
    expect_ok(@core.CasePayload::tuple([int_ref(), int_ref()])),
  )
  let two = expect_ok(
    @core.Value::enum_tuple(larger_tuple, 1, [
      @core.Value::int(1),
      @core.Value::int(2),
    ]),
  )
  assert_true(
    snapshot_error(fv_snapshot(two, tuple_desc), @core.TypeMismatch, []),
  )
  let named_desc = fv_enum(
    type_ref,
    expect_ok(
      @core.CasePayload::named([snapshot_field(1, "number", int_ref())]),
    ),
  )
  let wrong_type = fv_enum(
    type_ref,
    expect_ok(
      @core.CasePayload::named([snapshot_field(1, "number", string_ref)]),
    ),
  )
  let named = expect_ok(@core.Value::enum_named(wrong_type, 1, [(1, text)]))
  assert_true(
    snapshot_error(fv_snapshot(named, named_desc), @core.TypeMismatch, [
      @core.Case(1),
      @core.Field(1),
    ]),
  )
  let wrong_id = fv_enum(
    type_ref,
    expect_ok(
      @core.CasePayload::named([snapshot_field(2, "number", int_ref())]),
    ),
  )
  let named = expect_ok(
    @core.Value::enum_named(wrong_id, 1, [(2, @core.Value::int(1))]),
  )
  assert_true(
    snapshot_error(fv_snapshot(named, named_desc), @core.TypeMismatch, []),
  )
  let good = expect_ok(
    @core.Value::enum_named(named_desc, 1, [(1, @core.Value::int(7))]),
  )
  assert_eq(
    expect_ok(fv_snapshot(good, named_desc)).get_field(1).unwrap().as_int(),
    Ok(7),
  )
}

///|
test "FV-BUDGET public limit validation rejects both signed machine extremes" {
  for extreme in [-2147483648, 2147483647] {
    for
      (depth, nodes, children, text) in [
        (extreme, 0, 0, 0),
        (0, extreme, 0, 0),
        (0, 0, extreme, 0),
        (0, 0, 0, extreme),
      ] {
      assert_true(
        snapshot_error(
          @access.SnapshotLimits::new(depth, nodes, children, text),
          @core.LimitExceeded,
          [],
        ),
      )
    }
    assert_true(
      snapshot_error(
        @registry.GraphLimits::new(extreme, 0),
        @core.LimitExceeded,
        [],
      ),
    )
    assert_true(
      snapshot_error(
        @registry.GraphLimits::new(0, extreme),
        @core.LimitExceeded,
        [],
      ),
    )
  }
  let maximum = expect_ok(
    @access.SnapshotLimits::new(64, 100000, 10000, 1048576),
  )
  let context = @access.SnapshotContext::new(maximum)
  assert_eq(context.nodes_used(), 0)
  assert_eq(context.remaining_nodes(), 100000)
  assert_eq(context.depth(), 0)
}
