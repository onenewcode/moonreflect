///|
test "registration commit is atomic at inclusive node and edge limits" {
  assert_eq(@transition.commit_add(false, 2, 3, 1, 2, 3, 5), 5)
  assert_eq(@transition.commit_add(false, 3, 3, 1, 0, 3, 5), -1)
  assert_eq(@transition.commit_add(false, 2, 5, 0, 1, 3, 5), -1)
  assert_eq(@transition.commit_add(true, 0, 0, 0, 0, 3, 5), -2)
}

///|
test "graph work-list reservations reject before mutation" {
  assert_eq(@transition.reserve_node(0, 1), 1)
  assert_eq(@transition.reserve_node(1, 1), -1)
  assert_eq(@transition.record_edges(4, 1, 5), 5)
  assert_eq(@transition.record_edges(5, 1, 5), -1)
}

///|
test "named edge resolution preserves error precedence" {
  assert_eq(@transition.resolve_named(true, false, false), -2)
  assert_eq(@transition.resolve_named(true, true, false), -1)
  assert_eq(@transition.resolve_named(false, false, true), 0)
}

///|
test "freeze commit is the only successful state transition" {
  assert_true(@transition.freeze_commit(false, true))
  assert_false(@transition.freeze_commit(false, false))
  assert_false(@transition.freeze_commit(true, true))
}
