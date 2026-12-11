///|
test "RF-ID-01 public identity Hash and Eq agree for reconstructed keys and refs" {
  let key = expect_ok(@core.TypeKey::new("test.public_api", "Box", 1))
  let equal_key = expect_ok(@core.TypeKey::new("test.public_api", "Box", 1))
  let other_key = expect_ok(@core.TypeKey::new("test.public_api", "Box", 2))
  let keys : Map[@core.TypeKey, Int32] = Map([])
  keys.set(key, 1)
  keys.set(equal_key, 2)
  keys.set(other_key, 3)
  assert_eq(keys.length(), 2)
  assert_eq(keys.get(key), Some(2))
  assert_eq(keys.get(other_key), Some(3))
  let args = [int_ref()]
  let type_ref = expect_ok(@core.TypeRef::named(key, args))
  let equal_ref = expect_ok(@core.TypeRef::named(equal_key, [int_ref()]))
  let different = expect_ok(@core.TypeRef::named(other_key, [int_ref()]))
  let refs : Map[@core.TypeRef, Int32] = Map([])
  refs.set(type_ref, 4)
  refs.set(equal_ref, 5)
  refs.set(different, 6)
  args.clear()
  type_ref.args().clear()
  assert_eq(refs.length(), 2)
  assert_eq(refs.get(equal_ref), Some(5))
  assert_eq(refs.get(different), Some(6))
  assert_true(@debug.to_string(key).contains("test.public_api"))
}

///|
test "RF-ERR-01 all public enum variants have distinct Eq and diagnostic behavior" {
  let tags = [
    @core.BuiltinTag::Unit,
    Bool,
    Int,
    Int64,
    Double,
    String,
    Array,
    Option,
    Result,
  ]
  let tag_names = [
    "Unit", "Bool", "Int", "Int64", "Double", "String", "Array", "Option", "Result",
  ]
  let tag_map : Map[@core.BuiltinTag, Int32] = Map([])
  for index, tag in tags {
    tag_map.set(tag, index)
    assert_eq(tag_map.get(tag), Some(index))
    assert_true(@debug.to_string(tag).contains(tag_names[index]))
    for other_index, other in tags {
      assert_eq(tag == other, index == other_index)
    }
  }
  assert_eq(tag_map.length(), 9)
  let codes = [
    @core.ErrorCode::InvalidTypeKey,
    InvalidArity,
    InvalidDescriptor,
    DuplicateMember,
    DescriptorConflict,
    UnresolvedType,
    RegistryFrozen,
    UnknownType,
    KindMismatch,
    TypeMismatch,
    UnknownField,
    UnknownCase,
    IndexOutOfBounds,
    ProjectionUnavailable,
    LimitExceeded,
    UnsupportedType,
    InvalidSchema,
  ]
  for index, code in codes {
    let error = @core.ReflectError::new(code, [])
    assert_eq(error.code(), code)
    assert_eq(error.path(), [])
    assert_true(error == @core.ReflectError::new(code, []))
    assert_true(
      error != @core.ReflectError::new(code, [@core.PathSegment::Field(1)]),
    )
    assert_true(@debug.to_string(error).contains(@debug.to_string(code)))
    for other_index, other in codes {
      assert_eq(code == other, index == other_index)
      assert_eq(
        error == @core.ReflectError::new(other, []),
        index == other_index,
      )
    }
  }
  let paths = [
    @core.PathSegment::Field(7),
    @core.PathSegment::Case(7),
    @core.PathSegment::Index(7),
    @core.PathSegment::Index(-1),
  ]
  for index, segment in paths {
    assert_true(@debug.to_string(segment).contains("7") || index == 3)
    for other_index, other in paths {
      assert_eq(segment == other, index == other_index)
    }
  }
  assert_true(@core.PathSegment::Field(7) != @core.PathSegment::Field(8))
  assert_true(@core.PathSegment::Case(7) != @core.PathSegment::Case(8))
  assert_true(
    @core.ReflectError::new(@core.TypeMismatch, [
      @core.PathSegment::Field(1),
      @core.PathSegment::Case(2),
    ]) !=
    @core.ReflectError::new(@core.TypeMismatch, [
      @core.PathSegment::Case(2),
      @core.PathSegment::Field(1),
    ]),
  )
  let kinds = [
    (@core.TypeKind::Scalar, "Scalar"),
    (Struct, "Struct"),
    (Enum, "Enum"),
    (Array, "Array"),
    (Option, "Option"),
    (Result, "Result"),
  ]
  for index, (kind, name) in kinds {
    assert_true(@debug.to_string(kind).contains(name))
    for other_index, (other, _) in kinds {
      assert_eq(kind == other, index == other_index)
    }
  }
  let payloads = [@core.PayloadKind::Unit, Tuple, Named]
  for index, payload in payloads {
    assert_true(!@debug.to_string(payload).is_empty())
    for other_index, other in payloads {
      assert_eq(payload == other, index == other_index)
    }
  }
}

