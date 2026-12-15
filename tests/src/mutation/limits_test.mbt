///|
fn bounds(
  edits~ : Int32 = 256,
  path~ : Int32 = 128,
  work~ : Int32 = 1000000,
  depth~ : Int32 = 64,
  nodes~ : Int32 = 100000,
  children~ : Int32 = 10000,
  text~ : Int32 = 1048576,
) -> @write.RebuildLimits {
  @write.RebuildLimits::new(
    edits,
    path,
    work,
    @access.SnapshotLimits::new(depth, nodes, children, text).unwrap(),
  ).unwrap()
}

///|
test "W-06 inclusive request bounds, errors, grant precedence and retained input copies" {
  let default_snapshot = @access.SnapshotLimits::default()
  for
    (edits, path, work) in [
      (-1, 0, 0),
      (257, 0, 0),
      (0, -1, 0),
      (0, 129, 0),
      (0, 0, -1),
      (0, 0, 1000001),
    ] {
    guard @write.RebuildLimits::new(edits, path, work, default_snapshot)
      is Err(error) else {
      fail("loosened limits")
    }
    assert_eq(error.code(), @write.LimitExceeded)
    assert_eq(error.path(), [])
    assert_eq(error.edit_index(), None)
  }
  assert_true(@write.RebuildLimits::new(0, 0, 0, default_snapshot) is Ok(_))
  let path = Array::make(128, @core.PathSegment::Index(0))
  let long = edit(path, string("test"))
  path.push(@core.Index(0))
  guard @write.Edit::replace(path, string("test")) is Err(error) else {
    fail("129 segments accepted")
  }
  assert_eq(error.code(), @write.LimitExceeded)
  assert_eq(error.path(), [])
  assert_eq(error.edit_index(), None)
  long.path().clear()
  assert_eq(long.path().length(), 128)
  assert_eq(long.replacement().as_string(), Ok("test"))
  let s = schema()
  let (writer, grant) = owner(s)
  let (_, other) = owner(s)
  let name = edit([@core.Field(1)], string("Bo"))
  let items = Array::make(256, name)
  expect_failure(
    @write.rebuild(writer, user(), other, items, s.registry, bounds()),
    @write.WriteUnavailable,
    [],
    None,
  )
  items.push(name)
  expect_failure(
    @write.rebuild(writer, user(), other, items, s.registry, bounds()),
    @write.LimitExceeded,
    [],
    None,
  )
  expect_failure(
    @write.rebuild(
      writer,
      user(),
      other,
      [name, long],
      s.registry,
      bounds(path=127),
    ),
    @write.LimitExceeded,
    [],
    Some(1),
  )
  expect_failure(
    @write.rebuild(writer, user(), grant, [long], s.registry, bounds()),
    @write.KindMismatch,
    [],
    Some(0),
  )
  let request = [name]
  let (writer, grant) = owner(s, authorize=fn(_, whole) {
    request.clear()
    whole
  })
  let rebuilt = @write.rebuild(
    writer,
    user(),
    grant,
    request,
    s.registry,
    bounds(edits=1, path=1),
  ).unwrap()
  assert_eq(rebuilt.display_name, "Bo")
  assert_eq(request.length(), 0)
}

///|
test "W-06 hidden descendants charge text, depth, repeated children, nodes and total work" {
  let s = schema()
  let (writer, grant) = owner(s)
  let source = { ..user(), delivery: Collect, }
  let edits = [
    edit([@core.Field(1)], string("Bo")),
    edit([@core.Field(2), @core.Index(0)], string("new")),
  ]
  // 6 projected nodes + 5 private nodes, twice, and two scalar replacements.
  let exact = bounds(
    edits=2,
    path=2,
    depth=3,
    nodes=11,
    children=4,
    text=16,
    work=24,
  )
  let run = fn(limits) {
    @write.rebuild(writer, source, grant, edits, s.registry, limits)
  }
  assert_eq(run(exact).unwrap().labels, ["new", "B"])
  for
    limits in [
      bounds(work=23),
      bounds(nodes=10),
      bounds(text=15),
      bounds(depth=2),
      bounds(children=3),
      bounds(edits=1),
      bounds(work=0),
    ] {
    guard run(limits) is Err(@write.Adapt(error)) else {
      fail("failed to enforce an inclusive budget")
    }
    assert_eq(error.code(), @write.LimitExceeded)
    assert_eq(error.path(), [])
  }
  expect_failure(run(bounds(path=1)), @write.LimitExceeded, [], Some(1))
  expect_failure(
    run(bounds(work=12)),
    @write.LimitExceeded,
    edits[1].path(),
    Some(1),
  )
  assert_eq(run(exact).unwrap().display_name, "Bo")
  assert_eq(source.display_name, "Ada")
  let growing = edit(
    [@core.Field(2)],
    @core.Value::array(s.strings, [string("a"), string("b"), string("c")]).unwrap(),
  )
  expect_failure(
    @write.rebuild(
      writer,
      source,
      grant,
      [growing],
      s.registry,
      bounds(nodes=11),
    ),
    @write.LimitExceeded,
    [],
    None,
  )
  assert_eq(
    @write.rebuild(
      writer,
      source,
      grant,
      [growing],
      s.registry,
      bounds(nodes=12),
    ).unwrap().labels.length(),
    3,
  )
}

