///|
fn count_codec(
  count : Int32,
  parameter : @core.TypeRef,
) -> @calls.ArgsCodec[Unit, String] {
  let mut codec : @calls.ArgsCodec[Unit, String] = @calls.ArgsCodec::new()
  for _ in 0..<count {
    codec = codec.append(parameter, fn(_) { Ok(()) }, fn(_, _) { () }).unwrap()
  }
  codec
}

///|
fn count_entry(
  name : String,
  inputs : Array[@core.TypeRef],
  codec : @calls.ArgsCodec[Unit, String],
) -> @calls.CallableEntry {
  @calls.Callable::new(
    signature(name, inputs, scalar(Int)),
    codec,
    fn(_) { Ok(inputs.length()) },
    int_adapter(),
    text_adapter(),
  )
  .unwrap()
  .erase()
}

///|
test "C-04 C-06 signatures are checked before callbacks and unknown positions block freeze" {
  let int_type = scalar(Int)
  let text = scalar(String)
  let registry = metadata([], [])
  let desc = signature("accept", [int_type], int_type)
  let count = Ref(0)
  let execute = fn(_ : Unit) -> Result[Int32, String] {
    count.val += 1
    Ok(1)
  }
  failure(
    @calls.Callable::new(
      desc,
      @calls.ArgsCodec::new(),
      execute,
      int_adapter(),
      text_adapter(),
    ),
    InvalidCallable,
    Registration,
  )
  failure(
    @calls.Callable::new(
      desc,
      count_codec(1, text),
      execute,
      int_adapter(),
      text_adapter(),
    ),
    InvalidCallable,
    Registration,
    index=Some(0),
  )
  let codec = count_codec(1, int_type)
  failure(
    @calls.Callable::new(
      signature("bad_result", [int_type], text),
      codec,
      execute,
      int_adapter(),
      text_adapter(),
    ),
    InvalidCallable,
    Registration,
  )
  let bad_business = @calls.CallableDesc::new(
    desc.key(),
    desc.parameters(),
    int_type,
    int_type,
    None,
  ).unwrap()
  failure(
    @calls.Callable::new(
      bad_business,
      codec,
      execute,
      int_adapter(),
      text_adapter(),
    ),
    InvalidCallable,
    Registration,
  )
  failure(
    @calls.Method::new(
      bad_business,
      codec,
      (),
      None,
      fn(_, _) { Ok(1) },
      int_adapter(),
      text_adapter(),
    ),
    InvalidCallable,
    Registration,
  )
  failure(
    @calls.Callable::new(
      signature("receiver", [int_type], int_type, receiver=Some(text)),
      codec,
      execute,
      int_adapter(),
      text_adapter(),
    ),
    InvalidCallable,
    Registration,
  )
  assert_eq(count.val, 0)
  let model = named("Model", [])
  let entry = count_entry("model", [model], count_codec(1, model))
  let builder = @calls.CallRegistryBuilder::new()
  builder.add_batch([entry]).unwrap()
  failure(builder.freeze(registry), UnknownType, Registration, index=Some(0))
  let other = count_entry("retry", [], @calls.ArgsCodec::new())
  builder.add_batch([other]).unwrap()
  let descriptor = @core.TypeDesc::structure(model, 0, []).unwrap()
  let fixed = metadata([descriptor], [])
  let (calls, authority) = builder.freeze(fixed).unwrap()
  let grant = authority.grant([key("model"), key("retry")])
  assert_true(
    calls.describe(key("model"), grant).unwrap().parameters()[0].type_ref() ==
    model,
  )
  assert_true(
    calls.describe(key("retry"), grant).unwrap().parameters().is_empty(),
  )
  failure(builder.add_batch([]), RegistryFrozen, Registration)
  failure(builder.freeze(registry), RegistryFrozen, Registration)
  let missing_output = signature("missing_result", [], model)
  let projector = @access.Adapter::new(model, fn(_ : Unit, session) {
    session.structure(descriptor, [])
  })
  let bound = @calls.Callable::new(
    missing_output,
    @calls.ArgsCodec::new(),
    fn(_) { Ok(()) },
    projector,
    text_adapter(),
  ).unwrap()
  let with_output = @calls.CallRegistryBuilder::new()
  with_output.add_batch([bound.erase()]).unwrap()
  failure(with_output.freeze(registry), UnknownType, Registration)
  assert_true(with_output.freeze(fixed) is Ok(_))
}

