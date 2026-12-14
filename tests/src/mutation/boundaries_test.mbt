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
