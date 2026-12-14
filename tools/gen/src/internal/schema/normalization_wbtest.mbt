///|
test "canonical source checks require strict order and total coverage by original keys" {
  let keys : ReadOnlyArray[Int32] = [30, 10, 30, 20]
  assert_true(check_order(keys, [1, 3, 0], [2, 0, 2, 1]))
  assert_true(check_order(keys, [1, 3, 2], [2, 0, 2, 1]))
  assert_false(check_order(keys, [1, 0, 3], [1, 0, 1, 2]))
  assert_false(check_order(keys, [1, 3, 0, 2], [2, 0, 3, 1]))
  assert_false(check_order(keys, [1, 3], [0, 0, 1, 1]))
  assert_false(check_order(keys, [1, 3, 4], [2, 0, 2, 1]))
  assert_false(check_order(keys, [1, 3, 0], [2, 0, 2, -1]))
  assert_false(check_order(keys, [1, 3, 0], [2, 0, 2]))
}
