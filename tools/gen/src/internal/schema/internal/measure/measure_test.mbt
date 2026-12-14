///|
test "resolver measure inclusive instance budget and cursor" {
  assert_eq(@measure.admit_instance(0, 1), 1)
  assert_eq(@measure.admit_instance(1, 1), -1)
  assert_eq(@measure.admit_instance(10000, 10000), -1)
  assert_eq(@measure.advance_instance_cursor(0, 1), 1)
  assert_eq(@measure.advance_instance_cursor(9999, 10000), 10000)
  assert_eq(@measure.advance_type_depth(1), 2)
  assert_eq(@measure.advance_type_depth(64), 65)
}