///|
test "RF-META-01 public descriptor Eq includes IDs names types and payload order" {
  let field = metadata_field(1, "value")
  assert_true(field == metadata_field(1, "value"))
  for
    other in [
      metadata_field(2, "value"),
      metadata_field(1, "other"),
      expect_ok(
        @core.FieldDesc::new(
          1,
          "value",
          expect_ok(@core.TypeRef::builtin(@core.Bool, [])),
        ),
      ),
    ] {
    assert_true(field != other)
  }
  let tuple = expect_ok(@core.CasePayload::tuple([int_ref(), int_ref()]))
  assert_true(
    tuple == expect_ok(@core.CasePayload::tuple([int_ref(), int_ref()])),
  )
  assert_true(tuple != expect_ok(@core.CasePayload::tuple([int_ref()])))
  let bool_type = expect_ok(@core.TypeRef::builtin(@core.Bool, []))
  assert_true(
    expect_ok(@core.CasePayload::tuple([int_ref(), bool_type])) !=
    expect_ok(@core.CasePayload::tuple([bool_type, int_ref()])),
  )
  let named = expect_ok(@core.CasePayload::named([field]))
  assert_true(named == expect_ok(@core.CasePayload::named([field])))
  assert_true(
    named != expect_ok(@core.CasePayload::named([metadata_field(1, "other")])),
  )
  let second_field = metadata_field(2, "second")
  assert_true(
    expect_ok(@core.CasePayload::named([field, second_field])) !=
    expect_ok(@core.CasePayload::named([second_field, field])),
  )
  let case = metadata_case(1, "Entry", tuple)
  assert_true(case == metadata_case(1, "Entry", tuple))
  for
    other in [
      metadata_case(2, "Entry", tuple),
      metadata_case(1, "Other", tuple),
      metadata_case(1, "Entry", named),
    ] {
    assert_true(case != other)
  }
  let original = expect_ok(
    @core.TypeDesc::structure(metadata_ref("PublicEq", []), 0, [field]),
  )
  let changed = expect_ok(
    @core.TypeDesc::structure(metadata_ref("PublicEq", []), 0, [
      metadata_field(1, "other"),
    ]),
  )
  assert_true(original != changed)
  let same_ref = metadata_ref("KindEq", [])
  assert_true(
    expect_ok(@core.TypeDesc::structure(same_ref, 0, [])) !=
    expect_ok(@core.TypeDesc::enumeration(same_ref, 0, [])),
  )
  let int_case = metadata_case(
    1,
    "Same",
    expect_ok(@core.CasePayload::tuple([int_ref()])),
  )
  let bool_case = metadata_case(
    1,
    "Same",
    expect_ok(@core.CasePayload::tuple([bool_type])),
  )
  assert_true(
    expect_ok(@core.TypeDesc::enumeration(same_ref, 0, [int_case])) !=
    expect_ok(@core.TypeDesc::enumeration(same_ref, 0, [bool_case])),
  )
}

///|
test "RF-VAL-01 public limits constants boundaries and getters" {
  assert_eq(@access.MAX_DEPTH_LIMIT, 64)
  assert_eq(@access.MAX_NODE_LIMIT, 100000)
  assert_eq(@access.MAX_CHILDREN_LIMIT, 10000)
  assert_eq(@access.MAX_TEXT_LIMIT, 1048576)
  let defaults = @access.SnapshotLimits::default()
  assert_eq(defaults.max_depth(), @access.MAX_DEPTH_LIMIT)
  assert_eq(defaults.max_nodes(), @access.MAX_NODE_LIMIT)
  assert_eq(defaults.max_children(), @access.MAX_CHILDREN_LIMIT)
  assert_eq(defaults.max_text_bytes(), @access.MAX_TEXT_LIMIT)
  for
    (depth, nodes, children, text) in [
      (-1, 0, 0, 0),
      (65, 0, 0, 0),
      (0, -1, 0, 0),
      (0, 100001, 0, 0),
      (0, 0, -1, 0),
      (0, 0, 10001, 0),
      (0, 0, 0, -1),
      (0, 0, 0, 1048577),
    ] {
    assert_true(
      snapshot_error(
        @access.SnapshotLimits::new(depth, nodes, children, text),
        @core.LimitExceeded,
        [],
      ),
    )
  }
  let zero = expect_ok(@access.SnapshotLimits::new(0, 0, 0, 0))
  assert_eq(zero.max_depth(), 0)
  assert_eq(zero.max_nodes(), 0)
  assert_eq(zero.max_children(), 0)
  assert_eq(zero.max_text_bytes(), 0)
  let walks = @access.WalkLimits::default()
  assert_eq(walks.max_depth(), 64)
  assert_eq(walks.max_visits(), 100000)
  let independent = expect_ok(@access.WalkLimits::new(65, 100001))
  assert_eq(independent.max_depth(), 65)
  assert_eq(independent.max_visits(), 100001)
  for (depth, visits) in [(-1, 0), (0, -1)] {
    assert_true(
      snapshot_error(
        @access.WalkLimits::new(depth, visits),
        @core.LimitExceeded,
        [],
      ),
    )
  }
}

