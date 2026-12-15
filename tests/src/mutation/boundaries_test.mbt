///|
test "W-06 256 independent replacements commit and 257 fail before copying" {
  let s = schema()
  let (writer, grant) = owner(s)
  let source = { ..user(), labels: Array::make(257, "original"), }
  let edits = Array::makei(256, i => {
    edit([@core.Field(2), @core.Index(i)], string("item\{i}"))
  })
  let result = @write.rebuild(
    writer,
    source,
    grant,
    edits,
    s.registry,
    bounds(),
  ).unwrap()
  for i in 0..<256 {
    assert_eq(result.labels[i], "item\{i}")
  }
  assert_eq(result.labels[256], "original")
  edits.push(edit([@core.Field(2), @core.Index(256)], string("last")))
  expect_failure(
    @write.rebuild(writer, source, grant, edits, s.registry, bounds()),
    @write.LimitExceeded,
    [],
    None,
  )
  assert_eq(source.labels, Array::make(257, "original"))
}

///|
test "W-06 default object and collection bounds count each private shared row" {
  let s = schema()
  let (writer, grant) = owner(s)
  let shared = Array::make(10000, "v")
  let rows = Array::make(9, shared)
  let last = Array::make(9985, "v")
  rows.push(last)
  // Root, name, labels, delivery and private array, then 10 rows and 99985
  // leaves. Both copies and the one scalar edit cost 200001 work nodes.
  let source = { ..user(), labels: [], delivery: Collect, secret_token: rows, }
  let request = [edit([@core.Field(1)], string("Bo"))]
  let run = fn(limits) {
    @write.rebuild(writer, source, grant, request, s.registry, limits)
  }
  let result = run(bounds(work=200001)).unwrap()
  assert_eq(result.display_name, "Bo")
  assert_eq(result.secret_token[9].length(), 9985)
  result.secret_token[0][9999] = "changed"
  assert_eq(result.secret_token[1][9999], "v")
  assert_eq(shared[9999], "v")
  expect_failure(run(bounds(work=200000)), @write.LimitExceeded, [], None)
  last.push("extra")
  expect_failure(run(bounds()), @write.LimitExceeded, [], None)
  rows.clear()
  rows.push(shared)
  shared.push("extra")
  expect_failure(run(bounds()), @write.LimitExceeded, [], None)
  assert_eq(source.display_name, "Ada")
  ignore(shared.pop())
  assert_eq(run(bounds()).unwrap().secret_token[0].length(), 10000)
}

