///|
test "helper order rejects missing, duplicated, mismatched and unordered entries" {
  let keys : ReadOnlyArray[String] = ["c", "a", "b"]
  assert_true(helper_order(keys, [1, 2, 0], [2, 0, 1]))
  assert_false(helper_order(keys, [1, 2], [2, 0, 1]))
  assert_false(helper_order(keys, [1, 2, 2], [2, 0, 1]))
  assert_false(helper_order(keys, [1, 2, 0], [2, 1, 0]))
  assert_false(helper_order(keys, [1, 0, 2], [1, 0, 2]))
  assert_false(helper_order(keys, [1, 2, 3], [2, 0, 1]))
  assert_false(helper_order(keys, [1, 2, 0], [-1, 0, 1]))
}