///|
test "RF-VAL-01 public SnapshotContext exact budgets failures and shared state" {
  let limits = expect_ok(@access.SnapshotLimits::new(1, 2, 1, 4))
  let context = @access.SnapshotContext::new(limits)
  let shared_context = context
  assert_eq(context.max_depth(), 1)
  assert_eq(context.max_nodes(), 2)
  assert_eq(context.max_children(), 1)
  assert_eq(context.max_text_bytes(), 4)
  assert_eq(context.depth(), 0)
  assert_eq(context.nodes_used(), 0)
  assert_eq(context.remaining_nodes(), 2)
  let path = [@core.PathSegment::Field(7)]
  assert_eq(context.take_node([]), Ok(()))
  assert_eq(shared_context.nodes_used(), 1)
  assert_eq(shared_context.remaining_nodes(), 1)
  assert_eq(context.enter(path), Ok(()))
  assert_eq(shared_context.depth(), 1)
  assert_true(snapshot_error(context.enter(path), @core.LimitExceeded, path))
  assert_eq(context.depth(), 1)
  assert_eq(context.take_node(path), Ok(()))
  assert_eq(context.remaining_nodes(), 0)
  let failure = context.take_node(path)
  assert_true(snapshot_error(failure, @core.LimitExceeded, path))
  path.clear()
  assert_true(
    snapshot_error(failure, @core.LimitExceeded, [@core.PathSegment::Field(7)]),
  )
  assert_eq(context.nodes_used(), 2)
  shared_context.leave()
  shared_context.leave()
  assert_eq(context.depth(), 0)
  assert_eq(context.nodes_used(), 2)
  assert_eq(context.enter([]), Ok(()))
  context.leave()
  assert_eq(context.check_children(0, []), Ok(()))
  assert_eq(context.check_children(1, []), Ok(()))
  assert_true(
    snapshot_error(
      context.check_children(2, [@core.PathSegment::Index(0)]),
      @core.LimitExceeded,
      [@core.PathSegment::Index(0)],
    ),
  )
  for text in ["", "abcd", "éé", "界a", "😀"] {
    assert_eq(context.check_text(text, []), Ok(()))
    assert_eq(context.check_text(text, []), Ok(()))
  }
  assert_true(
    snapshot_error(
      context.check_text("😀a", [@core.PathSegment::Field(1)]),
      @core.LimitExceeded,
      [@core.PathSegment::Field(1)],
    ),
  )
  assert_eq(context.depth(), 0)
  assert_eq(context.nodes_used(), 2)
  let fresh = @access.SnapshotContext::new(limits)
  assert_eq(fresh.nodes_used(), 0)
  let empty = @access.SnapshotContext::new(
    expect_ok(@access.SnapshotLimits::new(0, 0, 0, 0)),
  )
  assert_eq(empty.check_children(0, []), Ok(()))
  assert_eq(empty.check_text("", []), Ok(()))
  assert_true(snapshot_error(empty.enter([]), @core.LimitExceeded, []))
  assert_true(snapshot_error(empty.take_node([]), @core.LimitExceeded, []))
  assert_true(
    snapshot_error(empty.check_children(1, []), @core.LimitExceeded, []),
  )
  assert_true(
    snapshot_error(empty.check_text("a", []), @core.LimitExceeded, []),
  )
  assert_eq(empty.nodes_used(), 0)
  assert_eq(empty.depth(), 0)
}

