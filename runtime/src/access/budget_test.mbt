///|
test "RF-VAL-01 depth and node transitions share counters without sharing limits across contexts" {
  let limits = @access.SnapshotLimits::new(2, 2, 0, 0).unwrap()
  let context = @access.SnapshotContext::new(limits)
  let shared_context = context
  let fresh = @access.SnapshotContext::new(limits)
  let path = [@core.Field(1), @core.Case(2), @core.Index(3)]

  shared_context.take_node([]).unwrap()
  shared_context.enter(path).unwrap()
  assert_eq(context.nodes_used(), 1)
  assert_eq(context.remaining_nodes(), 1)
  assert_eq(context.depth(), 1)
  shared_context.take_node(path).unwrap()
  shared_context.enter(path).unwrap()

  for failure in [shared_context.enter(path), shared_context.take_node(path)] {
    let error = match failure {
      Err(error) => error
      Ok(_) => abort("the exact limit must reject its successor")
    }
    assert_eq(error.code(), @core.LimitExceeded)
    assert_eq(error.path(), path)
    error.path().clear()
    assert_eq(error.path(), path)
  }
  assert_eq(context.nodes_used(), 2)
  assert_eq(context.remaining_nodes(), 0)
  assert_eq(context.depth(), 2)
  shared_context.leave()
  assert_eq(context.depth(), 1)
  shared_context.leave()
  shared_context.leave()
  assert_eq(context.depth(), 0)
  assert_eq(context.nodes_used(), 2)
  assert_eq(context.remaining_nodes(), 0)
  assert_eq(fresh.nodes_used(), 0)
  assert_eq(fresh.remaining_nodes(), 2)
  assert_eq(fresh.depth(), 0)
  fresh.take_node([]).unwrap()
  assert_eq(fresh.nodes_used(), 1)
  assert_eq(context.nodes_used(), 2)
}
