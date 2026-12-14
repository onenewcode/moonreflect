///|
test "C-07 pre-entry cancellation, callback refusal precedence and no cancellation after entry" {
  let integer = scalar(Int)
  let desc = signature("cancel", [integer, integer], integer)
  let token = Ref(@calls.CancelToken::new())
  let mode = Ref(0)
  let decodes = Ref(0)
  let entered = Ref(0)
  let codec : @calls.ArgsCodec[Int32, String] = @calls.ArgsCodec::new()
    .append(
      integer,
      fn(value) {
        decodes.val += 1
        if mode.val == 1 || mode.val == 2 {
          token.val.cancel()
        }
        if mode.val == 2 {
          return Err(Reject("invalid", []))
        }
        Ok(value.as_int().unwrap())
      },
      fn(_, first) { first },
    )
    .unwrap()
    .append(
      integer,
      fn(value) {
        decodes.val += 1
        Ok(value.as_int().unwrap())
      },
      fn(first, second) {
        if mode.val == 3 {
          token.val.cancel()
        }
        first + second
      },
    )
    .unwrap()
  let operation = @calls.Callable::new(
    desc,
    codec,
    fn(n) {
      entered.val += 1
      token.val.cancel()
      if mode.val == 4 {
        Err("denied")
      } else {
        Ok(n)
      }
    },
    int_adapter(),
    text_adapter(),
  ).unwrap()
  let (invoker, grant) = make_invoker(operation.erase(), desc, metadata([], []))
  let args = [@core.Value::int(3), @core.Value::int(4)]
  token.val.cancel()
  failure(run(invoker, desc, grant, [], cancel=token.val), Cancelled, Resolve)
  assert_eq(decodes.val, 0)
  mode.val = 1
  token.val = @calls.CancelToken::new()
  failure(
    run(invoker, desc, grant, args, cancel=token.val),
    Cancelled,
    Arguments,
    index=Some(0),
  )
  assert_eq(decodes.val, 1)
  mode.val = 2
  token.val = @calls.CancelToken::new()
  let refused = run(invoker, desc, grant, args, cancel=token.val).unwrap()
  assert_eq(refused.execution, @calls.NotStarted)
  assert_true(refused.outcome is BusinessFailure(_, Arguments(0, _)))
  assert_eq(decodes.val, 2)
  mode.val = 3
  token.val = @calls.CancelToken::new()
  failure(run(invoker, desc, grant, args, cancel=token.val), Cancelled, Execute)
  assert_eq(entered.val, 0)
  mode.val = 4
  token.val = @calls.CancelToken::new()
  let rejected = run(invoker, desc, grant, args, cancel=token.val).unwrap()
  assert_true(token.val.is_cancelled())
  assert_eq(rejected.execution, @calls.Entered)
  guard rejected.outcome is BusinessFailure(problem, Execute) else {
    fail("cancel after domain refusal")
  }
  assert_eq(problem.as_string(), Ok("denied"))
  mode.val = 0
  token.val = @calls.CancelToken::new()
  let response = returned(
    run(invoker, desc, grant, args, cancel=token.val).unwrap(),
  )
  assert_true(token.val.is_cancelled())
  assert_eq(response.as_int(), Ok(7))
  assert_eq(entered.val, 2)
}

///|
test "C-08 reentry rejected before cancellation, busy released after all normal exits" {
  let desc = signature("recursive", [], scalar(Int))
  let handle : Ref[(@calls.Invoker, @calls.InvokeGrant)?] = Ref(None)
  let inner : Array[Result[@calls.CallReport, @calls.CallError]] = []
  let mode = Ref(0)
  let executions = Ref(0)
  let operation = @calls.Callable::new(
    desc,
    @calls.ArgsCodec::new(),
    fn(_) {
      executions.val += 1
      let (invoker, grant) = handle.val.unwrap()
      let token = @calls.CancelToken::new()
      token.cancel()
      inner.push(run(invoker, desc, grant, [], cancel=token))
      if mode.val == 1 {
        Err("refused")
      } else {
        Ok(8)
      }
    },
    int_adapter(),
    text_adapter(),
  ).unwrap()
  let (invoker, grant) = make_invoker(operation.erase(), desc, metadata([], []))
  handle.val = Some((invoker, grant))
  failure(
    run(invoker, desc, grant, [], limits=budget(0)),
    LimitExceeded,
    Return,
    execution=Entered,
  )
  mode.val = 1
  let problem = run(invoker, desc, grant, []).unwrap()
  assert_true(problem.outcome is BusinessFailure(_, Execute))
  mode.val = 2
  assert_eq(returned(run(invoker, desc, grant, []).unwrap()).as_int(), Ok(8))
  handle.val = None
  assert_eq(inner.length(), 3)
  assert_eq(executions.val, 3)
  for nested in inner {
    failure(nested, CallInProgress, Resolve)
  }
}
