///|
fn decode_int64(
  value : @core.Value,
) -> Result[Int64, @calls.DecodeFailure[String]] {
  match value.as_int64() {
    Ok(n) => Ok(n)
    Err(error) => Err(Adapt(error))
  }
}

///|
fn sum_checked(pair : (Int64, Int64)) -> Result[Int64, String] {
  let (left, right) = pair
  if (right > 0L && left > 9223372036854775807L - right) ||
    (right < 0L && left < -9223372036854775808L - right) {
    Err("overflow")
  } else {
    Ok(left + right)
  }
}

///|
test "C-01 C-03 C-09 ordered checked Int64, Unit and non-enumerable authorization" {
  let integer = scalar(Int64)
  let unit = scalar(Unit)
  let sum = signature("sum_checked", [integer, integer], integer)
  let ping = signature("ping", [], unit)
  let observed : Array[Int64] = []
  let codec = @calls.ArgsCodec::new()
    .append(integer, decode_int64, fn(_, first) {
      observed.push(first)
      first
    })
    .unwrap()
    .append(integer, decode_int64, fn(left, right) {
      observed.push(right)
      (left, right)
    })
    .unwrap()
  let project = @access.Adapter::new(integer, fn(n, session) {
    session.int64(n)
  })
  let sum_call = @calls.Callable::new(
    sum,
    codec,
    sum_checked,
    project,
    text_adapter(),
  ).unwrap()
  let ping_call = @calls.Callable::new(
    ping,
    @calls.ArgsCodec::new(),
    fn(_) { Ok(()) },
    @access.Adapter::new(unit, fn(_ : Unit, session) { session.unit() }),
    text_adapter(),
  ).unwrap()
  let missing = signature("missing", [], unit)
  let builder = @calls.CallRegistryBuilder::new()
  let entries = [sum_call.erase(), ping_call.erase()]
  builder.add_batch(entries).unwrap()
  entries.clear()
  let registry = metadata([], [])
  let (calls, authority) = builder.freeze(registry).unwrap()
  let invoker = @calls.Invoker::new(calls)
  let keys = [sum.key(), sum.key(), missing.key()]
  let grant = authority.grant(keys)
  keys.clear()
  keys.push(ping.key())
  let visible = calls.describe(sum.key(), grant).unwrap()
  assert_true(visible.key() == sum.key())
  assert_eq(visible.parameters()[0].id(), 256)
  visible.parameters().clear()
  assert_eq(calls.describe(sum.key(), grant).unwrap().parameters().length(), 2)
  let arguments = [
    @core.Value::int64(9007199254740993L),
    @core.Value::int64(2L),
  ]
  let total = returned(run(invoker, sum, grant, arguments).unwrap())
  assert_eq(total.as_int64(), Ok(9007199254740995L))
  assert_eq(observed, [9007199254740993L, 2L])
  let overflow = run(invoker, sum, grant, [
    @core.Value::int64(9223372036854775807L),
    @core.Value::int64(1L),
  ]).unwrap()
  assert_eq(overflow.execution, @calls.Entered)
  guard overflow.outcome is BusinessFailure(problem, Execute) else {
    fail("overflow")
  }
  assert_eq(problem.as_string(), Ok("overflow"))
  let ping_grant = authority.grant([ping.key()])
  let response = returned(
    run(invoker, ping, ping_grant, [], limits=budget(1, arguments=0)).unwrap(),
  )
  assert_true(response.as_unit() is Ok(_))
  let (_, foreign) = make_invoker(sum_call.erase(), sum, registry)
  let cancelled = @calls.CancelToken::new()
  cancelled.cancel()
  for
    (desc, denied) in [
      (ping, grant),
      (missing, grant),
      (sum, foreign),
      (sum, authority.grant([])),
    ] {
    failure(calls.describe(desc.key(), denied), CallableUnavailable, Resolve)
    failure(
      run(invoker, desc, denied, [@core.Value::bool(true)], cancel=cancelled),
      CallableUnavailable,
      Resolve,
    )
    failure(
      run(invoker, desc, denied, arguments, limits=budget(3, arguments=1)),
      LimitExceeded,
      Resolve,
    )
  }
  observed.clear()
  failure(run(invoker, sum, grant, []), ArgumentCountMismatch, Arguments)
  failure(
    run(invoker, sum, grant, [@core.Value::int(0), @core.Value::int(1)]),
    TypeMismatch,
    Arguments,
    index=Some(0),
  )
  assert_true(observed.is_empty())
  failure(
    run(invoker, sum, grant, [@core.Value::int64(4L), @core.Value::int(1)]),
    TypeMismatch,
    Arguments,
    index=Some(1),
  )
  assert_eq(observed, [4L])
}

///|
struct ReservationService {
  mut inventory : Int32
  mut attempts : Int32
  hidden : String
}

