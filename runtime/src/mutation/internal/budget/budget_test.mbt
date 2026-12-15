///|
test "valid_rebuild_limits and valid_full_limits enforce inclusive bounds" {
  assert_true(@budget.valid_rebuild_limits(0, 0, 0))
  assert_true(@budget.valid_rebuild_limits(256, 128, 1000000))
  assert_false(@budget.valid_rebuild_limits(-1, 128, 1000000))
  assert_false(@budget.valid_rebuild_limits(257, 128, 1000000))
  assert_false(@budget.valid_rebuild_limits(256, -1, 1000000))
  assert_false(@budget.valid_rebuild_limits(256, 129, 1000000))
  assert_false(@budget.valid_rebuild_limits(256, 128, -1))
  assert_false(@budget.valid_rebuild_limits(256, 128, 1000001))

  assert_true(
    @budget.valid_full_limits(256, 128, 1000000, 64, 100000, 10000, 1048576),
  )
  assert_false(
    @budget.valid_full_limits(256, 128, 1000000, 65, 100000, 10000, 1048576),
  )
  assert_false(
    @budget.valid_full_limits(256, 128, 1000000, 64, 100001, 10000, 1048576),
  )
  assert_false(
    @budget.valid_full_limits(256, 128, 1000000, 64, 100000, 10001, 1048576),
  )
  assert_false(
    @budget.valid_full_limits(256, 128, 1000000, 64, 100000, 10000, 1048577),
  )
}

///|
test "path, children, and text bounds" {
  assert_true(@budget.valid_edit_path_length(0))
  assert_true(@budget.valid_edit_path_length(128))
  assert_false(@budget.valid_edit_path_length(-1))
  assert_false(@budget.valid_edit_path_length(129))

  assert_true(@budget.check_children(0, 10000))
  assert_true(@budget.check_children(10000, 10000))
  assert_false(@budget.check_children(-1, 10000))
  assert_false(@budget.check_children(10001, 10000))

  assert_true(@budget.check_text(0, 1048576))
  assert_true(@budget.check_text(1048576, 1048576))
  assert_false(@budget.check_text(-1, 1048576))
  assert_false(@budget.check_text(1048577, 1048576))
}

///|
test "charge_work, charge_used, and charge_copy_node" {
  assert_eq(@budget.charge_work(10, 1, 100), 9)
  assert_eq(@budget.charge_work(10, 10, 100), 0)
  assert_eq(@budget.charge_work(10, 11, 100), -1)
  assert_eq(@budget.charge_work(10, -1, 100), -1)

  assert_eq(@budget.charge_used(0, 1, 100), 1)
  assert_eq(@budget.charge_used(99, 1, 100), 100)
  assert_eq(@budget.charge_used(100, 1, 100), -1)
  assert_eq(@budget.charge_used(0, -1, 100), -1)

  assert_eq(@budget.charge_copy_node(0, 2, 0, 3), {
    ok: true,
    nodes_used: 1,
    work_used: 1,
  })
  assert_eq(@budget.charge_copy_node(2, 2, 0, 3), {
    ok: false,
    nodes_used: 2,
    work_used: 0,
  })
  assert_eq(@budget.charge_copy_node(0, 2, 3, 3), {
    ok: false,
    nodes_used: 0,
    work_used: 3,
  })
}

///|
test "descend and case_depth" {
  assert_eq(@budget.descend(0, 64), 1)
  assert_eq(@budget.descend(63, 64), 64)
  assert_eq(@budget.descend(64, 64), -1)
  assert_eq(@budget.descend(0, 0), -1)

  assert_eq(@budget.case_depth(0, 64), 0)
  assert_eq(@budget.case_depth(64, 64), 64)
}
