///|
test "tag_rank injectivity and range" {
  let tags : Array[@order.BuiltinTagKind] = [
    Unit,
    Bool,
    Int,
    Int64,
    Double,
    String,
    Array,
    Option,
    Result,
  ]
  for i, a in tags {
    assert_eq(@order.tag_rank(a), i)
    for b in tags {
      assert_true(@order.tag_rank_injective(a, b))
    }
  }
}

///|
test "comparison reflexivity and antisymmetry" {
  assert_true(@order.compare_int32_reflexive(42))
  assert_true(@order.compare_int32_antisymmetric(10, 20))
  assert_true(@order.compare_int32_antisymmetric(20, 10))
  assert_true(@order.compare_step_reflexive())
  assert_true(@order.compare_step_antisymmetric(-1, 1))
  assert_true(@order.compare_step_antisymmetric(0, 1))
  assert_true(@order.compare_builtin_presence_antisymmetric(true, false, 0, 0))
  assert_true(@order.compare_builtin_presence_antisymmetric(true, true, -1, 0))
  assert_true(@order.compare_builtin_presence_antisymmetric(false, false, 0, 1))
}

///|
test "graph limits bounds" {
  assert_true(@order.valid_graph_limits(0, 0))
  assert_true(@order.valid_graph_limits(10000, 100000))
  assert_false(@order.valid_graph_limits(-1, 0))
  assert_false(@order.valid_graph_limits(10001, 0))
  assert_false(@order.valid_graph_limits(0, -1))
  assert_false(@order.valid_graph_limits(0, 100001))
}
