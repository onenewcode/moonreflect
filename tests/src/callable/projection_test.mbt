///|
fn matrix_adapter(
  row : @core.TypeRef,
  matrix : @core.TypeRef,
) -> @access.Adapter[Array[Array[Int32]]] {
  @access.Adapter::new(matrix, fn(source, session) {
    if session.check_children(source.length()) is Err(error) {
      return Err(error)
    }
    let rows = []
    for i, values in source {
      let child = match session.descend(@core.Index(i)) {
        Err(error) => return Err(error)
        Ok(child) => child
      }
      if child.check_children(values.length()) is Err(error) {
        return Err(error)
      }
      let items = []
      for j, number in values {
        let element = match child.descend(@core.Index(j)) {
          Err(error) => return Err(error)
          Ok(element) => element
        }
        match element.int(number) {
          Err(error) => return Err(error)
          Ok(value) => items.push(value)
        }
      }
      match child.array(row, items) {
        Err(error) => return Err(error)
        Ok(value) => rows.push(value)
      }
    }
    session.array(matrix, rows)
  })
}

///|
test "C-08 live service retains state while returned and rejected matrices detach both ways" {
  let row = @core.TypeRef::builtin(Array, [scalar(Int)]).unwrap()
  let matrix = @core.TypeRef::builtin(Array, [row]).unwrap()
  let adapter = matrix_adapter(row, matrix)
  let desc = @calls.CallableDesc::new(key("live"), [], matrix, matrix, None).unwrap()
  let shared = [1, 2]
  let source = [shared, shared]
  let denied = Ref(false)
  let (operation, binding) = @calls.Method::new(
    desc,
    @calls.ArgsCodec::new(),
    source,
    None,
    fn(data, _) { if denied.val { Err(data) } else { Ok(data) } },
    adapter,
    adapter,
  ).unwrap()
  let builder = @calls.CallRegistryBuilder::new()
  builder.add_batch([operation.bind(binding).unwrap().erase()]).unwrap()
  let (calls, owner) = builder.freeze(metadata([], [matrix])).unwrap()
  let grant = owner.grant([desc.key()])
  let first = @calls.Invoker::new(calls)
  let second = @calls.Invoker::new(calls)
  let value = returned(
    run(first, desc, grant, [], limits=budget(7, children=2, depth=2)).unwrap(),
  )
  shared[0] = 7
  denied.val = true
  let rejection = run(second, desc, grant, []).unwrap()
  guard rejection.outcome is BusinessFailure(problem, Execute) else {
    fail("expected rejection")
  }
  shared[0] = 9
  for (snapshot, expected) in [(value, 1), (problem, 7)] {
    let rows = snapshot.items().unwrap()
    rows[0].items().unwrap().clear()
    rows.clear()
    for i in 0..<2 {
      assert_eq(
        snapshot.get_index(i).unwrap().get_index(0).unwrap().as_int(),
        Ok(expected),
      )
    }
    assert_eq(source, [[9, 2], [9, 2]])
  }
  denied.val = false
  failure(
    run(first, desc, grant, [], limits=budget(7, children=1)),
    LimitExceeded,
    Return,
    execution=Entered,
  )
  failure(
    run(first, desc, grant, [], limits=budget(7, depth=1)),
    LimitExceeded,
    Return,
    execution=Entered,
    path=[Index(0), Index(0)],
  )
  failure(
    run(first, desc, grant, [], limits=budget(6)),
    LimitExceeded,
    Return,
    execution=Entered,
    path=[Index(1), Index(1)],
  )
  let fresh = returned(run(first, desc, grant, []).unwrap())
  assert_eq(fresh.get_index(0).unwrap().get_index(0).unwrap().as_int(), Ok(9))
}

///|
fn identity_entry(
  desc : @calls.CallableDesc,
  schema : @core.TypeRef,
) -> @calls.CallableEntry {
  let codec : @calls.ArgsCodec[@core.Value, String] = @calls.ArgsCodec::new()
    .append(schema, fn(input) { Ok(input) }, fn(_, input) { input })
    .unwrap()
  let projector = @access.Adapter::new(schema, fn(value : @core.Value, _) {
    Ok(value)
  })
  @calls.Callable::new(
    desc,
    codec,
    fn(value) { Ok(value) },
    projector,
    text_adapter(),
  )
  .unwrap()
  .erase()
}

///|
test "C-10 Option and both Result outputs preserve branch and nested value identity" {
  let choice = @core.TypeRef::builtin(Result, [scalar(Int64), scalar(String)]).unwrap()
  let option = @core.TypeRef::builtin(Option, [choice]).unwrap()
  let desc = signature("option_result", [option], option)
  let (invoker, grant) = make_invoker(
    identity_entry(desc, option),
    desc,
    metadata([], [option]),
  )
  let nothing = @core.Value::none(option).unwrap()
  let empty = returned(
    run(invoker, desc, grant, [nothing], limits=budget(2, depth=0)).unwrap(),
  )
  assert_true(empty.type_ref() == option)
  assert_true(empty.as_option() is Ok(None))
  let wide = @core.Value::int64(9007199254740993L)
  let message = @core.Value::string("rejected").unwrap()
  for
    i, branch in [
      @core.Value::ok(choice, wide),
      @core.Value::err(choice, message),
    ] {
    let input = @core.Value::some(option, branch.unwrap()).unwrap()
    let output = returned(
      run(invoker, desc, grant, [input], limits=budget(6, depth=2)).unwrap(),
    )
    let result = output.as_option().unwrap().unwrap()
    assert_true(result.type_ref() == choice)
    match (i, result.as_result().unwrap()) {
      (0, Ok(number)) => assert_eq(number.as_int64(), Ok(9007199254740993L))
      (1, Err(text)) => assert_eq(text.as_string(), Ok("rejected"))
      _ => fail("wrong Result branch")
    }
    failure(
      run(invoker, desc, grant, [input], limits=budget(5)),
      LimitExceeded,
      Return,
      execution=Entered,
    )
  }
}

