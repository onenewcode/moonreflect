///|
priv enum Delivery {
  Collect
  Slot(Int32)
  Ship(address~ : Array[String])
  Secret
}

///|
priv struct UserProfile {
  display_name : String
  labels : Array[String]
  delivery : Delivery
  secret_token : Array[Array[String]]
}

///|
priv struct Schema {
  profile : @core.TypeDesc
  delivery : @core.TypeDesc
  strings : @core.TypeRef
  registry : @registry.Registry
}

///|
fn named(name : String) -> @core.TypeRef {
  @core.TypeRef::named(@core.TypeKey::new("test.mutation", name, 1).unwrap(), []).unwrap()
}

///|
fn schema() -> Schema {
  let text = @core.TypeRef::builtin(@core.String, []).unwrap()
  let strings = @core.TypeRef::builtin(@core.Array, [text]).unwrap()
  let number = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let address = @core.FieldDesc::new(4, "address", strings).unwrap()
  let delivery = @core.TypeDesc::enumeration(named("Delivery"), 0, [
    @core.CaseDesc::new(1, "Collect", @core.CasePayload::unit()).unwrap(),
    @core.CaseDesc::new(2, "Slot", @core.CasePayload::tuple([number]).unwrap()).unwrap(),
    @core.CaseDesc::new(3, "Ship", @core.CasePayload::named([address]).unwrap()).unwrap(),
  ]).unwrap()
  let profile = @core.TypeDesc::structure(named("UserProfile"), 0, [
    @core.FieldDesc::new(1, "display_name", text).unwrap(),
    @core.FieldDesc::new(2, "labels", strings).unwrap(),
    @core.FieldDesc::new(3, "delivery", delivery.type_ref()).unwrap(),
  ]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([profile, delivery]).unwrap()
  { profile, delivery, strings, registry: builder.freeze().unwrap(), }
}

///|
priv suberror SamplingFailure {
  SamplingFailure(@core.ReflectError)
}

///|
fn[T] checked(
  result : Result[T, @core.ReflectError],
) -> T raise SamplingFailure {
  match result {
    Ok(value) => value
    Err(error) => raise SamplingFailure(error)
  }
}

///|
fn sample_strings(
  strings : Array[String],
  identity : @core.TypeRef,
  session : @access.SnapshotSession,
) -> @core.Value raise SamplingFailure {
  checked(session.check_children(strings.length()))
  let values = []
  for i, text in strings {
    let item = checked(session.descend(@core.Index(i)))
    values.push(checked(item.string(text)))
  }
  checked(session.array(identity, values))
}

///|
fn Schema::reader(self : Schema) -> @access.Adapter[UserProfile] {
  @access.Adapter::new(self.profile.type_ref(), fn(user, root) {
    try {
      checked(root.check_children(3))
      let name = checked(
        checked(root.descend(@core.Field(1))).string(user.display_name),
      )
      let labels = sample_strings(
        user.labels,
        self.strings,
        checked(root.descend(@core.Field(2))),
      )
      let delivery = checked(root.descend(@core.Field(3)))
      let projected = match user.delivery {
        Collect => checked(delivery.enum_unit(self.delivery, 1))
        Slot(number) => {
          checked(delivery.check_children(1))
          let child = checked(delivery.case(2).descend(@core.Index(0)))
          checked(
            delivery.enum_tuple(self.delivery, 2, [checked(child.int(number))]),
          )
        }
        Ship(address~) => {
          checked(delivery.check_children(1))
          let child = checked(delivery.case(3).descend(@core.Field(4)))
          checked(
            delivery.enum_named(self.delivery, 3, [
              (4, sample_strings(address, self.strings, child)),
            ]),
          )
        }
        Secret => checked(delivery.projection_unavailable())
      }
      root.structure(self.profile, [(1, name), (2, labels), (3, projected)])
    } catch {
      SamplingFailure(error) => Err(error)
    }
  })
}

///|
fn copy_strings(
  strings : Array[String],
  context : @write.RebuildContext,
) -> Array[String] raise SamplingFailure {
  checked(context.check_children(strings.length()))
  let result = []
  for i, text in strings {
    let item = checked(context.descend(Some(@core.Index(i))))
    checked(item.check_text(text))
    result.push(text)
  }
  result
}

///|
fn copy_user(
  user : UserProfile,
  root : @write.RebuildContext,
) -> Result[UserProfile, @core.ReflectError] {
  try {
    checked(root.check_children(4))
    checked(
      checked(root.descend(Some(@core.Field(1)))).check_text(user.display_name),
    )
    let labels = copy_strings(
      user.labels,
      checked(root.descend(Some(@core.Field(2)))),
    )
    let field = checked(root.descend(Some(@core.Field(3))))
    let delivery = match user.delivery {
      Collect => Delivery::Collect
      Slot(number) => {
        checked(field.check_children(1))
        ignore(checked(checked(field.case(2)).descend(Some(@core.Index(0)))))
        Slot(number)
      }
      Ship(address~) => {
        checked(field.check_children(1))
        let child = checked(
          checked(field.case(3)).descend(Some(@core.Field(4))),
        )
        Ship(address=copy_strings(address, child))
      }
      Secret =>
        return Err(
          @core.ReflectError::new(@core.ProjectionUnavailable, [@core.Field(3)]),
        )
    }
    let private_root = checked(root.descend(None))
    checked(private_root.check_children(user.secret_token.length()))
    let secret_token = []
    for i, row in user.secret_token {
      secret_token.push(
        copy_strings(row, checked(private_root.descend(Some(@core.Index(i))))),
      )
    }
    Ok({ display_name: user.display_name, labels, delivery, secret_token, })
  } catch {
    SamplingFailure(error) => Err(error)
  }
}

///|
fn decode_strings(value : @core.Value) -> Array[String] {
  value.items().unwrap().map(item => item.as_string().unwrap())
}

///|
fn apply_profile(
  user : UserProfile,
  edit : @write.Edit,
) -> Result[UserProfile, @write.EditFailure[String]] {
  let value = edit.replacement()
  match edit.path() {
    [@core.Field(1)] => {
      let name = value.as_string().unwrap()
      if name == "reserved" {
        return Err(@write.Rejected("taken", edit.path()))
      }
      Ok({ ..user, display_name: name, })
    }
    [@core.Field(2)] => Ok({ ..user, labels: decode_strings(value), })
    [@core.Field(2), @core.Index(i)] => {
      user.labels[i] = value.as_string().unwrap()
      Ok(user)
    }
    [@core.Field(3)] => {
      let delivery = match value.case_id().unwrap() {
        1 => Delivery::Collect
        2 => Slot(value.get_index(0).unwrap().as_int().unwrap())
        3 => Ship(address=decode_strings(value.get_field(4).unwrap()))
        _ => return Err(@write.Unsupported)
      }
      Ok({ ..user, delivery, })
    }
    [@core.Field(3), @core.Case(2), @core.Index(0)] =>
      Ok({ ..user, delivery: Slot(value.as_int().unwrap()), })
    [@core.Field(3), @core.Case(3), @core.Field(4), @core.Index(i)] => {
      if user.delivery is Ship(address~) {
        address[i] = value.as_string().unwrap()
        return Ok(user)
      }
      Err(@write.Unsupported)
    }
    _ => Err(@write.Unsupported)
  }
}

///|
fn owner(
  schema : Schema,
  authorize~ : (Array[@core.PathSegment], Bool) -> Bool = fn(path, _) {
    !(path is [@core.Field(7), ..])
  },
  apply~ : (UserProfile, @write.Edit) -> Result[
    UserProfile,
    @write.EditFailure[String],
  ] = apply_profile,
) -> (@write.Rebuilder[UserProfile, String], @write.WriteGrant[UserProfile]) {
  @write.Rebuilder::new(schema.reader(), authorize, copy_user, apply, fn(user) {
    if user.display_name == "" {
      Err(("empty", [@core.Field(1)]))
    } else {
      Ok(())
    }
  })
}

///|
fn user() -> UserProfile {
  let shared = ["SENTINEL-PRIVATE"]
  {
    display_name: "Ada",
    labels: ["A", "B"],
    delivery: Ship(address=["west"]),
    secret_token: [shared, shared],
  }
}

///|
fn edit(
  path : Array[@core.PathSegment],
  replacement : @core.Value,
) -> @write.Edit {
  @write.Edit::replace(path, replacement).unwrap()
}

///|
fn string(text : String) -> @core.Value {
  @core.Value::string(text).unwrap()
}

///|
fn[T, E] expect_failure(
  result : Result[T, @write.MutationFailure[E]],
  code : @write.WriteCode,
  path : Array[@core.PathSegment],
  index : Int32?,
) -> Unit raise {
  guard result is Err(@write.Adapt(error)) else {
    fail("expected an adaptation failure")
  }
  assert_eq(error.code(), code)
  assert_eq(error.edit_index(), index)
  error.path().clear()
  assert_eq(error.path(), path)
}

///|
test "W-01 W-05 transaction preserves private state, splits aliases and isolates later snapshots" {
  let schema = schema()
  let (writer, grant) = owner(schema)
  let source = user()
  let limits = @write.RebuildLimits::default()
  let writes = [
    edit([@core.Field(1)], string("Bo")),
    edit([@core.Field(2), @core.Index(1)], string("new")),
    edit(
      [@core.Field(3), @core.Case(3), @core.Field(4), @core.Index(0)],
      string("east"),
    ),
  ]
  let rebuilt = @write.rebuild(
    writer,
    source,
    grant,
    writes,
    schema.registry,
    limits,
  ).unwrap()
  assert_eq(rebuilt.display_name, "Bo")
  assert_eq(rebuilt.labels, ["A", "new"])
  assert_eq(source.display_name, "Ada")
  assert_eq(source.labels, ["A", "B"])
  assert_eq(rebuilt.secret_token, source.secret_token)
  let projection = @access.snapshot(
    schema.reader(),
    rebuilt,
    schema.registry,
    @access.SnapshotLimits::default(),
  ).unwrap()
  assert_eq(projection.get_field(1).unwrap().as_string(), Ok("Bo"))
  assert_eq(
    projection.get_field(2).unwrap().get_index(1).unwrap().as_string(),
    Ok("new"),
  )
  assert_eq(projection.fields().unwrap().length(), 3)
  assert_true(projection.get_field(7) is Err(_))
  guard rebuilt.delivery is Ship(address~) else { fail("delivery changed") }
  assert_eq(address, ["east"])
  address[0] = "south"
  guard source.delivery is Ship(address=original) else {
    fail("source delivery changed")
  }
  assert_eq(original, ["west"])
  original[0] = "north"
  assert_eq(address, ["south"])
  assert_eq(
    projection
    .get_field(3)
    .unwrap()
    .get_field(4)
    .unwrap()
    .get_index(0)
    .unwrap()
    .as_string(),
    Ok("east"),
  )
  rebuilt.secret_token[0][0] = "new private"
  assert_eq(rebuilt.secret_token[1][0], "SENTINEL-PRIVATE")
  assert_eq(source.secret_token[0][0], "SENTINEL-PRIVATE")
  source.secret_token[1][0] = "old private"
  assert_eq(source.secret_token[0][0], "old private")
  assert_eq(rebuilt.secret_token[1][0], "SENTINEL-PRIVATE")
  source.labels[0] = "old"
  rebuilt.labels[1] = "changed"
  assert_eq(rebuilt.labels[0], "A")
  assert_eq(source.labels[1], "B")
}

///|
test "W-01 whole collection and unit tuple named enum replacements" {
  let schema = schema()
  let (writer, grant) = owner(schema)
  let labels = @core.Value::array(schema.strings, [string("east")]).unwrap()
  let deliveries = [
    @core.Value::enum_unit(schema.delivery, 1).unwrap(),
    @core.Value::enum_tuple(schema.delivery, 2, [@core.Value::int(5)]).unwrap(),
    @core.Value::enum_named(schema.delivery, 3, [(4, labels)]).unwrap(),
  ]
  for i, delivery in deliveries {
    let updated = @write.rebuild(
      writer,
      user(),
      grant,
      [edit([@core.Field(2)], labels), edit([@core.Field(3)], delivery)],
      schema.registry,
      @write.RebuildLimits::default(),
    ).unwrap()
    assert_eq(updated.labels, ["east"])
    assert_true(
      match (i, updated.delivery) {
        (0, Collect) | (1, Slot(5)) => true
        (2, Ship(address~)) => address == ["east"]
        _ => false
      },
    )
  }
}

///|
test "W-02 W-03 authorization, sealed grants, overlap and first error precede callbacks" {
  let schema = schema()
  let limits = @write.RebuildLimits::default()
  let (writer, grant) = owner(schema, authorize=fn(path, _) {
    let allowed = match path {
      [@core.Field(7)]
      | [@core.Field(3), @core.Case(2)]
      | [@core.Field(2), @core.Index(1)] => false
      _ => true
    }
    path.clear()
    allowed
  })
  let (_, wrong) = owner(schema)
  let source = user()
  let name = edit([@core.Field(1)], string("Bo"))
  let labels = edit(
    [@core.Field(2)],
    @core.Value::array(schema.strings, []).unwrap(),
  )
  let first = edit([@core.Field(2), @core.Index(0)], string("B"))
  let run = fn(batch) {
    @write.rebuild(writer, source, grant, batch, schema.registry, limits)
  }
  expect_failure(
    @write.rebuild(writer, source, wrong, [], schema.registry, limits),
    @write.WriteUnavailable,
    [],
    None,
  )
  expect_failure(run([]), @write.InvalidPatch, [], None)
  expect_failure(
    run([edit([], string("value"))]),
    @write.InvalidPatch,
    [],
    Some(0),
  )
  expect_failure(
    run([edit([@core.Field(3), @core.Case(1)], string("v"))]),
    @write.InvalidPatch,
    [@core.Field(3), @core.Case(1)],
    Some(0),
  )
  for batch in [[name, name], [labels, first], [first, labels]] {
    expect_failure(run(batch), @write.InvalidPatch, batch[1].path(), Some(1))
  }
  for id in [7, 8] {
    expect_failure(
      run([edit([@core.Field(id), @core.Field(777)], string("v"))]),
      @write.UnknownField,
      [@core.Field(id)],
      Some(0),
    )
  }
  for i in [-1, 1, 2] {
    let path = [@core.PathSegment::Field(2), @core.Index(i)]
    expect_failure(
      run([edit(path, string("v"))]),
      @write.IndexOutOfBounds,
      path,
      Some(0),
    )
  }
  let denied = @core.Value::enum_tuple(schema.delivery, 2, [@core.Value::int(5)]).unwrap()
  expect_failure(
    run([edit([@core.Field(3)], denied)]),
    @write.UnknownCase,
    [@core.Field(3), @core.Case(2)],
    Some(0),
  )
  expect_failure(
    run([edit([@core.Field(3), @core.Case(1), @core.Index(0)], string("v"))]),
    @write.UnknownCase,
    [@core.Field(3), @core.Case(1)],
    Some(0),
  )
  expect_failure(
    run([edit([@core.Field(3), @core.Field(4)], string("v"))]),
    @write.KindMismatch,
    [@core.Field(3)],
    Some(0),
  )
  expect_failure(
    run([edit([@core.Field(1)], denied)]),
    @write.KindMismatch,
    [@core.Field(1)],
    Some(0),
  )
  let wrong_type = edit([@core.Field(1)], @core.Value::int(1))
  expect_failure(
    run([first, wrong_type]),
    @write.TypeMismatch,
    [@core.Field(1)],
    Some(1),
  )
  expect_failure(
    run([wrong_type, edit([@core.Field(7)], denied)]),
    @write.UnknownField,
    [@core.Field(7)],
    Some(1),
  )
  let hidden = { ..source, delivery: Secret, }
  expect_failure(
    @write.rebuild(writer, hidden, grant, [name], schema.registry, limits),
    @write.ProjectionUnavailable,
    [@core.Field(3)],
    None,
  )
  let empty = @registry.RegistryBuilder::new().freeze().unwrap()
  expect_failure(
    @write.rebuild(writer, user(), grant, [name], empty, limits),
    @write.UnknownType,
    [],
    None,
  )
}

///|
test "W-04 later decoder and final business failures discard every private change" {
  let schema = schema()
  let (writer, grant) = owner(schema)
  let source = user()
  let external_labels = source.labels
  let limits = @write.RebuildLimits::default()
  for (name, expected) in [("reserved", "taken"), ("", "empty")] {
    let batch = [
      edit([@core.Field(2), @core.Index(0)], string("changed")),
      edit([@core.Field(1)], string(name)),
    ]
    let result = @write.rebuild(
      writer,
      source,
      grant,
      batch,
      schema.registry,
      limits,
    )
    guard result is Err(@write.Business(error, path)) else {
      fail("expected domain rejection")
    }
    assert_eq(error, expected)
    assert_eq(path, [@core.Field(1)])
    assert_eq(external_labels, ["A", "B"])
    assert_eq(source.secret_token[0][0], "SENTINEL-PRIVATE")
    assert_eq(source.display_name, "Ada")
  }
}

///|
test "W-02 W-04 owner cannot leak hidden error paths or modify unrelated projected data" {
  let schema = schema()
  let batch = [edit([@core.Field(1)], string("Bo"))]
  let limits = @write.RebuildLimits::default()
  for mode in [0, 1, 2, 3] {
    let (writer, grant) = owner(schema, apply=fn(user, _) {
      match mode {
        0 => Ok(user)
        1 => Ok({ ..user, display_name: "Bo", labels: [], })
        2 => Err(@write.Rejected("hidden", [@core.Field(777)]))
        _ => Err(@write.Unsupported)
      }
    })
    let result = @write.rebuild(
      writer,
      user(),
      grant,
      batch,
      schema.registry,
      limits,
    )
    match mode {
      0 => expect_failure(result, @write.InvalidAdapter, [@core.Field(1)], None)
      1 => expect_failure(result, @write.InvalidAdapter, [@core.Field(2)], None)
      2 => expect_failure(result, @write.InvalidAdapter, [], Some(0))
      _ =>
        expect_failure(
          result,
          @write.UnsupportedType,
          [@core.Field(1)],
          Some(0),
        )
    }
  }
}

///|
test "W-02 W-04 a hidden branch introduced by the owner is an invalid candidate" {
  let s = schema()
  let source = user()
  let original = source.labels
  let corrupt = Ref(true)
  let (writer, grant) = owner(s, apply=fn(candidate, request) {
    if corrupt.val {
      candidate.labels[0] = "discarded"
      return Ok({ ..candidate, delivery: Secret, })
    }
    apply_profile(candidate, request)
  })
  let request = [edit([@core.Field(1)], string("Bo"))]
  let run = fn(user) {
    @write.rebuild(writer, user, grant, request, s.registry, bounds())
  }
  expect_failure(
    run({ ..source, delivery: Secret, }),
    @write.ProjectionUnavailable,
    [@core.Field(3)],
    None,
  )
  expect_failure(run(source), @write.InvalidAdapter, [@core.Field(3)], None)
  assert_eq(original, ["A", "B"])
  assert_true(source.delivery is Ship(address=["west"]))
  corrupt.val = false
  let result = run(source).unwrap()
  assert_eq(result.display_name, "Bo")
  assert_true(result.delivery is Ship(address=["west"]))
}

///|
test "W-02 W-03 diagnostic names identify each public category without payloads" {
  let codes : Array[(@write.WriteCode, String)] = [
    (WriteUnavailable, "WriteUnavailable"),
    (InvalidPatch, "InvalidPatch"),
    (UnknownType, "UnknownType"),
    (UnsupportedType, "UnsupportedType"),
    (KindMismatch, "KindMismatch"),
    (TypeMismatch, "TypeMismatch"),
    (UnknownField, "UnknownField"),
    (UnknownCase, "UnknownCase"),
    (IndexOutOfBounds, "IndexOutOfBounds"),
    (ProjectionUnavailable, "ProjectionUnavailable"),
    (LimitExceeded, "LimitExceeded"),
    (InvalidAdapter, "InvalidAdapter"),
  ]
  for i, (code, name) in codes {
    assert_eq(@debug.to_string(code), name)
    for j, (other, _) in codes {
      assert_eq(code == other, i == j)
    }
  }
}

///|
test "W-02 W-03 owner domain paths cannot carry a hidden suffix across a changed branch" {
  let s = schema()
  let source = { ..user(), delivery: Collect, }
  let delivery = @core.Value::enum_tuple(s.delivery, 2, [@core.Value::int(5)]).unwrap()
  let edits = [
    edit([@core.Field(3)], delivery),
    edit([@core.Field(1)], string("Bo")),
  ]
  let path : Array[@core.PathSegment] = [Field(3), Case(2), Index(0)]
  let (writer, grant) = owner(s, apply=fn(user, request) {
    if request.path() is [@core.Field(1)] {
      return Err(@write.Rejected("conflict", path))
    }
    apply_profile(user, request)
  })
  let run = fn() {
    @write.rebuild(writer, source, grant, edits, s.registry, bounds())
  }
  guard run() is Err(@write.Business("conflict", public_path)) else {
    fail("expected a public domain error on the replacement branch")
  }
  path.push(Field(99999))
  assert_eq(public_path, [Field(3), Case(2), Index(0)])
  expect_failure(run(), @write.InvalidAdapter, [], Some(1))
  assert_true(source.delivery is Collect)
  assert_eq(source.display_name, "Ada")
}