///|
test "RF-VAL-01 public session path helpers isolate paths and distinguish descend" {
  let registry = expect_ok(@registry.RegistryBuilder::new().freeze())
  let calls = [0]
  let observations : Array[Bool] = []
  let adapter = @access.Adapter::new(int_ref(), fn(
    number : Int32,
    session : @access.SnapshotSession,
  ) {
    calls[0] = calls[0] + 1
    observations.push(session.depth() == 0)
    observations.push(session.path().is_empty())
    let annotated = session.child(@core.PathSegment::Field(3)).case(2).index(0)
    observations.push(annotated.depth() == 0)
    observations.push(
      annotated.path() ==
      [
        @core.PathSegment::Field(3),
        @core.PathSegment::Case(2),
        @core.PathSegment::Index(0),
      ],
    )
    annotated.path().clear()
    observations.push(annotated.path().length() == 3)
    observations.push(session.path().is_empty())
    let field = session.field(4)
    observations.push(field.path() == [@core.PathSegment::Field(4)])
    observations.push(field.check_children(1) == Ok(()))
    observations.push(
      snapshot_error(field.check_children(2), @core.LimitExceeded, field.path()),
    )
    let child = expect_ok(session.descend(@core.PathSegment::Index(0)))
    observations.push(child.depth() == 1)
    observations.push(session.depth() == 0)
    observations.push(child.path() == [@core.PathSegment::Index(0)])
    observations.push(
      snapshot_error(
        child.descend(@core.PathSegment::Field(8)),
        @core.LimitExceeded,
        [@core.PathSegment::Index(0), @core.PathSegment::Field(8)],
      ),
    )
    session.int(number)
  })
  assert_true(adapter.type_ref() == int_ref())
  let limits = expect_ok(@access.SnapshotLimits::new(1, 3, 1, 0))
  for number in [7, 9] {
    let value = expect_ok(@access.snapshot(adapter, number, registry, limits))
    assert_eq(value.as_int(), Ok(number))
  }
  assert_eq(calls[0], 2)
  assert_eq(observations.length(), 26)
  for observed in observations {
    assert_true(observed)
  }
}

///|
test "RF-VAL-01 session scalar factories preserve Unit Bool Int64 and Double" {
  let registry = expect_ok(@registry.RegistryBuilder::new().freeze())
  let unit_type = expect_ok(@core.TypeRef::builtin(@core.Unit, []))
  let bool_type = expect_ok(@core.TypeRef::builtin(@core.Bool, []))
  let int64_type = expect_ok(@core.TypeRef::builtin(@core.Int64, []))
  let double_type = expect_ok(@core.TypeRef::builtin(@core.Double, []))
  let unit_adapter = @access.Adapter::new(unit_type, fn(_ : Unit, session) {
    session.unit()
  })
  let bool_adapter = @access.Adapter::new(bool_type, fn(value : Bool, session) {
    session.bool(value)
  })
  let int64_adapter = @access.Adapter::new(int64_type, fn(
    value : Int64,
    session,
  ) {
    session.int64(value)
  })
  let double_adapter = @access.Adapter::new(double_type, fn(
    value : Double,
    session,
  ) {
    session.double(value)
  })
  let limits = expect_ok(@access.SnapshotLimits::new(0, 1, 0, 0))
  assert_eq(
    expect_ok(@access.snapshot(unit_adapter, (), registry, limits)).as_unit(),
    Ok(()),
  )
  for value in [true, false] {
    assert_eq(
      expect_ok(@access.snapshot(bool_adapter, value, registry, limits)).as_bool(),
      Ok(value),
    )
  }
  for value in [9007199254740993L, -9223372036854775808L] {
    assert_eq(
      expect_ok(@access.snapshot(int64_adapter, value, registry, limits)).as_int64(),
      Ok(value),
    )
  }
  let negative_zero = expect_ok(
    expect_ok(@access.snapshot(double_adapter, -0.0, registry, limits)).as_double(),
  )
  assert_true((1.0 / negative_zero).is_neg_inf())
  assert_true(
    expect_ok(
      expect_ok(@access.snapshot(double_adapter, 0.0 / 0.0, registry, limits)).as_double(),
    ).is_nan(),
  )
  let zero_nodes = expect_ok(@access.SnapshotLimits::new(0, 0, 0, 0))
  assert_true(
    snapshot_error(
      @access.snapshot(bool_adapter, true, registry, zero_nodes),
      @core.LimitExceeded,
      [],
    ),
  )
  assert_eq(
    expect_ok(@access.snapshot(bool_adapter, true, registry, limits)).as_bool(),
    Ok(true),
  )
}

