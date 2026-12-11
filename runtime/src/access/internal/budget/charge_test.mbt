///|
test "inclusive charges reject signed extremes without changing the input" {
  assert_eq(@budget.charge(0, 0, 0), 0)
  assert_eq(@budget.charge(0, 1, 0), -1)
  assert_eq(@budget.charge(99999, 1, 100000), 100000)
  assert_eq(@budget.charge(100000, 0, 100000), 100000)
  assert_eq(@budget.charge(100000, 1, 100000), -1)
  assert_eq(@budget.charge(0, 2147483647, 100000), -1)
  assert_eq(@budget.charge(100000, -2147483648, 100000), -1)
  assert_eq(@budget.charge(0, -1, 100000), -1)
}

///|
test "depth transitions stop before entering the child and leave clamps root" {
  assert_eq(@budget.enter(0, 0), -1)
  assert_eq(@budget.enter(0, 1), 1)
  assert_eq(@budget.enter(63, 64), 64)
  assert_eq(@budget.enter(64, 64), -1)
  assert_eq(@budget.leave(64), 63)
  assert_eq(@budget.leave(1), 0)
  assert_eq(@budget.leave(0), 0)
}
