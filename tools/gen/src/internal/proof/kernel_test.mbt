///|
test "finite generator proof transitions" {
  assert_eq(@proof.admit_instance(0, 1), 1)
  assert_eq(@proof.admit_instance(1, 1), -1)
  assert_eq(@proof.advance_instance_cursor(0, 1), 1)
  assert_eq(@proof.compare_rank(0, 9), -1)
  assert_eq(@proof.compare_rank(4, 4), 0)
  assert_eq(@proof.compare_rank(9, 0), 1)
  for left in 0..<=10 {
    for right in 0..<=10 {
      assert_eq(@proof.compare_rank(left, right), left.compare(right))
    }
  }
  assert_eq(@proof.advance_render_cursor(1, 2), 2)
}