///|
fn reserve(
  service : ReservationService,
  args : (String, Int32),
) -> Result[Int32, String] {
  service.attempts += 1
  let (item, quantity) = args
  if item != "book" || quantity > service.inventory {
    return Err("unavailable")
  }
  service.inventory -= quantity
  Ok(quantity)
}

///|
test "C-02 C-04 C-05 explicit receiver, rejection origin, effects and failed projections" {
  let service : ReservationService = {
    inventory: 5,
    attempts: 0,
    hidden: "PRIVATE_STOCK_SENTINEL",
  }
  let receiver = named("ReservationService", [])
  let integer = scalar(Int)
  let text = scalar(String)
  let desc = signature(
    "reserve",
    [text, integer],
    integer,
    receiver=Some(receiver),
  )
  let codec : @calls.ArgsCodec[(String, Int32), String] = @calls.ArgsCodec::new()
    .append(text, fn(value) { Ok(value.as_string().unwrap()) }, fn(_, item) {
      item
    })
    .unwrap()
    .append(
      integer,
      fn(value) {
        let qty = value.as_int().unwrap()
        if qty <= 0 {
          Err(Reject("invalid quantity", [@core.Field(99999)]))
        } else {
          Ok(qty)
        }
      },
      fn(item, quantity) { (item, quantity) },
    )
    .unwrap()
  failure(
    @calls.Method::new(
      desc,
      codec,
      service,
      None,
      reserve,
      int_adapter(),
      text_adapter(),
    ),
    TypeMismatch,
    Receiver,
  )
  let (operation, binding) = @calls.Method::new(
    desc,
    codec,
    service,
    Some(receiver),
    reserve,
    int_adapter(),
    text_adapter(),
  ).unwrap()
  let (_, unrelated) = @calls.Method::new(
    desc,
    codec,
    service,
    Some(receiver),
    reserve,
    int_adapter(),
    text_adapter(),
  ).unwrap()
  failure(operation.bind(unrelated), TypeMismatch, Receiver)
  let callable = operation.bind(binding).unwrap()
  let builder = @calls.CallRegistryBuilder::with_limits(1, 5).unwrap()
  builder.add_batch([callable.erase()]).unwrap()
  failure(builder.freeze(metadata([], [])), UnknownType, Registration)
  let registered = metadata(
    [@core.TypeDesc::structure(receiver, 0, []).unwrap()],
    [],
  )
  let (calls, owner) = builder.freeze(registered).unwrap()
  let grant = owner.grant([desc.key()])
  let invoker = @calls.Invoker::new(calls)
  assert_true(
    calls.describe(desc.key(), grant).unwrap().receiver_type() == Some(receiver),
  )
  let book = @core.Value::string("book").unwrap()
  let quantity = @core.Value::int(2)
  failure(
    run(invoker, desc, grant, [quantity, book]),
    TypeMismatch,
    Arguments,
    index=Some(0),
  )
  let invalid = [book, @core.Value::int(0)]
  let rejected = run(invoker, desc, grant, invalid).unwrap()
  assert_eq(rejected.execution, @calls.NotStarted)
  guard rejected.outcome is BusinessFailure(problem, Arguments(1, path)) else {
    fail("argument refusal")
  }
  assert_true(path.is_empty())
  assert_eq(problem.as_string(), Ok("invalid quantity"))
  failure(
    run(invoker, desc, grant, invalid, limits=budget(2)),
    LimitExceeded,
    BusinessProjection,
    index=Some(1),
  )
  assert_eq(service.attempts, 0)
  let success = returned(run(invoker, desc, grant, [book, quantity]).unwrap())
  assert_eq(success.as_int(), Ok(2))
  assert_eq(service.inventory, 3)
  let too_many = [book, @core.Value::int(9)]
  let failed = run(invoker, desc, grant, too_many).unwrap()
  assert_eq(failed.execution, @calls.Entered)
  guard failed.outcome is BusinessFailure(problem, Execute) else {
    fail("business refusal")
  }
  assert_eq(problem.as_string(), Ok("unavailable"))
  assert_false(problem.as_string().unwrap().contains(service.hidden))
  failure(
    run(invoker, desc, grant, too_many, limits=budget(2)),
    LimitExceeded,
    BusinessProjection,
    execution=Entered,
  )
  failure(
    run(invoker, desc, grant, [book, quantity], limits=budget(2)),
    LimitExceeded,
    Return,
    execution=Entered,
  )
  assert_eq(service.inventory, 1)
  assert_eq(service.attempts, 4)
  let last = returned(
    run(invoker, desc, grant, [book, @core.Value::int(1)]).unwrap(),
  )
  assert_eq(last.as_int(), Ok(1))
  assert_eq(service.inventory, 0)
  assert_eq(service.attempts, 5)
}
