///|
test "finite generator proof transitions" {
  assert_eq(@proof.compare_rank(0, 9), -1)
  assert_eq(@proof.compare_rank(4, 4), 0)
  assert_eq(@proof.compare_rank(9, 0), 1)
  for left in 0..<=10 {
    for right in 0..<=10 {
      assert_eq(@proof.compare_rank(left, right), left.compare(right))
    }
  }
}