///|
test "C-06 duplicate batches and reference overflows preserve the entire open builder" {
  let first = count_entry("first", [], @calls.ArgsCodec::new())
  let second = count_entry("second", [], @calls.ArgsCodec::new())
  let third = count_entry("third", [], @calls.ArgsCodec::new())
  let builder = @calls.CallRegistryBuilder::with_limits(3, 6).unwrap()
  failure(
    builder.add_batch([first, second, first]),
    CallableConflict,
    Registration,
  )
  builder.add_batch([first]).unwrap()
  failure(builder.add_batch([second, first]), CallableConflict, Registration)
  failure(
    builder.add_batch([second, third, first]),
    LimitExceeded,
    Registration,
  )
  builder.add_batch([second, third]).unwrap()
  failure(builder.add_batch([first]), LimitExceeded, Registration)
  let (calls, authority) = builder.freeze(metadata([], [])).unwrap()
  for name in ["first", "second", "third"] {
    let identity = key(name)
    let grant = authority.grant([identity])
    assert_true(calls.describe(identity, grant).unwrap().key() == identity)
  }
  let refs = @calls.CallRegistryBuilder::with_limits(3, 4).unwrap()
  refs.add_batch([first]).unwrap()
  failure(refs.add_batch([second, third]), LimitExceeded, Registration)
  refs.add_batch([second]).unwrap()
  failure(refs.add_batch([third]), LimitExceeded, Registration)
  let none = @calls.CallRegistryBuilder::with_limits(0, 0).unwrap()
  failure(none.add_batch([first]), LimitExceeded, Registration)
  none.add_batch([]).unwrap()
  assert_true(none.freeze(metadata([], [])) is Ok(_))
  for (entries, references) in [(-1, 0), (10001, 0), (0, -1), (0, 100001)] {
    failure(
      @calls.CallRegistryBuilder::with_limits(entries, references),
      LimitExceeded,
      Registration,
    )
  }
}

///|
test "C-06 all 256 positions count and share the result's node budget" {
  let integer = scalar(Int)
  let codec = count_codec(256, integer)
  failure(
    codec.append(integer, fn(_) { Ok(()) }, fn(_, _) { () }),
    LimitExceeded,
    Registration,
    index=Some(256),
  )
  let entries = Array::make(256, integer)
  let desc = signature("large", entries, integer)
  let entry = count_entry("large", entries, codec)
  let (invoker, grant) = make_invoker(entry, desc, metadata([], []))
  let inputs = Array::make(256, @core.Value::int(1))
  assert_eq(
    returned(run(invoker, desc, grant, inputs, limits=budget(257)).unwrap()).as_int(),
    Ok(256),
  )
  failure(
    run(invoker, desc, grant, inputs, limits=budget(256)),
    LimitExceeded,
    Return,
    execution=Entered,
  )
  failure(
    run(invoker, desc, grant, inputs, limits=budget(255)),
    LimitExceeded,
    Arguments,
    index=Some(255),
  )
  inputs.push(@core.Value::int(1))
  failure(run(invoker, desc, grant, inputs), LimitExceeded, Resolve)
}

///|
test "C-06 registration reaches exactly 10000 distinct entries and 100000 signature references" {
  let integer = scalar(Int)
  let inputs = Array::make(8, integer)
  let codec = count_codec(8, integer)
  let entries = Array::makei(10000, i => count_entry("op_\{i}", inputs, codec))
  let builder = @calls.CallRegistryBuilder::with_limits(10000, 100000).unwrap()
  let short = @calls.CallRegistryBuilder::new()
  short.add_batch(entries[:9999].to_owned()).unwrap()
  let excess = count_entry(
    "expensive",
    Array::make(9, integer),
    count_codec(9, integer),
  )
  failure(short.add_batch([excess]), LimitExceeded, Registration)
  short.add_batch([entries[9999]]).unwrap()
  builder.add_batch(entries).unwrap()
  failure(builder.add_batch([excess]), LimitExceeded, Registration)
  let (calls, authority) = builder.freeze(metadata([], [])).unwrap()
  let last = key("op_9999")
  assert_eq(
    calls.describe(last, authority.grant([last])).unwrap().parameters().length(),
    8,
  )
}