///|
test "C-10 closed recursive enum, tuple payloads and Double special values round-trip" {
  let number = scalar(Double)
  let link = named("Chain", [number])
  let end = @core.CaseDesc::new(1, "End", @core.CasePayload::unit()).unwrap()
  let next = @core.CaseDesc::new(
    2,
    "Link",
    @core.CasePayload::tuple([number, link]).unwrap(),
  ).unwrap()
  let descriptor = @core.TypeDesc::enumeration(link, 1, [end, next]).unwrap()
  let registry = metadata([descriptor], [])
  let desc = signature("chain", [link], link)
  let (invoker, grant) = make_invoker(
    identity_entry(desc, link),
    desc,
    registry,
  )
  let mut chain = @core.Value::enum_unit(descriptor, 1).unwrap()
  for n in [-0.0, 1.0 / 0.0, -1.0 / 0.0, 0.0 / 0.0] {
    chain = @core.Value::enum_tuple(descriptor, 2, [
      @core.Value::double(n),
      chain,
    ]).unwrap()
  }
  let mut value = returned(
    run(invoker, desc, grant, [chain], limits=budget(18, depth=4, children=2)).unwrap(),
  )
  assert_true(value.type_ref() == link && value.type_ref().args() == [number])
  for i in 0..<4 {
    assert_eq(value.case_id(), Ok(2))
    let item = value.get_index(0).unwrap().as_double().unwrap()
    match i {
      0 => assert_true(item.is_nan())
      1 => assert_true(item.is_neg_inf())
      2 => assert_true(item.is_pos_inf())
      _ => assert_true((1.0 / item).is_neg_inf())
    }
    value = value.get_index(1).unwrap()
  }
  assert_eq(value.case_id(), Ok(1))
  failure(
    run(invoker, desc, grant, [chain], limits=budget(17)),
    LimitExceeded,
    Return,
    execution=Entered,
  )
  failure(
    run(invoker, desc, grant, [chain], limits=budget(18, depth=3)),
    LimitExceeded,
    Arguments,
    index=Some(0),
  )
  for _ in 4..<64 {
    chain = @core.Value::enum_tuple(descriptor, 2, [
      @core.Value::double(2.0),
      chain,
    ]).unwrap()
  }
  let deep = returned(run(invoker, desc, grant, [chain]).unwrap())
  assert_eq(deep.depth(), 64)
  failure(
    run(invoker, desc, grant, [chain], limits=budget(100000, depth=63)),
    LimitExceeded,
    Arguments,
    index=Some(0),
  )
}

///|
test "C-06 repeated matrix inputs and output consume every one of 100000 logical nodes" {
  let row = @core.TypeRef::builtin(Array, [scalar(Int)]).unwrap()
  let matrix = @core.TypeRef::builtin(Array, [row]).unwrap()
  let full = @core.Value::array(row, Array::make(10000, @core.Value::int(1))).unwrap()
  let partial = @core.Value::array(row, Array::make(9993, @core.Value::int(2))).unwrap()
  let half = @core.Value::array(matrix, [full, full, full, full, partial]).unwrap()
  assert_eq(half.node_count(), 49999)
  let desc = signature("count", [matrix, matrix], scalar(Int))
  let entry = count_entry("count", [matrix, matrix], count_codec(2, matrix))
  let (invoker, grant) = make_invoker(entry, desc, metadata([], [matrix]))
  let almost = @core.Value::array(row, Array::make(9994, @core.Value::int(2))).unwrap()
  let larger = @core.Value::array(matrix, [full, full, full, full, almost]).unwrap()
  assert_eq(larger.node_count(), 50000)
  assert_eq(
    returned(run(invoker, desc, grant, [half, larger]).unwrap()).as_int(),
    Ok(2),
  )
  failure(
    run(invoker, desc, grant, [larger, larger]),
    LimitExceeded,
    Return,
    execution=Entered,
  )
  failure(
    run(invoker, desc, grant, [larger, larger], limits=budget(99999)),
    LimitExceeded,
    Arguments,
    index=Some(1),
  )
  failure(
    run(
      invoker,
      desc,
      grant,
      [half, larger],
      limits=budget(100000, children=9999),
    ),
    LimitExceeded,
    Arguments,
    index=Some(0),
    path=[Index(0)],
  )
}

///|
test "C-06 each UTF-8 string has its own inclusive byte bound" {
  let text = scalar(String)
  let desc = signature("echo", [text], text)
  let (invoker, grant) = make_invoker(
    identity_entry(desc, text),
    desc,
    metadata([], []),
  )
  let source = "é".repeat(524288)
  let input = @core.Value::string(source).unwrap()
  let echoed = returned(
    run(invoker, desc, grant, [input], limits=budget(2)).unwrap(),
  )
  assert_true(echoed.as_string().unwrap() == source)
  failure(
    run(invoker, desc, grant, [input], limits=budget(2, bytes=1048575)),
    LimitExceeded,
    Arguments,
    index=Some(0),
  )
  let empty = @core.Value::string("").unwrap()
  assert_eq(
    returned(
      run(invoker, desc, grant, [empty], limits=budget(2, bytes=0)).unwrap(),
    ).as_string(),
    Ok(""),
  )
}
