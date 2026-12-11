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