///|
test "W-06 disjoint edits can replace all 99999 non-root nodes in one transaction" {
  let integer = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let row = @core.TypeRef::builtin(@core.Array, [integer]).unwrap()
  let matrix = @core.TypeRef::builtin(@core.Array, [row]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch_with_roots([], [matrix]).unwrap()
  let registry = builder.freeze().unwrap()
  let reader = @access.Adapter::new(matrix, fn(rows, root) {
    root.array(matrix, rows)
  })
  let (writer, grant) = @write.Rebuilder::new(
    reader,
    fn(_, _) { true },
    fn(rows, root) {
      try {
        checked(root.check_children(rows.length()))
        let copy = []
        for i, row in rows {
          let context = checked(root.descend(Some(@core.Index(i))))
          let width = row.node_count() - 1
          checked(context.check_children(width))
          for j in 0..<width {
            ignore(checked(context.descend(Some(@core.Index(j)))))
          }
          // The row is already an immutable Array[Int] Value.
          copy.push(row)
        }
        Ok(copy)
      } catch {
        SamplingFailure(error) => Err(error)
      }
    },
    fn(rows, request) {
      guard request.path() is [@core.Index(i)] else {
        return Err(@write.Unsupported)
      }
      rows[i] = request.replacement()
      Ok(rows)
    },
    fn(_) -> Result[Unit, (String, Array[@core.PathSegment])] { Ok(()) },
  )
  let make_rows = fn(n) {
    let value = @core.Value::int(n)
    let full = @core.Value::array(row, Array::make(10000, value)).unwrap()
    let rows = Array::make(9, full)
    rows.push(@core.Value::array(row, Array::make(9989, value)).unwrap())
    rows
  }
  let source = make_rows(0)
  let replacements = make_rows(1)
  let requests = Array::makei(10, i => edit([@core.Index(i)], replacements[i]))
  let run = fn(work) {
    @write.rebuild(writer, source, grant, requests, registry, bounds(work~))
  }
  expect_failure(
    run(299998),
    @write.LimitExceeded,
    [@core.Index(9), @core.Index(9988)],
    None,
  )
  let result = run(299999).unwrap()
  for i in 0..<10 {
    assert_eq(result[i].get_index(0).unwrap().as_int(), Ok(1))
    assert_eq(source[i].get_index(0).unwrap().as_int(), Ok(0))
  }
}

///|
test "W-06 default text limit counts UTF-8 in public and hidden copies" {
  let s = schema()
  let (writer, grant) = owner(s)
  let exact = "é".repeat(524288)
  let secret = [exact]
  let source = { ..user(), secret_token: [secret], }
  let request = [edit([@core.Field(1)], string(exact))]
  let run = fn(user) {
    @write.rebuild(writer, user, grant, request, s.registry, bounds())
  }
  let result = run(source).unwrap()
  assert_true(result.display_name == exact)
  assert_true(result.secret_token[0][0] == exact)
  let excess = exact + "!"
  secret[0] = excess
  expect_failure(run(source), @write.LimitExceeded, [], None)
  expect_failure(
    run({ ..source, display_name: excess, }),
    @write.LimitExceeded,
    [@core.Field(1)],
    None,
  )
  assert_true(result.secret_token[0][0] == exact)
  assert_eq(source.display_name, "Ada")
}

///|
fn nested_enum(desc : @core.TypeDesc, payload : @core.Value) -> @core.Value {
  let mut value = payload
  for _ in 0..<64 {
    value = @core.Value::enum_tuple(desc, 2, [value]).unwrap()
  }
  value
}

///|
test "W-06 64 enum payload levels use 128 authorized path segments" {
  let identity = named("Nested")
  let desc = @core.TypeDesc::enumeration(identity, 0, [
    @core.CaseDesc::new(1, "Empty", @core.CasePayload::unit()).unwrap(),
    @core.CaseDesc::new(
      2,
      "Next",
      @core.CasePayload::tuple([identity]).unwrap(),
    ).unwrap(),
    @core.CaseDesc::new(3, "Changed", @core.CasePayload::unit()).unwrap(),
  ]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([desc]).unwrap()
  let registry = builder.freeze().unwrap()
  let path = []
  for _ in 0..<64 {
    path.push(@core.PathSegment::Case(2))
    path.push(@core.Index(0))
  }
  let original = nested_enum(desc, @core.Value::enum_unit(desc, 1).unwrap())
  let requested = edit(path, @core.Value::enum_unit(desc, 3).unwrap())
  let reader = @access.Adapter::new(identity, fn(value : @core.Value, _) {
    Ok(value)
  })
  let (writer, grant) = @write.Rebuilder::new(
    reader,
    fn(_, _) { true },
    fn(value, root) {
      try {
        let mut context = root
        for _ in 0..<64 {
          checked(context.check_children(1))
          context = checked(
            checked(context.case(2)).descend(Some(@core.Index(0))),
          )
        }
        Ok(value)
      } catch {
        SamplingFailure(error) => Err(error)
      }
    },
    fn(_, request) { Ok(nested_enum(desc, request.replacement())) },
    fn(_) -> Result[Unit, (String, Array[@core.PathSegment])] { Ok(()) },
  )
  let result = @write.rebuild(
    writer,
    original,
    grant,
    [requested],
    registry,
    bounds(work=131, nodes=65),
  ).unwrap()
  let mut leaf = result
  for _ in 0..<64 {
    assert_eq(leaf.case_id(), Ok(2))
    leaf = leaf.get_index(0).unwrap()
  }
  assert_eq(leaf.case_id(), Ok(3))
  expect_failure(
    @write.rebuild(
      writer,
      original,
      grant,
      [requested],
      registry,
      bounds(path=127),
    ),
    @write.LimitExceeded,
    [],
    Some(0),
  )
}

///|
test "W-02 W-06 shared Result branches reject a hidden error suffix without expanding every route" {
  let left = named("Left")
  let right = named("Right")
  let either = @core.TypeRef::builtin(@core.Result, [left, right]).unwrap()
  let link = @core.FieldDesc::new(1, "link", either).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder
  .add_batch([
    @core.TypeDesc::structure(left, 0, [link]).unwrap(),
    @core.TypeDesc::structure(right, 0, [link]).unwrap(),
  ])
  .unwrap()
  let registry = builder.freeze().unwrap()
  let path = []
  for _ in 0..<32 {
    path.push(@core.PathSegment::Index(0))
    path.push(@core.Field(1))
  }
  path.push(@core.Field(777))
  let reader = @access.Adapter::new(either, fn(_ : Unit, _) {
    Err(@core.ReflectError::new(@core.UnsupportedType, path))
  })
  let (writer, grant) = @write.Rebuilder::new(
    reader,
    fn(_, _) { true },
    fn(value, _) { Ok(value) },
    fn(value, _) { Ok(value) },
    fn(_) -> Result[Unit, (String, Array[@core.PathSegment])] { Ok(()) },
  )
  let request = [edit([@core.Index(0)], @core.Value::unit())]
  expect_failure(
    @write.rebuild(writer, (), grant, request, registry, bounds()),
    @write.InvalidAdapter,
    [],
    None,
  )
}
