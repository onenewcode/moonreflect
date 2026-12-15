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

///|
test "C-05 Result projections keep the deepest declared path on success and business errors" {
  let left = named("Left", [])
  let right = named("Right", [])
  let inner = @core.TypeRef::builtin(Result, [left, right]).unwrap()
  let outer = @core.TypeRef::builtin(Result, [inner, inner]).unwrap()
  let link = @core.FieldDesc::new(1, "link", inner).unwrap()
  let details = named("Details", [])
  let nested = @core.FieldDesc::new(2, "details", details).unwrap()
  let reason = @core.FieldDesc::new(3, "reason", scalar(String)).unwrap()
  let branch = @core.CaseDesc::new(
    4,
    "Rejected",
    @core.CasePayload::named([reason]).unwrap(),
  ).unwrap()
  let registry = metadata(
    [
      @core.TypeDesc::structure(left, 0, [link]).unwrap(),
      @core.TypeDesc::structure(right, 0, [link, nested]).unwrap(),
      @core.TypeDesc::enumeration(details, 0, [branch]).unwrap(),
    ],
    [outer],
  )
  let desc = @calls.CallableDesc::new(
    key("project"),
    [@calls.Parameter::new(1, "mode", scalar(Int)).unwrap()],
    outer,
    outer,
    None,
  ).unwrap()
  let codec : @calls.ArgsCodec[Int32, Unit] = @calls.ArgsCodec::new()
    .append(
      scalar(Int),
      fn(input) {
        let n = input.as_int().unwrap()
        if n < 0 {
          Err(Reject((), []))
        } else {
          Ok(n)
        }
      },
      fn(_, n) { n },
    )
    .unwrap()
  let visible : Array[@core.PathSegment] = [Index(0)]
  for _ in 0..<30 {
    visible.push(Index(0))
    visible.push(Field(1))
  }
  visible.append([Index(0), Field(2), Case(4), Field(3)])
  let requested = visible.copy()
  requested.push(Field(99999))
  let projection = @access.Adapter::new(outer, fn(_ : Unit, _) {
    Err(@core.ReflectError::new(ProjectionUnavailable, requested))
  })
  let entered = Ref(0)
  let operation = @calls.Callable::new(
    desc,
    codec,
    fn(mode) {
      entered.val += 1
      if mode == 0 {
        Ok(())
      } else {
        Err(())
      }
    },
    projection,
    projection,
  ).unwrap()
  let (invoker, grant) = make_invoker(operation.erase(), desc, registry)
  failure(
    run(invoker, desc, grant, [@core.Value::int(0)]),
    ProjectionUnavailable,
    Return,
    execution=Entered,
    path=visible,
  )
  failure(
    run(invoker, desc, grant, [@core.Value::int(1)]),
    ProjectionUnavailable,
    BusinessProjection,
    execution=Entered,
    path=visible,
  )
  failure(
    run(invoker, desc, grant, [@core.Value::int(-1)]),
    ProjectionUnavailable,
    BusinessProjection,
    index=Some(0),
    path=visible,
  )
  requested[2] = Field(99999)
  failure(
    run(invoker, desc, grant, [@core.Value::int(1)]),
    ProjectionUnavailable,
    BusinessProjection,
    execution=Entered,
    path=[Index(0), Index(0)],
  )
  assert_eq(entered.val, 3)
}

///|
test "C-05 C-06 failed descent preserves the first over-limit output location" {
  let tree = named("Tree", [])
  let branch = @core.CaseDesc::new(
    1,
    "Next",
    @core.CasePayload::tuple([tree]).unwrap(),
  ).unwrap()
  let registry = metadata(
    [@core.TypeDesc::enumeration(tree, 0, [branch]).unwrap()],
    [],
  )
  let desc = signature("deep", [], tree)
  let projection = @access.Adapter::new(tree, fn(_ : Unit, root) {
    let mut level = root
    for _ in 0..<65 {
      match level.case(1).descend(@core.Index(0)) {
        Err(error) => return Err(error)
        Ok(child) => level = child
      }
    }
    level.projection_unavailable()
  })
  let operation = @calls.Callable::new(
    desc,
    @calls.ArgsCodec::new(),
    fn(_) { Ok(()) },
    projection,
    text_adapter(),
  ).unwrap()
  let (invoker, grant) = make_invoker(operation.erase(), desc, registry)
  for depth in [0, 1, 63, 64] {
    let path = []
    for _ in 0..<(depth + 1) {
      path.push(@core.PathSegment::Case(1))
      path.push(@core.Index(0))
    }
    failure(
      run(invoker, desc, grant, [], limits=budget(100, depth~)),
      LimitExceeded,
      Return,
      execution=Entered,
      path~,
    )
  }
}
