///|
test "RF-VAL-01 cached composite children obey remaining session depth" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let option_type = @core.TypeRef::builtin(@core.Option, [int_type]).unwrap()
  let packet_type = @core.TypeRef::named(
    @core.TypeKey::new("test.snapshot.session", "Packet", 1).unwrap(),
    [],
  ).unwrap()
  let field = @core.FieldDesc::new(7, "slot", option_type).unwrap()
  let descriptor = @core.TypeDesc::structure(packet_type, 0, [field]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([descriptor]).unwrap()
  let registry = builder.freeze().unwrap()
  let completed_children : Array[Int32] = []
  let adapter = @access.Adapter::new(packet_type, fn(
    _source : Int32,
    session : @access.SnapshotSession,
  ) {
    let slot = match session.descend(@core.PathSegment::Field(7)) {
      Ok(child) => child
      Err(error) => return Err(error)
    }
    let wrapped = match slot.some(option_type, @core.Value::int(7)) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    completed_children.push(wrapped.depth())
    session.structure(descriptor, [(7, wrapped)])
  })

  let short_limits = @access.SnapshotLimits::new(1, 3, 1, 0).unwrap()
  match @access.snapshot(adapter, 0, registry, short_limits) {
    Ok(_) => abort("the cached child exceeds the remaining depth")
    Err(error) => {
      assert_eq(error.code(), @core.LimitExceeded)
      assert_eq(error.path(), [
        @core.PathSegment::Field(7),
        @core.PathSegment::Index(0),
      ])
    }
  }
  assert_eq(completed_children, [])

  let exact_limits = @access.SnapshotLimits::new(2, 3, 1, 0).unwrap()
  let snapshot = @access.snapshot(adapter, 0, registry, exact_limits).unwrap()
  assert_eq(completed_children, [1])
  assert_eq(snapshot.depth(), 2)
  assert_eq(snapshot.node_count(), 3)
  assert_eq(
    snapshot.get_field(7).unwrap().as_option().unwrap().unwrap().as_int(),
    Ok(7),
  )
}

///|
test "RF-VAL-01 each factory preflights the full cached subtree before publication" {
  let number = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let cached_type = @core.TypeRef::builtin(@core.Option, [number]).unwrap()
  let cached = @core.Value::some(cached_type, @core.Value::int(12)).unwrap()
  let record_type = @core.TypeRef::named(
    @core.TypeKey::new("test.depth", "Record", 1).unwrap(),
    [],
  ).unwrap()
  let event_type = @core.TypeRef::named(
    @core.TypeKey::new("test.depth", "Event", 1).unwrap(),
    [],
  ).unwrap()
  let field = @core.FieldDesc::new(4, "child", cached_type).unwrap()
  let record = @core.TypeDesc::structure(record_type, 0, [field]).unwrap()
  let tuple = @core.CasePayload::tuple([cached_type]).unwrap()
  let named = @core.CasePayload::named([field]).unwrap()
  let event = @core.TypeDesc::enumeration(event_type, 0, [
    @core.CaseDesc::new(5, "Tuple", tuple).unwrap(),
    @core.CaseDesc::new(6, "Named", named).unwrap(),
  ]).unwrap()
  let sequence = @core.TypeRef::builtin(@core.Array, [cached_type]).unwrap()
  let optional = @core.TypeRef::builtin(@core.Option, [cached_type]).unwrap()
  let either = @core.TypeRef::builtin(@core.Result, [cached_type, cached_type]).unwrap()
  let root = @core.TypeRef::named(
    @core.TypeKey::new("test.depth", "Root", 1).unwrap(),
    [],
  ).unwrap()
  fn check(
    slot_type : @core.TypeRef,
    suffix : Array[@core.PathSegment],
    attach : (@access.SnapshotSession) -> Result[
      @core.Value,
      @core.ReflectError,
    ],
  ) -> Unit raise {
    let slot = @core.FieldDesc::new(7, "slot", slot_type).unwrap()
    let descriptor = @core.TypeDesc::structure(root, 0, [slot]).unwrap()
    let builder = @registry.RegistryBuilder::new()
    builder.add_batch([descriptor, record, event]).unwrap()
    let registry = builder.freeze().unwrap()
    let completed : Array[Int32] = []
    let adapter = @access.Adapter::new(root, fn(_source : Unit, session) {
      let child = match session.descend(@core.Field(7)) {
        Ok(child) => child
        Err(error) => return Err(error)
      }
      let value = match attach(child) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      completed.push(value.depth())
      session.structure(descriptor, [(7, value)])
    })
    let short = @access.SnapshotLimits::new(2, 4, 1, 0).unwrap()
    match @access.snapshot(adapter, (), registry, short) {
      Ok(_) => abort("a prebuilt grandchild exceeded the session depth")
      Err(error) => {
        assert_eq(error.code(), @core.LimitExceeded)
        assert_eq(error.path(), [@core.Field(7)] + suffix)
      }
    }
    assert_eq(completed, [])
    let exact = @access.SnapshotLimits::new(3, 4, 1, 0).unwrap()
    let snapshot = @access.snapshot(adapter, (), registry, exact).unwrap()
    assert_eq(completed, [2])
    assert_eq(snapshot.depth(), 3)
    assert_eq(snapshot.node_count(), 4)
    assert_true(snapshot.get_field(7).unwrap().type_ref() == slot_type)
  }
  check(record_type, [@core.Field(4)], s => s.structure(record, [(4, cached)]))
  check(event_type, [@core.Case(5), @core.Index(0)], s => {
    s.enum_tuple(event, 5, [cached])
  })
  check(event_type, [@core.Case(6), @core.Field(4)], s => {
    s.enum_named(event, 6, [(4, cached)])
  })
  check(sequence, [@core.Index(0)], s => s.array(sequence, [cached]))
  check(optional, [@core.Index(0)], s => s.some(optional, cached))
  check(either, [@core.Index(0)], s => s.ok(either, cached))
  check(either, [@core.Index(0)], s => s.err(either, cached))
}
