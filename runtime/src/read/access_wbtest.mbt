///|
test "snapshot and walk limits only tighten the frozen bounds" {
  ignore(
    match SnapshotLimits::new(64, 100000, 10000, 1048576) {
      Ok(_) => ()
      Err(_) => abort("exact frozen limits must be accepted")
    },
  )
  for
    limits in [
      SnapshotLimits::new(-1, 1, 1, 1),
      SnapshotLimits::new(65, 1, 1, 1),
      SnapshotLimits::new(1, 100001, 1, 1),
      SnapshotLimits::new(1, 1, 10001, 1),
      SnapshotLimits::new(1, 1, 1, 1048577),
    ] {
    match limits {
      Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      Ok(_) => abort("limits outside frozen bounds must fail")
    }
  }
  let defaults = SnapshotLimits::default()
  assert_eq(defaults.max_depth(), 64)
  assert_eq(defaults.max_nodes(), 100000)
  assert_eq(defaults.max_children(), 10000)
  assert_eq(defaults.max_text_bytes(), 1048576)
  match WalkLimits::new(-1, 0) {
    Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    Ok(_) => abort("negative walk depth must fail")
  }
  match WalkLimits::new(0, -1) {
    Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    Ok(_) => abort("negative walk visits must fail")
  }
}

///|
test "snapshot context descend checks depth before recursion" {
  let limits = match SnapshotLimits::new(1, 10, 10, 10) {
    Ok(value) => value
    Err(_) => abort("limits")
  }
  let root = snapshot_session(limits, [])
  assert_eq(root.depth(), 0)
  let child = match root.descend(@core.PathSegment::Index(0)) {
    Ok(value) => value
    Err(_) => abort("first child")
  }
  assert_eq(child.depth(), 1)
  assert_eq(child.path(), [@core.PathSegment::Index(0)])
  match child.descend(@core.PathSegment::Index(1)) {
    Err(error) => {
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      assert_eq(error.path(), [
        @core.PathSegment::Index(0),
        @core.PathSegment::Index(1),
      ])
    }
    Ok(_) => abort("depth two must fail")
  }
  let path_only = child.case(3).field(4).index(5)
  assert_eq(path_only.depth(), 1)
  assert_eq(path_only.path(), [
    @core.PathSegment::Index(0),
    @core.PathSegment::Case(3),
    @core.PathSegment::Field(4),
    @core.PathSegment::Index(5),
  ])
}

///|
test "walker limits default and budget errors are distinguishable" {
  let defaults = WalkLimits::default()
  assert_eq(defaults.max_depth(), 64)
  assert_eq(defaults.max_visits(), 100000)
  let value = @core.Value::int(1)
  let visitor = ValueVisitor::new(
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
  )
  let zero = match WalkLimits::new(64, 0) {
    Ok(value) => value
    Err(_) => abort("limits")
  }
  match walk(value, visitor, zero) {
    WalkerError(error) =>
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    _ => abort("zero visits must fail")
  }
  let stopping = ValueVisitor::new(
    fn(_value, _type_ref, _path, _depth) {
      Err(@core.ReflectError::new(@core.ErrorCode::UnsupportedType, []))
    },
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
  )
  match walk(value, stopping, WalkLimits::default()) {
    VisitorError(error) =>
      assert_eq(error.code(), @core.ErrorCode::UnsupportedType)
    _ => abort("visitor errors must stay distinguishable")
  }
}

///|
test "shared node reservations are idempotent and bounded by the session" {
  let limits = SnapshotLimits::new(64, 3, 10000, 1048576).unwrap()
  let root = snapshot_session(limits, [])
  let first = root.descend(@core.PathSegment::Index(0)).unwrap()
  assert_eq(root.context.nodes_used(), 2)
  ignore(first.int(1).unwrap())
  ignore(root.index(0).int(1).unwrap())
  assert_eq(root.context.nodes_used(), 2)
  let second = root.index(1)
  ignore(second.int(2).unwrap())
  assert_eq(root.context.nodes_used(), 3)
  let before = root.context.nodes_used()
  match root.descend(@core.PathSegment::Index(2)) {
    Err(error) => {
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      assert_eq(error.path(), [@core.PathSegment::Index(2)])
    }
    Ok(_) => abort("node reservation must reject before descent")
  }
  assert_eq(root.context.nodes_used(), before)
  assert_eq(root.positions.length(), 4)
}

///|
test "public budget transitions preserve counters on inclusive failures" {
  let limits = SnapshotLimits::new(1, 2, 1, 4).unwrap()
  let context = SnapshotContext::new(limits)
  assert_eq(context.nodes_used(), 0)
  assert_eq(context.remaining_nodes(), 2)

  context.take_node([]).unwrap()
  assert_eq(context.nodes_used(), 1)
  assert_eq(context.remaining_nodes(), 1)
  context.take_node([@core.PathSegment::Index(0)]).unwrap()
  assert_eq(context.nodes_used(), 2)
  assert_eq(context.remaining_nodes(), 0)

  match context.take_node([@core.PathSegment::Index(1)]) {
    Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    Ok(_) => abort("node charge beyond the inclusive bound must fail")
  }
  assert_eq(context.nodes_used(), 2)
  assert_eq(context.remaining_nodes(), 0)

  context.enter([@core.PathSegment::Index(0)]).unwrap()
  assert_eq(context.depth(), 1)
  match context.enter([@core.PathSegment::Index(1)]) {
    Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    Ok(_) => abort("recursive entry beyond the inclusive bound must fail")
  }
  assert_eq(context.depth(), 1)
  context.leave()
  context.leave()
  assert_eq(context.depth(), 0)
}
