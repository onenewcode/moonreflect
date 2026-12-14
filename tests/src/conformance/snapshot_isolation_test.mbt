///|
fn snapshot_isolation_error(
  code : @core.ErrorCode,
  path : Array[@core.PathSegment],
) -> @core.ReflectError {
  @core.ReflectError::new(code, path)
}

///|
fn snapshot_isolation_array(
  source : Array[Array[Int32]],
  session : @access.SnapshotSession,
  row_ref : @core.TypeRef,
  matrix_ref : @core.TypeRef,
  reads : Array[Int32],
) -> Result[@core.Value, @core.ReflectError] {
  match session.check_children(source.length()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let rows : Array[@core.Value] = []
  for row_index in 0..<source.length() {
    let row_session = match
      session.descend(@core.PathSegment::Index(row_index)) {
      Err(error) => return Err(error)
      Ok(child) => child
    }
    let row = source[row_index]
    match row_session.check_children(row.length()) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    let values : Array[@core.Value] = []
    for index in 0..<row.length() {
      let cell_session = match
        row_session.descend(@core.PathSegment::Index(index)) {
        Err(error) => return Err(error)
        Ok(child) => child
      }
      reads[0] = reads[0] + 1
      match cell_session.int(row[index]) {
        Err(error) => return Err(error)
        Ok(value) => values.push(value)
      }
    }
    match row_session.array(row_ref, values) {
      Err(error) => return Err(error)
      Ok(value) => rows.push(value)
    }
  }
  session.array(matrix_ref, rows)
}

///|
test "RF-VAL-01 recursive Map projection isolates shared nested source and query arrays" {
  let int_ref = @core.TypeRef::builtin(@core.BuiltinTag::Int, []).unwrap()
  let row_ref = @core.TypeRef::builtin(@core.BuiltinTag::Array, [int_ref]).unwrap()
  let matrix_ref = @core.TypeRef::builtin(@core.BuiltinTag::Array, [row_ref]).unwrap()
  let root_ref = @core.TypeRef::named(
    @core.TypeKey::new("test.snapshot.isolation", "MapRoot", 1).unwrap(),
    [],
  ).unwrap()
  let root_desc = @core.TypeDesc::structure(root_ref, 0, [
    @core.FieldDesc::new(1, "primary", matrix_ref).unwrap(),
    @core.FieldDesc::new(2, "secondary", matrix_ref).unwrap(),
  ]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([root_desc]).unwrap()
  let registry = builder.freeze().unwrap()

  let shared_row = [1, 2]
  let primary_rows = [shared_row, [3]]
  let secondary_rows = [shared_row]
  let source : Map[String, Array[Array[Int32]]] = Map([])
  source.set("primary", primary_rows)
  source.set("secondary", secondary_rows)
  source.set("private-map-entry", [[-70193]])
  let reads = [0]
  let adapter = @access.Adapter::new(root_ref, fn(
    source : Map[String, Array[Array[Int32]]],
    session : @access.SnapshotSession,
  ) {
    let primary_source = match source.get("primary") {
      Some(value) => value
      None => return Err(snapshot_isolation_error(@core.UnknownField, []))
    }
    let primary_session = match session.descend(@core.PathSegment::Field(1)) {
      Err(error) => return Err(error)
      Ok(child) => child
    }
    let primary = match
      snapshot_isolation_array(
        primary_source, primary_session, row_ref, matrix_ref, reads,
      ) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    let secondary_source = match source.get("secondary") {
      Some(value) => value
      None => return Err(snapshot_isolation_error(@core.UnknownField, []))
    }
    let secondary_session = match session.descend(@core.PathSegment::Field(2)) {
      Err(error) => return Err(error)
      Ok(child) => child
    }
    let secondary = match
      snapshot_isolation_array(
        secondary_source, secondary_session, row_ref, matrix_ref, reads,
      ) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    session.structure(root_desc, [(1, primary), (2, secondary)])
  })

  let failed_limits = @access.SnapshotLimits::new(3, 10, 2, 0).unwrap()
  match @access.snapshot(adapter, source, registry, failed_limits) {
    Err(error) => {
      assert_eq(error.code(), @core.LimitExceeded)
      assert_eq(error.path(), [
        @core.PathSegment::Field(2),
        @core.PathSegment::Index(0),
        @core.PathSegment::Index(1),
      ])
      let diagnostic = @debug.to_string(error)
      assert_false(diagnostic.contains("private-map-entry"))
      assert_false(diagnostic.contains("-70193"))
    }
    Ok(_) => abort("the second shared nested row occurrence exceeds ten nodes")
  }
  assert_eq(reads[0], 4)
  assert_eq(shared_row, [1, 2])
  assert_eq(primary_rows[0], [1, 2])
  assert_eq(secondary_rows[0], [1, 2])

  let exact_limits = @access.SnapshotLimits::new(3, 11, 2, 0).unwrap()
  let snapshot = @access.snapshot(adapter, source, registry, exact_limits).unwrap()
  assert_eq(reads[0], 9)
  assert_eq(snapshot.node_count(), 11)
  assert_eq(snapshot.depth(), 3)

  shared_row[0] = 90
  primary_rows.clear()
  source.set("primary", [[7]])
  source.set("secondary", [[8]])
  let fields = snapshot.fields().unwrap()
  fields.clear()
  assert_eq(snapshot.fields().unwrap().length(), 2)

  let primary = snapshot.get_field(1).unwrap()
  let primary_rows_copy = primary.items().unwrap()
  primary_rows_copy.clear()
  assert_eq(primary.items().unwrap().length(), 2)
  let primary_shared_row = primary.get_index(0).unwrap()
  let primary_values_copy = primary_shared_row.items().unwrap()
  primary_values_copy[0] = @core.Value::int(900)
  assert_eq(primary_shared_row.get_index(0).unwrap().as_int(), Ok(1))
  assert_eq(primary_shared_row.get_index(1).unwrap().as_int(), Ok(2))
  assert_eq(primary.get_index(1).unwrap().get_index(0).unwrap().as_int(), Ok(3))

  let secondary_shared_row = snapshot
    .get_field(2)
    .unwrap()
    .get_index(0)
    .unwrap()
  assert_eq(secondary_shared_row.get_index(0).unwrap().as_int(), Ok(1))
  assert_eq(secondary_shared_row.get_index(1).unwrap().as_int(), Ok(2))
  assert_eq(primary_rows_copy.length(), 0)
  assert_eq(fields.length(), 0)
  assert_eq(primary_values_copy[0].as_int(), Ok(900))

  assert_eq(shared_row, [90, 2])
  assert_eq(primary_rows.length(), 0)
  assert_eq(source.get("primary").unwrap(), [[7]])
  assert_eq(source.get("secondary").unwrap(), [[8]])
  assert_eq(source.get("private-map-entry").unwrap(), [[-70193]])
  let refreshed = @access.snapshot(adapter, source, registry, exact_limits).unwrap()
  assert_eq(reads[0], 11)
  let new_primary = refreshed.get_field(1).unwrap().get_index(0).unwrap()
  let new_secondary = refreshed.get_field(2).unwrap().get_index(0).unwrap()
  assert_eq(new_primary.get_index(0).unwrap().as_int(), Ok(7))
  assert_eq(new_secondary.get_index(0).unwrap().as_int(), Ok(8))
  assert_eq(secondary_shared_row.get_index(0).unwrap().as_int(), Ok(1))
}

///|
test "RF-VAL-01 escaped inputs and queries isolate Named Result Option arrays and errors" {
  let scalar = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let row = @core.TypeRef::builtin(@core.Array, [scalar]).unwrap()
  let optional = @core.TypeRef::builtin(@core.Option, [row]).unwrap()
  let result = @core.TypeRef::builtin(@core.Result, [scalar, optional]).unwrap()
  let choice = @core.TypeRef::named(
    @core.TypeKey::new("test.snapshot.isolation", "Choice", 1).unwrap(),
    [],
  ).unwrap()
  let members = [@core.FieldDesc::new(23, "error", result).unwrap()]
  let payload = @core.CasePayload::named(members).unwrap()
  let cases = [@core.CaseDesc::new(7, "public", payload).unwrap()]
  let descriptor = @core.TypeDesc::enumeration(choice, 0, cases).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([descriptor]).unwrap()
  let registry = builder.freeze().unwrap()
  members.clear()
  cases.clear()
  registry.descriptors().clear()
  let queried = registry.lookup(choice).unwrap().cases().unwrap()
  queried[0].payload().fields().unwrap().clear()
  queried.clear()
  let source = [@core.Value::int(12), @core.Value::int(19)]
  let supplied : Array[(Int32, @core.Value)] = []
  let adapter = @access.Adapter::new(choice, fn(
    input : Array[@core.Value],
    session : @access.SnapshotSession,
  ) {
    if input.is_empty() {
      return session.projection_unavailable()
    }
    match session.check_children(input.length()) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    let array = @core.Value::array(row, input).unwrap()
    let some = @core.Value::some(optional, array).unwrap()
    let failure = @core.Value::err(result, some).unwrap()
    supplied.push((23, failure))
    session.enum_named(descriptor, 7, supplied)
  })
  let limits = @access.SnapshotLimits::new(4, 6, 2, 0).unwrap()
  let hidden = @access.snapshot(adapter, [], registry, limits)
  match hidden {
    Ok(_) => abort("a hidden source branch cannot publish a Value")
    Err(error) => {
      assert_eq(error.code(), @core.ProjectionUnavailable)
      error.path().push(@core.Case(91))
      assert_eq(error.path(), [])
    }
  }
  let value = @access.snapshot(adapter, source, registry, limits).unwrap()
  assert_eq(value.node_count(), 6)
  assert_eq(value.depth(), 4)
  supplied.clear()
  source[0] = @core.Value::int(55)
  let first = value.fields().unwrap()
  let second = value.fields().unwrap()
  first.clear()
  assert_eq(second.length(), 1)
  assert_eq(second[0].0, 23)
  second[0] = (99, @core.Value::unit())
  let original = value.get_case(7).unwrap().get_field(23).unwrap()
  let stored = match original.as_result().unwrap() {
    Ok(_) => abort("an Err payload changed variant")
    Err(child) => child.as_option().unwrap().unwrap()
  }
  let items = stored.items().unwrap()
  let nested = stored.items().unwrap()
  items[1] = @core.Value::int(88)
  assert_eq(nested[1].as_int(), Ok(19))
  nested.clear()
  assert_eq(stored.get_index(0).unwrap().as_int(), Ok(12))
  assert_eq(stored.get_index(1).unwrap().as_int(), Ok(19))
  assert_eq(source[0].as_int(), Ok(55))
  assert_eq(source[1].as_int(), Ok(19))
  let paths : Array[Array[@core.PathSegment]] = []
  let visitor = @access.ValueVisitor::new(
    fn(_, _, path, _) {
      path.clear()
      Ok(())
    },
    fn(_, _, path, _) {
      paths.push(path)
      Ok(())
    },
  )
  assert_true(
    @access.walk(value, visitor, @access.WalkLimits::default()) ==
    @access.Completed,
  )
  assert_eq(paths.length(), 6)
  assert_eq(paths[0], [
    @core.Case(7),
    @core.Field(23),
    @core.Index(0),
    @core.Index(0),
    @core.Index(0),
  ])
  paths[0].clear()
  assert_eq(paths[1], [
    @core.Case(7),
    @core.Field(23),
    @core.Index(0),
    @core.Index(0),
    @core.Index(1),
  ])
  assert_eq(paths[5], [])
  let refreshed = @access.snapshot(adapter, source, registry, limits).unwrap()
  match refreshed.get_field(23).unwrap().as_result().unwrap() {
    Ok(_) => abort("a refreshed Err changed variant")
    Err(child) =>
      assert_eq(
        child.as_option().unwrap().unwrap().get_index(0).unwrap().as_int(),
        Ok(55),
      )
  }
  assert_eq(stored.get_index(0).unwrap().as_int(), Ok(12))
}

///|
test "RF-VAL-01 RF-ERR-01 Case reservations and existing subtree charges have independent boundaries" {
  let text = @core.TypeRef::builtin(@core.String, []).unwrap()
  let row = @core.TypeRef::builtin(@core.Array, [text]).unwrap()
  let pair = @core.TypeRef::named(
    @core.TypeKey::new("test.snapshot.budget", "Pair", 1).unwrap(),
    [],
  ).unwrap()
  let payload = @core.CasePayload::tuple([row, row]).unwrap()
  let descriptor = @core.TypeDesc::enumeration(pair, 0, [
    @core.CaseDesc::new(7, "rows", payload).unwrap(),
  ]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([descriptor]).unwrap()
  let registry = builder.freeze().unwrap()
  let item = @core.Value::string("🚀").unwrap()
  let shared = @core.Value::array(row, [item, item]).unwrap()
  let depths : Array[Int32] = []
  let adapter = @access.Adapter::new(pair, fn(value : @core.Value, session) {
    let selected = session.case(7)
    depths.push(selected.depth())
    for index in [0, 0, 1] {
      match selected.descend(@core.Index(index)) {
        Err(error) => return Err(error)
        Ok(child) => depths.push(child.depth())
      }
    }
    depths.push(session.depth())
    session.enum_tuple(descriptor, 7, [value, value])
  })
  for
    (depth, nodes, children, bytes, path) in [
      (0, 0, 0, 0, []),
      (0, 7, 2, 4, [@core.Case(7), @core.Index(0)]),
      (2, 2, 2, 4, [@core.Case(7), @core.Index(1)]),
      (2, 4, 2, 4, [@core.Case(7), @core.Index(0)]),
      (2, 6, 2, 4, [@core.Case(7), @core.Index(1)]),
      (1, 7, 2, 4, [@core.Case(7), @core.Index(0)]),
      (2, 7, 1, 4, []),
      (2, 7, 2, 3, [@core.Case(7), @core.Index(0), @core.Index(0)]),
    ] {
    depths.clear()
    let limits = @access.SnapshotLimits::new(depth, nodes, children, bytes).unwrap()
    match @access.snapshot(adapter, shared, registry, limits) {
      Ok(_) => abort("a failed precheck or validation must not publish a pair")
      Err(error) => {
        assert_eq(error.code(), @core.LimitExceeded)
        assert_eq(error.path(), path)
      }
    }
    if nodes == 0 {
      assert_eq(depths, [])
    } else if depth == 0 {
      assert_eq(depths, [0])
    } else if nodes == 2 {
      assert_eq(depths, [0, 1, 1])
    } else {
      assert_eq(depths, [0, 1, 1, 1, 0])
    }
  }
  depths.clear()
  let exact = @access.SnapshotLimits::new(2, 7, 2, 4).unwrap()
  let result = @access.snapshot(adapter, shared, registry, exact).unwrap()
  assert_eq(depths, [0, 1, 1, 1, 0])
  assert_eq(result.depth(), 2)
  assert_eq(result.node_count(), 7)
  assert_eq(result.case_id(), Ok(7))
  for index in 0..<2 {
    let child = result.get_index(index).unwrap()
    assert_eq(child.node_count(), 3)
    assert_eq(child.get_index(1).unwrap().as_string(), Ok("🚀"))
  }
}