///|
test "RF-VAL-01 walker callback path copies leave errors and exact visit bounds" {
  let array_type = expect_ok(@core.TypeRef::builtin(@core.Array, [int_ref()]))
  let value = expect_ok(@core.Value::array(array_type, [@core.Value::int(3)]))
  let events : Array[(Bool, Int32, Array[@core.PathSegment])] = []
  let identities : Array[Bool] = []
  let visitor = @access.ValueVisitor::new(
    fn(node, type_ref, path, depth) {
      identities.push(node.type_ref() == type_ref)
      events.push((true, depth, path.copy()))
      path.clear()
      Ok(())
    },
    fn(_, _, path, depth) {
      events.push((false, depth, path.copy()))
      path.clear()
      Ok(())
    },
  )
  let exact = expect_ok(@access.WalkLimits::new(1, 2))
  assert_true(@access.walk(value, visitor, exact) == @access.Completed)
  assert_eq(identities, [true, true])
  assert_eq(events, [
    (true, 0, []),
    (true, 1, [@core.PathSegment::Index(0)]),
    (false, 1, [@core.PathSegment::Index(0)]),
    (false, 0, []),
  ])
  events.clear()
  let short = expect_ok(@access.WalkLimits::new(1, 1))
  let error = @core.ReflectError::new(@core.LimitExceeded, [
    @core.PathSegment::Index(0),
  ])
  assert_true(
    @access.walk(value, visitor, short) ==
    @access.WalkOutcome::WalkerError(error),
  )
  assert_true(
    @access.WalkerError(error) !=
    @access.WalkerError(
      @core.ReflectError::new(@core.LimitExceeded, [@core.PathSegment::Index(1)]),
    ),
  )
  assert_eq(events, [(true, 0, [])])
  events.clear()
  let zero = expect_ok(@access.WalkLimits::new(0, 0))
  assert_true(
    @access.walk(@core.Value::unit(), visitor, zero) ==
    @access.WalkerError(@core.ReflectError::new(@core.LimitExceeded, [])),
  )
  assert_eq(events.length(), 0)
  let calls = [0]
  let consumer_error = @core.ReflectError::new(@core.UnsupportedType, [
    @core.PathSegment::Field(99),
  ])
  let leave_error = @access.ValueVisitor::new(
    fn(_, _, _, _) {
      calls[0] = calls[0] + 1
      Ok(())
    },
    fn(_, _, _, _) {
      calls[0] = calls[0] + 1
      Err(consumer_error)
    },
  )
  let outcome = @access.walk(value, leave_error, exact)
  assert_true(outcome == @access.VisitorError(consumer_error))
  assert_true(
    outcome !=
    @access.VisitorError(@core.ReflectError::new(@core.UnsupportedType, [])),
  )
  assert_true(outcome != @access.WalkerError(consumer_error))
  assert_true(outcome != @access.Completed)
  assert_eq(calls[0], 3)
  assert_true(@access.walk(value, visitor, exact) == @access.Completed)
}

///|
test "RF-VAL-01 public session None Some Ok Err and fresh retry after failure" {
  let schema = snapshot_schema()
  let adapter = @access.Adapter::new(schema.user_ref, fn(
    user : SnapshotUser,
    session : @access.SnapshotSession,
  ) {
    encode_user(user, session, schema)
  })
  let source : SnapshotUser = {
    name: "",
    age: 1,
    tags: [],
    nickname: None,
    score: Err("éé"),
    matrix: [],
  }
  let limits = expect_ok(@access.SnapshotLimits::new(2, 9, 6, 4))
  let failed_limits = expect_ok(@access.SnapshotLimits::new(2, 9, 6, 3))
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, source, schema.registry, failed_limits),
      @core.LimitExceeded,
      [@core.PathSegment::Field(5), @core.PathSegment::Index(0)],
    ),
  )
  let value = expect_ok(
    @access.snapshot(adapter, source, schema.registry, limits),
  )
  assert_eq(expect_ok(value.get_field(1)).as_string(), Ok(""))
  assert_eq(expect_ok(expect_ok(value.get_field(3)).items()).length(), 0)
  assert_true(
    match expect_ok(expect_ok(value.get_field(4)).as_option()) {
      None => true
      Some(_) => false
    },
  )
  let score = expect_ok(value.get_field(5))
  assert_true(
    match expect_ok(score.as_result()) {
      Err(child) => child.as_string() == Ok("éé")
      Ok(_) => false
    },
  )
  assert_eq(value.node_count(), 8)
  assert_eq(value.depth(), 2)
  source.nickname = Some("😀")
  source.score = Ok(900)
  let next = expect_ok(
    @access.snapshot(adapter, source, schema.registry, limits),
  )
  assert_true(
    match expect_ok(expect_ok(next.get_field(4)).as_option()) {
      Some(child) => child.as_string() == Ok("😀")
      None => false
    },
  )
  assert_true(
    match expect_ok(expect_ok(next.get_field(5)).as_result()) {
      Ok(child) => child.as_int() == Ok(900)
      Err(_) => false
    },
  )
  assert_eq(next.node_count(), 9)
  assert_true(
    match expect_ok(score.as_result()) {
      Err(child) => child.as_string() == Ok("éé")
      Ok(_) => false
    },
  )
}