///|
test "W-06 contexts expire together after success and failure, including ignored limits" {
  let s = schema()
  let saved : Array[@write.RebuildContext] = []
  let (writer, grant) = @write.Rebuilder::new(
    s.reader(),
    fn(_, _) { true },
    fn(user, root) {
      saved.push(root)
      copy_user(user, root)
    },
    apply_profile,
    fn(_) { Ok(()) },
  )
  let edits = [edit([@core.Field(1)], string("Bo"))]
  let run = fn(limits) {
    @write.rebuild(writer, user(), grant, edits, s.registry, limits)
  }
  assert_eq(run(bounds()).unwrap().display_name, "Bo")
  expect_failure(run(bounds(children=3)), @write.LimitExceeded, [], None)
  assert_eq(saved.length(), 3)
  for context in saved {
    for result in [context.check_text("ok"), context.check_children(0)] {
      assert_eq(result, Err(@core.ReflectError::new(@core.UnsupportedType, [])))
    }
    guard context.descend(None) is Err(error) else {
      fail("expired descendant")
    }
    assert_eq(error.code(), @core.UnsupportedType)
    guard context.case(3) is Err(error) else { fail("expired case") }
    assert_eq(error.code(), @core.UnsupportedType)
  }
  let (bad, token) = @write.Rebuilder::new(
    s.reader(),
    fn(_, _) { true },
    fn(user, root) {
      ignore(root.check_children(-1))
      Ok(user)
    },
    apply_profile,
    fn(_) { Ok(()) },
  )
  expect_failure(
    @write.rebuild(bad, user(), token, edits, s.registry, bounds()),
    @write.LimitExceeded,
    [],
    None,
  )
}

///|
test "W-02 W-06 copy checks latch the first failure and retain the public owner location" {
  let s = schema()
  let source = user()
  let edits = [edit([@core.Field(1)], string("Bo"))]
  for mode in [0, 1, 2, 3, 4] {
    let (writer, grant) = @write.Rebuilder::new(
      s.reader(),
      fn(_, _) { true },
      fn(user, root) {
        if mode >= 3 {
          if user.display_name != "Bo" {
            return copy_user(user, root)
          }
          if mode == 3 {
            return Err(@core.ReflectError::new(@core.UnsupportedType, []))
          }
          return Err(
            @core.ReflectError::new(@core.TypeMismatch, [@core.Field(3)]),
          )
        }
        try {
          let field = checked(root.descend(Some(@core.Field(3))))
          match mode {
            0 => ignore(field.descend(Some(@core.Case(3))))
            1 => ignore(checked(field.case(3)).case(3))
            _ => {
              let hidden = checked(root.descend(None))
              ignore(checked(hidden.case(99999)).check_children(10001))
            }
          }
          // A later check must preserve the first failure, even if ignored.
          ignore(root.check_children(-1))
          Ok(user)
        } catch {
          SamplingFailure(error) => Err(error)
        }
      },
      apply_profile,
      fn(_) { Ok(()) },
    )
    let result = @write.rebuild(
      writer,
      source,
      grant,
      edits,
      s.registry,
      bounds(),
    )
    match mode {
      0 =>
        expect_failure(result, @write.UnsupportedType, [@core.Field(3)], None)
      1 =>
        expect_failure(
          result,
          @write.UnsupportedType,
          [@core.Field(3), @core.Case(3)],
          None,
        )
      2 => expect_failure(result, @write.LimitExceeded, [], None)
      3 => expect_failure(result, @write.UnsupportedType, [], None)
      _ => expect_failure(result, @write.InvalidAdapter, [@core.Field(3)], None)
    }
    assert_eq(source.display_name, "Ada")
  }
}

///|
priv struct Link[T] {
  item : T
  mut next : Link[T]?
}

///|
fn link_copy(
  value : Link[Int64],
  context : @write.RebuildContext,
) -> Link[Int64] raise SamplingFailure {
  checked(context.check_children(2))
  ignore(checked(context.descend(Some(@core.Field(1)))))
  let next = checked(context.descend(Some(@core.Field(2))))
  let tail = match value.next {
    None => None
    Some(child) =>
      Some(link_copy(child, checked(next.descend(Some(@core.Index(0))))))
  }
  { item: value.item, next: tail, }
}

///|
fn sample_link(
  value : Link[Int64],
  session : @access.SnapshotSession,
  desc : @core.TypeDesc,
  option : @core.TypeRef,
) -> @core.Value raise SamplingFailure {
  checked(session.check_children(2))
  let number = checked(
    checked(session.descend(@core.Field(1))).int64(value.item),
  )
  let next = checked(session.descend(@core.Field(2)))
  let tail = match value.next {
    None => checked(next.none(option))
    Some(child) =>
      checked(
        next.some(
          option,
          sample_link(
            child,
            checked(next.descend(@core.Index(0))),
            desc,
            option,
          ),
        ),
      )
  }
  checked(session.structure(desc, [(1, number), (2, tail)]))
}

