///|
test "generator identity equality and hashing preserve every ordered argument" {
  let resolve = fn(text : String) {
    @schema.resolve_schema(
      @schema.merge_schemas([@schema.parse_schema(text).unwrap()]).unwrap(),
    ).unwrap().roots[0]
  }
  let scalar = "{\"format_version\":1,\"namespace\":\"example.eq\",\"declarations\":[],\"roots\":[{\"builtin\":\"Int\"}]}"
  let int = resolve(scalar)
  let equal = resolve(scalar)
  let string = resolve(scalar.replace(old="Int", new="String"))
  assert_true(int == equal)
  assert_false(int == string)
  let values : Map[@schema.TypeRef, String] = Map([])
  values.set(int, "first")
  assert_eq(values.get(equal), Some("first"))
  assert_eq(values.get(string), None)
  let result = "{\"format_version\":1,\"namespace\":\"example.eq\",\"declarations\":[],\"roots\":[{\"builtin\":\"Result\",\"args\":[{\"builtin\":\"Int\"},{\"builtin\":\"String\"}]}]}"
  let ordered = resolve(result)
  let swapped = resolve(
    result
    .replace(old="\"Int\"", new="\"Temp\"")
    .replace(old="\"String\"", new="\"Int\"")
    .replace(old="\"Temp\"", new="\"String\""),
  )
  assert_false(ordered == swapped)
  values.set(ordered, "ordered")
  values.set(swapped, "swapped")
  assert_eq(values.get(resolve(result)), Some("ordered"))
  assert_eq(values.get(swapped), Some("swapped"))
  let named = "{\"format_version\":1,\"namespace\":\"example.eq\",\"declarations\":[{\"name\":\"Count\",\"schema_version\":1,\"parameters\":[],\"kind\":\"struct\",\"fields\":[]}],\"roots\":[{\"named\":{\"namespace\":\"example.eq\",\"name\":\"Count\",\"schema_version\":1}}]}"
  let first = resolve(named)
  let second = resolve(
    named.replace_all(old="schema_version\":1", new="schema_version\":2"),
  )
  let other_name = resolve(named.replace_all(old="Count", new="Other"))
  let other_namespace = resolve(
    named.replace_all(old="example.eq", new="other.eq"),
  )
  assert_false(first == int)
  assert_false(first == second)
  assert_false(first == other_name)
  assert_false(first == other_namespace)
  for item in [first, second, other_name, other_namespace] {
    values.set(item, @schema.type_ref_key(item))
    assert_eq(values.get(item), Some(@schema.type_ref_key(item)))
  }
  assert_eq(values.get(first), Some(@schema.type_ref_key(first)))
}