///|
test "RF-SAFE-01 enum factory inputs and nested query arrays are isolated" {
  let array_type = snapshot_array_ref(int_ref())
  let element_source = [@core.Value::int(7)]
  let element = expect_ok(@core.Value::array(array_type, element_source))
  let cases = [
    metadata_case(1, "Tuple", expect_ok(@core.CasePayload::tuple([array_type]))),
    metadata_case(
      2,
      "Named",
      expect_ok(
        @core.CasePayload::named([
          expect_ok(@core.FieldDesc::new(3, "items", array_type)),
        ]),
      ),
    ),
  ]
  let desc = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("IsolatedEnum", []), 0, cases),
  )
  let tuple_source = [element]
  let named_source = [(3, element)]
  let tuple = expect_ok(@core.Value::enum_tuple(desc, 1, tuple_source))
  let named = expect_ok(@core.Value::enum_named(desc, 2, named_source))
  element_source.clear()
  tuple_source.clear()
  named_source.clear()
  cases.clear()
  expect_ok(tuple.items()).clear()
  expect_ok(named.fields()).clear()
  expect_ok(expect_ok(tuple.get_index(0)).items()).clear()
  expect_ok(expect_ok(named.get_field(3)).items()).clear()
  assert_eq(
    expect_ok(expect_ok(tuple.get_index(0)).get_index(0)).as_int(),
    Ok(7),
  )
  assert_eq(
    expect_ok(expect_ok(named.get_field(3)).get_index(0)).as_int(),
    Ok(7),
  )
  assert_eq(tuple.node_count(), 3)
  assert_eq(named.depth(), 2)
}

///|
test "RF-ERR-01 scalar readers reject composites and preserve later valid queries" {
  let array_type = snapshot_array_ref(int_ref())
  let value = expect_ok(@core.Value::array(array_type, [@core.Value::int(7)]))
  assert_true(snapshot_error(value.as_unit(), @core.KindMismatch, []))
  assert_true(snapshot_error(value.as_bool(), @core.KindMismatch, []))
  assert_true(snapshot_error(value.as_int(), @core.KindMismatch, []))
  assert_true(snapshot_error(value.as_int64(), @core.KindMismatch, []))
  assert_true(snapshot_error(value.as_double(), @core.KindMismatch, []))
  assert_true(snapshot_error(value.as_string(), @core.KindMismatch, []))
  assert_eq(expect_ok(value.get_index(0)).as_int(), Ok(7))
  let option_type = snapshot_option_ref(int_ref())
  let result_type = snapshot_result_ref(int_ref(), int_ref())
  for
    result in [
      @core.Value::none(array_type),
      @core.Value::some(array_type, @core.Value::int(1)),
      @core.Value::ok(option_type, @core.Value::int(1)),
      @core.Value::err(option_type, @core.Value::int(1)),
    ] {
    assert_true(snapshot_error(result, @core.KindMismatch, []))
  }
  assert_true(
    snapshot_error(
      @core.Value::err(result_type, @core.Value::bool(false)),
      @core.TypeMismatch,
      [@core.PathSegment::Index(0)],
    ),
  )
  assert_true(
    match
      expect_ok(
        expect_ok(@core.Value::err(result_type, @core.Value::int(2))).as_result(),
      ) {
      Err(child) => child.as_int() == Ok(2)
      Ok(_) => false
    },
  )
}

///|
test "RF-VAL-01 every session factory rejects an unreserved node at its public path" {
  let record = expect_ok(
    @core.TypeDesc::structure(metadata_ref("FactoryRecord", []), 0, []),
  )
  let event = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("FactoryEvent", []), 0, [
      metadata_case(1, "Unit", @core.CasePayload::unit()),
      metadata_case(
        2,
        "Tuple",
        expect_ok(@core.CasePayload::tuple([int_ref()])),
      ),
      metadata_case(3, "Named", expect_ok(@core.CasePayload::named([]))),
    ]),
  )
  let array_type = snapshot_array_ref(int_ref())
  let option_type = snapshot_option_ref(int_ref())
  let result_type = snapshot_result_ref(int_ref(), int_ref())
  let factories : Array[
    (@access.SnapshotSession) -> Result[@core.Value, @core.ReflectError],
  ] = [
    fn(session) { session.unit() },
    fn(session) { session.bool(true) },
    fn(session) { session.int(1) },
    fn(session) { session.int64(9007199254740993L) },
    fn(session) { session.double(-0.0) },
    fn(session) { session.string("") },
    fn(session) { session.structure(record, []) },
    fn(session) { session.enum_unit(event, 1) },
    fn(session) { session.enum_tuple(event, 2, [@core.Value::int(1)]) },
    fn(session) { session.enum_named(event, 3, []) },
    fn(session) { session.array(array_type, []) },
    fn(session) { session.none(option_type) },
    fn(session) { session.some(option_type, @core.Value::int(1)) },
    fn(session) { session.ok(result_type, @core.Value::int(1)) },
    fn(session) { session.err(result_type, @core.Value::int(1)) },
  ]
  let registry = expect_ok(@registry.RegistryBuilder::new().freeze())
  let limits = expect_ok(@access.SnapshotLimits::new(1, 1, 1, 0))
  for factory in factories {
    let adapter = @access.Adapter::new(int_ref(), fn(_ : Unit, session) {
      factory(session.field(7))
    })
    assert_true(
      snapshot_error(
        @access.snapshot(adapter, (), registry, limits),
        @core.LimitExceeded,
        [@core.PathSegment::Field(7)],
      ),
    )
  }
}