///|
test "W-06 W-07 closed Link[Int64] finite recursion, Option child and a bounded cycle" {
  let number = @core.TypeRef::builtin(@core.Int64, []).unwrap()
  let identity = @core.TypeRef::named(
    @core.TypeKey::new("test.mutation", "Link", 1).unwrap(),
    [number],
  ).unwrap()
  let option = @core.TypeRef::builtin(@core.Option, [identity]).unwrap()
  let desc = @core.TypeDesc::structure(identity, 1, [
    @core.FieldDesc::new(1, "item", number).unwrap(),
    @core.FieldDesc::new(2, "next", option).unwrap(),
  ]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([desc]).unwrap()
  let registry = builder.freeze().unwrap()
  let reader = @access.Adapter::new(identity, fn(source, context) {
    Ok(sample_link(source, context, desc, option)) catch {
      SamplingFailure(error) => Err(error)
    }
  })
  let (writer, grant) = @write.Rebuilder::new(
    reader,
    fn(_, _) { true },
    fn(source, context) {
      Ok(link_copy(source, context)) catch {
        SamplingFailure(error) => Err(error)
      }
    },
    fn(source, edit) {
      let child = source.next.unwrap()
      Ok({
        ..source,
        next: Some({ ..child, item: edit.replacement().as_int64().unwrap(), }),
      })
    },
    fn(_) -> Result[Unit, (String, Array[@core.PathSegment])] { Ok(()) },
  )
  let link : Link[Int64] = { item: 1L, next: Some({ item: 2L, next: None, }), }
  let edit = edit(
    [@core.Field(2), @core.Index(0), @core.Field(1)],
    @core.Value::int64(9007199254740993L),
  )
  let run = fn() {
    @write.rebuild(writer, link, grant, [edit], registry, bounds(depth=3))
  }
  let new_link = run().unwrap()
  assert_eq(new_link.next.unwrap().item, 9007199254740993L)
  assert_eq(link.next.unwrap().item, 2L)
  link.next = Some(link)
  expect_failure(
    run(),
    @write.LimitExceeded,
    [@core.Field(2), @core.Index(0), @core.Field(2), @core.Index(0)],
    None,
  )
  let over_depth = []
  for _ in 0..<32 {
    over_depth.push(@core.PathSegment::Field(2))
    over_depth.push(@core.Index(0))
  }
  over_depth.push(@core.Field(1))
  expect_failure(
    @write.rebuild(writer, link, grant, [edit], registry, bounds()),
    @write.LimitExceeded,
    over_depth,
    None,
  )
  link.next = None
  expect_failure(
    run(),
    @write.IndexOutOfBounds,
    [@core.Field(2), @core.Index(0)],
    Some(0),
  )
  assert_eq(new_link.next.unwrap().item, 9007199254740993L)
}

///|
test "W-07 Result Ok and Err paths retain Double special values and distinguish signed zero" {
  let number = @core.TypeRef::builtin(@core.Double, []).unwrap()
  let identity = @core.TypeRef::builtin(@core.Result, [number, number]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch_with_roots([], [identity]).unwrap()
  let registry = builder.freeze().unwrap()
  let reader = @access.Adapter::new(identity, fn(
    value : Result[Double, Double],
    session,
  ) {
    try {
      let child = checked(session.descend(@core.Index(0)))
      match value {
        Ok(number) => session.ok(identity, checked(child.double(number)))
        Err(number) => session.err(identity, checked(child.double(number)))
      }
    } catch {
      SamplingFailure(error) => Err(error)
    }
  })
  let (writer, grant) = @write.Rebuilder::new(
    reader,
    fn(_, _) { true },
    fn(value, ctx) { ctx.descend(Some(@core.Index(0))).map(_ => value) },
    fn(value, edit) {
      let number = edit.replacement().as_double().unwrap()
      match value {
        Ok(_) => Ok(Ok(number))
        Err(_) => Ok(Err(number))
      }
    },
    fn(_) -> Result[Unit, (String, Array[@core.PathSegment])] { Ok(()) },
  )
  for value in [0.0 / 0.0, 1.0 / 0.0, -1.0 / 0.0, -0.0, 0.0] {
    let batch = [edit([@core.Index(0)], @core.Value::double(value))]
    for original in [Ok(1.0), Err(2.0)] {
      let result = @write.rebuild(
        writer,
        original,
        grant,
        batch,
        registry,
        bounds(work=5),
      ).unwrap()
      let actual = match (original, result) {
        (Ok(_), Ok(number)) | (Err(_), Err(number)) => number
        _ => fail("changed Result branch")
      }
      assert_true(
        (value.is_nan() && actual.is_nan()) || value.total_compare(actual) == 0,
      )
    }
  }
}
