///|
test "child summaries count occurrences and preserve the deeper branch" {
  assert_eq(@summary.append_child(1, 0, 1, 0), @summary.Accepted(2, 1))
  assert_eq(@summary.append_child(4, 3, 2, 0), @summary.Accepted(6, 3))
  assert_eq(@summary.append_child(4, 3, 2, 5), @summary.Accepted(6, 6))
  let first = @summary.append_child(1, 0, 3, 1)
  assert_eq(first, @summary.Accepted(4, 2))
  match first {
    @summary.Accepted(nodes, depth) =>
      assert_eq(
        @summary.append_child(nodes, depth, 3, 1),
        @summary.Accepted(7, 2),
      )
    @summary.Rejected => abort("valid child must be accepted")
  }
}

///|
test "child summaries accept inclusive bounds and reject before addition" {
  assert_eq(
    @summary.append_child(1, 0, 99999, 63),
    @summary.Accepted(100000, 64),
  )
  assert_eq(
    @summary.append_child(99999, 64, 1, 0),
    @summary.Accepted(100000, 64),
  )
  assert_eq(@summary.append_child(1, 0, 100000, 0), @summary.Rejected)
  assert_eq(@summary.append_child(100000, 0, 1, 0), @summary.Rejected)
  assert_eq(@summary.append_child(1, 0, 1, 64), @summary.Rejected)
}

///|
test "identity and value decision kernels preserve caller branch semantics" {
  assert_eq(@summary.label_family_equal(true, true), true)
  assert_eq(@summary.label_family_equal(false, false), true)
  assert_eq(@summary.label_family_equal(true, false), false)
  assert_eq(@summary.label_family_equal(false, true), false)
  assert_eq(@summary.builtin_arity(false, false), 0)
  assert_eq(@summary.builtin_arity(true, false), 1)
  assert_eq(@summary.builtin_arity(false, true), 2)
  assert_eq(@summary.result_slot(false), 0)
  assert_eq(@summary.result_slot(true), 1)
  assert_eq(
    @summary.check_child(false, 100000, 64, 100000, 64),
    @summary.TypeMismatch,
  )
  assert_eq(
    @summary.check_child(true, 100000, 64, 1, 0),
    @summary.LimitExceeded,
  )
  assert_eq(
    @summary.check_child(true, 1, 0, 99999, 63),
    @summary.Accepted(100000, 64),
  )
}