///|
test "RF-ERR-01 session factories prefix core validation errors with public paths" {
  let record = expect_ok(
    @core.TypeDesc::structure(metadata_ref("RejectedRecord", []), 0, []),
  )
  let event = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("RejectedEvent", []), 0, [
      metadata_case(1, "Unit", @core.CasePayload::unit()),
      metadata_case(
        2,
        "Tuple",
        expect_ok(@core.CasePayload::tuple([int_ref()])),
      ),
      metadata_case(
        3,
        "Named",
        expect_ok(@core.CasePayload::named([metadata_field(4, "count")])),
      ),
    ]),
  )
  let array_type = snapshot_array_ref(int_ref())
  let option_type = snapshot_option_ref(int_ref())
  let result_type = snapshot_result_ref(int_ref(), int_ref())
  let cases : Array[
    (
      @core.ErrorCode,
      Array[@core.PathSegment],
      (@access.SnapshotSession) -> Result[@core.Value, @core.ReflectError],
    ),
  ] = [
    (@core.KindMismatch, [], fn(session) { session.structure(event, []) }),
    (@core.KindMismatch, [], fn(session) { session.enum_unit(record, 1) }),
    (@core.UnknownCase, [], fn(session) { session.enum_unit(event, 99) }),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Case(2)],
      fn(session) { session.enum_unit(event, 2) },
    ),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Case(2), @core.PathSegment::Index(0)],
      fn(session) { session.enum_tuple(event, 2, [@core.Value::bool(true)]) },
    ),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Case(3), @core.PathSegment::Field(4)],
      fn(session) {
        session.enum_named(event, 3, [(4, @core.Value::bool(true))])
      },
    ),
    (@core.KindMismatch, [], fn(session) { session.array(int_ref(), []) }),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Index(0)],
      fn(session) { session.array(array_type, [@core.Value::bool(true)]) },
    ),
    (@core.KindMismatch, [], fn(session) { session.none(int_ref()) }),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Index(0)],
      fn(session) { session.some(option_type, @core.Value::bool(true)) },
    ),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Index(0)],
      fn(session) { session.ok(result_type, @core.Value::bool(true)) },
    ),
    (
      @core.TypeMismatch,
      [@core.PathSegment::Index(0)],
      fn(session) { session.err(result_type, @core.Value::bool(true)) },
    ),
  ]
  let registry = expect_ok(@registry.RegistryBuilder::new().freeze())
  for (code, child_path, factory) in cases {
    let adapter = @access.Adapter::new(int_ref(), fn(_ : Unit, session) {
      factory(session.field(7))
    })
    let path = [@core.PathSegment::Field(7)]
    for segment in child_path {
      path.push(segment)
    }
    assert_true(
      snapshot_error(
        @access.snapshot(
          adapter,
          (),
          registry,
          @access.SnapshotLimits::default(),
        ),
        code,
        path,
      ),
    )
  }
}

