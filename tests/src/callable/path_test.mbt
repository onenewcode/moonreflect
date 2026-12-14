///|
test "C-04 C-05 adapter errors keep only actual Case Field Option Result and Array prefixes" {
  let integer = scalar(Int)
  let row = @core.TypeRef::builtin(Array, [integer]).unwrap()
  let choice = @core.TypeRef::builtin(Result, [row, scalar(String)]).unwrap()
  let optional = @core.TypeRef::builtin(Option, [choice]).unwrap()
  let envelope = named("Envelope", [])
  let field = @core.FieldDesc::new(2, "items", optional).unwrap()
  let active = @core.CaseDesc::new(
    7,
    "Active",
    @core.CasePayload::named([field]).unwrap(),
  ).unwrap()
  let idle = @core.CaseDesc::new(8, "Idle", @core.CasePayload::unit()).unwrap()
  let descriptor = @core.TypeDesc::enumeration(envelope, 0, [active, idle]).unwrap()
  let registry = metadata([descriptor], [])
  let items = @core.Value::array(row, [@core.Value::int(1)]).unwrap()
  let data = @core.Value::some(
    optional,
    @core.Value::ok(choice, items).unwrap(),
  ).unwrap()
  let input = @core.Value::enum_named(descriptor, 7, [(2, data)]).unwrap()
  let desc = signature("inspect", [envelope], integer)
  let approved : Array[@core.PathSegment] = [
    Case(7),
    Field(2),
    Index(0),
    Index(0),
    Index(0),
  ]
  let requested = Ref(approved.copy())
  let rejection : Ref[@core.ErrorCode?] = Ref(None)
  let callbacks = Ref(0)
  let codec : @calls.ArgsCodec[Unit, String] = @calls.ArgsCodec::new()
    .append(
      envelope,
      fn(_) {
        match rejection.val {
          Some(code) => Err(Adapt(@core.ReflectError::new(code, requested.val)))
          None => Err(Reject("constraint", requested.val))
        }
      },
      fn(_, _ : Unit) { () },
    )
    .unwrap()
  let operation = @calls.Callable::new(
    desc,
    codec,
    fn(_) {
      callbacks.val += 1
      Ok(1)
    },
    int_adapter(),
    text_adapter(),
  ).unwrap()
  let (invoker, grant) = make_invoker(operation.erase(), desc, registry)
  requested.val.push(@core.Field(99999))
  let refusal = run(invoker, desc, grant, [input]).unwrap()
  requested.val.clear()
  guard refusal.outcome is BusinessFailure(value, Arguments(0, path)) else {
    fail("conversion")
  }
  assert_eq(path, approved)
  assert_eq(value.as_string(), Ok("constraint"))
  for
    (raw, expected) in [
      (@core.UnknownType, @calls.UnknownType),
      (@core.KindMismatch, @calls.KindMismatch),
      (@core.TypeMismatch, @calls.TypeMismatch),
      (@core.UnknownField, @calls.UnknownField),
      (@core.UnknownCase, @calls.UnknownCase),
      (@core.IndexOutOfBounds, @calls.IndexOutOfBounds),
      (@core.ProjectionUnavailable, @calls.ProjectionUnavailable),
      (@core.UnsupportedType, @calls.UnsupportedType),
      (@core.InvalidSchema, @calls.InvalidAdapter),
    ] {
    rejection.val = Some(raw)
    requested.val = approved.copy()
    requested.val.push(@core.Case(99999))
    failure(
      run(invoker, desc, grant, [input]),
      expected,
      Arguments,
      index=Some(0),
      path=approved,
    )
  }
  rejection.val = Some(@core.ProjectionUnavailable)
  requested.val = [@core.Case(8), @core.Field(99999)]
  failure(
    run(invoker, desc, grant, [input]),
    ProjectionUnavailable,
    Arguments,
    index=Some(0),
  )
  requested.val = [@core.Case(7), @core.Field(99999)]
  failure(
    run(invoker, desc, grant, [input]),
    ProjectionUnavailable,
    Arguments,
    index=Some(0),
    path=[Case(7)],
  )
  requested.val = approved.copy()
  requested.val[4] = @core.Index(1)
  failure(
    run(invoker, desc, grant, [input]),
    ProjectionUnavailable,
    Arguments,
    index=Some(0),
    path=approved[:4].to_owned(),
  )
  let wrong = @core.TypeDesc::structure(envelope, 0, []).unwrap()
  let wrong_kind = @core.Value::structure(wrong, []).unwrap()
  failure(
    run(invoker, desc, grant, [wrong_kind]),
    KindMismatch,
    Arguments,
    index=Some(0),
  )
  let hidden = @core.CaseDesc::new(99999, "Hidden", @core.CasePayload::unit()).unwrap()
  let private_desc = @core.TypeDesc::enumeration(envelope, 0, [hidden]).unwrap()
  let hidden_case = @core.Value::enum_unit(private_desc, 99999).unwrap()
  failure(
    run(invoker, desc, grant, [hidden_case]),
    UnknownCase,
    Arguments,
    index=Some(0),
  )
  assert_eq(callbacks.val, 0)
}
