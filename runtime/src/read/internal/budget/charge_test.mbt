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

///|
test "real shared counters preserve both cells across signed charges and depth transitions" {
  let counters = @budget.Counters::new(100000, 64)
  let shared_counters = counters
  let independent = @budget.Counters::new(100000, 64)
  assert_eq(counters.remaining(), 100000)
  assert_eq(shared_counters.take(100000, 0, 0), true)
  for _ in 0..<64 {
    assert_eq(shared_counters.enter(100000, counters.depth()), true)
  }
  assert_eq(counters.nodes(), 100000)
  assert_eq(counters.depth(), 64)
  assert_eq(counters.remaining(), 0)
  assert_eq(shared_counters.take(1, 100000, 64), false)
  assert_eq(shared_counters.take(-2147483648, 100000, 64), false)
  assert_eq(shared_counters.take(2147483647, 100000, 64), false)
  assert_eq(shared_counters.take(0, 100000, 64), true)
  assert_eq(shared_counters.enter(100000, 64), false)
  assert_eq(counters.nodes(), 100000)
  assert_eq(counters.depth(), 64)
  shared_counters.leave(100000, 64)
  assert_eq(counters.depth(), 63)
  assert_eq(counters.nodes(), 100000)
  assert_eq(independent.depth(), 0)
  assert_eq(independent.nodes(), 0)
  assert_eq(independent.remaining(), 100000)
  let zero = @budget.Counters::new(0, 0)
  assert_eq(zero.take(0, 0, 0), true)
  assert_eq(zero.take(1, 0, 0), false)
  assert_eq(zero.enter(0, 0), false)
  zero.leave(0, 0)
  assert_eq(zero.nodes(), 0)
  assert_eq(zero.depth(), 0)
}
