///|
test "closed builtin and named keys isolate arguments and preserve structural identity" {
  let int = @identity.builtin("Int", [])
  let string = @identity.builtin("String", [])
  let args = [int, string]
  let result = @identity.builtin("Result", args)
  let pair = @identity.named("test.eq", "Pair", 2, args)
  let keys : Map[@identity.TypeRef, String] = Map([
    (result, "result"),
    (pair, "pair"),
  ])
  args[0] = string
  args.clear()
  assert_eq(result.form, "builtin")
  assert_eq(result.tag, "Result")
  assert_eq(result.ns, "")
  assert_eq(result.name, "")
  assert_eq(result.schema_version, 0)
  assert_eq(result.args.length(), 2)
  assert_true(result.args[0] == int && result.args[1] == string)
  assert_eq(pair.form, "named")
  assert_eq(pair.tag, "")
  assert_eq(pair.ns, "test.eq")
  assert_eq(pair.name, "Pair")
  assert_eq(pair.schema_version, 2)
  assert_true(pair.args[0] == int && pair.args[1] == string)
  assert_eq(
    keys.get(@identity.builtin("Result", [int, string])),
    Some("result"),
  )
  assert_eq(
    keys.get(@identity.named("test.eq", "Pair", 2, [int, string])),
    Some("pair"),
  )
  assert_eq(
    keys.get(@identity.named("test.eq", "Pair", 2, [string, int])),
    None,
  )
}

///|
test "structural type identity limit is exactly 64 argument edges" {
  let leaf = @identity.builtin("Int", [])
  assert_true(@identity.is_within_depth_limit(leaf))
  let mut nested = leaf
  for _ in 0..<63 {
    nested = @identity.builtin("Array", [nested])
  }
  let at_limit = @identity.builtin("Result", [leaf, nested])
  assert_true(@identity.is_within_depth_limit(at_limit))
  assert_false(
    @identity.is_within_depth_limit(
      @identity.builtin("Result", [leaf, at_limit]),
    ),
  )
  assert_false(
    @identity.is_within_depth_limit(
      @identity.named("test.eq", "Pair", 1, [at_limit, leaf]),
    ),
  )
  assert_true(@identity.is_within_depth_limit(at_limit))
}