///|
test "RF-VAL-01 walker observes every public payload with case wrappers and repeated visits" {
  let scalar = @core.Value::int(7)
  let unit = @core.Value::unit()
  let array_type = snapshot_array_ref(int_ref())
  let option_type = snapshot_option_ref(int_ref())
  let result_type = snapshot_result_ref(int_ref(), int_ref())
  let record = expect_ok(
    @core.TypeDesc::structure(metadata_ref("WalkRecord", []), 0, [
      metadata_field(7, "count"),
    ]),
  )
  let event = expect_ok(
    @core.TypeDesc::enumeration(metadata_ref("WalkEvent", []), 0, [
      metadata_case(1, "Unit", @core.CasePayload::unit()),
      metadata_case(
        2,
        "Tuple",
        expect_ok(@core.CasePayload::tuple([int_ref()])),
      ),
      metadata_case(
        3,
        "Named",
        expect_ok(@core.CasePayload::named([metadata_field(7, "count")])),
      ),
      metadata_case(4, "EmptyNamed", expect_ok(@core.CasePayload::named([]))),
    ]),
  )
  let cases : Array[(@core.Value, Array[Array[@core.PathSegment]])] = [
    (unit, [[]]),
    (
      expect_ok(@core.Value::structure(record, [(7, scalar)])),
      [[], [@core.PathSegment::Field(7)]],
    ),
    (expect_ok(@core.Value::enum_unit(event, 1)), [[]]),
    (
      expect_ok(@core.Value::enum_tuple(event, 2, [scalar])),
      [[], [@core.PathSegment::Case(2), @core.PathSegment::Index(0)]],
    ),
    (
      expect_ok(@core.Value::enum_named(event, 3, [(7, scalar)])),
      [[], [@core.PathSegment::Case(3), @core.PathSegment::Field(7)]],
    ),
    (expect_ok(@core.Value::enum_named(event, 4, [])), [[]]),
    (
      expect_ok(@core.Value::array(array_type, [scalar, scalar])),
      [[], [@core.PathSegment::Index(0)], [@core.PathSegment::Index(1)]],
    ),
    (expect_ok(@core.Value::none(option_type)), [[]]),
    (
      expect_ok(@core.Value::some(option_type, scalar)),
      [[], [@core.PathSegment::Index(0)]],
    ),
    (
      expect_ok(@core.Value::ok(result_type, scalar)),
      [[], [@core.PathSegment::Index(0)]],
    ),
    (
      expect_ok(@core.Value::err(result_type, scalar)),
      [[], [@core.PathSegment::Index(0)]],
    ),
  ]
  for (value, expected_paths) in cases {
    let enters : Array[Array[@core.PathSegment]] = []
    let leaves : Array[Array[@core.PathSegment]] = []
    let depths : Array[Int32] = []
    let visitor = @access.ValueVisitor::new(
      fn(_, _, path, depth) {
        enters.push(path)
        depths.push(depth)
        Ok(())
      },
      fn(_, _, path, _) {
        leaves.push(path)
        Ok(())
      },
    )
    assert_true(
      @access.walk(
        value,
        visitor,
        expect_ok(@access.WalkLimits::new(1, expected_paths.length())),
      ) ==
      @access.Completed,
    )
    assert_eq(enters, expected_paths)
    assert_eq(leaves.length(), expected_paths.length())
    assert_eq(leaves[leaves.length() - 1], [])
    assert_eq(depths[0], 0)
    for index = 1; index < expected_paths.length(); index = index + 1 {
      assert_eq(depths[index], 1)
      assert_eq(leaves[index - 1], expected_paths[index])
    }
  }
}

///|
test "RF-ID-01 public canonical graph and normalization budgets accept exact bounds" {
  let leaf = int_ref()
  let nodes : Array[@core.TypeRef] = []
  for index in 0..<9999 {
    nodes.push(metadata_ref("BudgetLeaf\{index}", []))
  }
  let exact_nodes = metadata_ref("NodeBudget", nodes)
  assert_eq(exact_nodes.args().length(), 9999)
  assert_true(exact_nodes.args()[9998] == metadata_ref("BudgetLeaf9998", []))
  nodes.push(metadata_ref("BudgetLeaf9999", []))
  assert_true(
    snapshot_error(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("test.metadata", "NodeBudget", 1)),
        nodes,
      ),
      @core.LimitExceeded,
      [],
    ),
  )
  let edges : Array[@core.TypeRef] = []
  for index in 0..<9 {
    edges.push(metadata_ref("Wide\{index}", Array::make(10000, leaf)))
  }
  edges.push(metadata_ref("WideLast", Array::make(9990, leaf)))
  let exact_edges = metadata_ref("EdgeBudget", edges)
  assert_eq(exact_edges.args().length(), 10)
  assert_eq(exact_edges.args()[9].args().length(), 9990)
  edges[9] = metadata_ref("WideLast", Array::make(9991, leaf))
  assert_true(
    snapshot_error(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("test.metadata", "EdgeBudget", 1)),
        edges,
      ),
      @core.LimitExceeded,
      [],
    ),
  )
  let wide = metadata_ref("WorkWide", Array::make(10000, leaf))
  let work = Array::make(99, wide)
  for _ in 0..<4851 {
    work.push(leaf)
  }
  let exact_work = metadata_ref("WorkBudget", work)
  assert_eq(exact_work.args().length(), 4950)
  work[0] = metadata_ref("WorkNarrower", Array::make(9999, leaf))
  work.push(leaf)
  assert_true(
    snapshot_error(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("test.metadata", "WorkBudget", 1)),
        work,
      ),
      @core.LimitExceeded,
      [],
    ),
  )
  assert_eq(exact_work.args().length(), 4950)
  assert_eq(exact_nodes.args().length(), 9999)
  assert_eq(exact_edges.args()[9].args().length(), 9990)
}
