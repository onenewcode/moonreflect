///|
/// A non-serializing consumer: count the public graph without knowing any
/// application type. Edges retain multiplicity; descriptors are visited once.
/// The report is (nodes, edges, fields, cases, tuple payload items).
fn inspect_metadata(
  registry : @registry.Registry,
) -> Result[(Int32, Int32, Int32, Int32, Int32), @core.ReflectError] {
  let pending = registry.descriptors().map(fn(desc) { desc.type_ref() })
  let visited : Map[@core.TypeRef, Bool] = Map([])
  let mut cursor = 0
  let mut edges = 0
  let mut fields = 0
  let mut cases = 0
  let mut tuple_items = 0
  while cursor < pending.length() {
    let type_ref = pending[cursor]
    cursor = cursor + 1
    if visited.contains(type_ref) {
      continue
    }
    let desc = match registry.lookup(type_ref) {
      Ok(desc) => desc
      Err(error) => return Err(error)
    }
    visited.set(type_ref, true)
    let refs = type_ref.args()
    match desc.kind() {
      @core.TypeKind::Struct => {
        let members = match desc.fields() {
          Ok(members) => members
          Err(error) => return Err(error)
        }
        fields = fields + members.length()
        for field in members {
          refs.push(field.type_ref())
        }
      }
      @core.TypeKind::Enum => {
        let variants = match desc.cases() {
          Ok(variants) => variants
          Err(error) => return Err(error)
        }
        cases = cases + variants.length()
        for variant in variants {
          let payload = variant.payload()
          match payload.kind() {
            @core.PayloadKind::Unit => ()
            @core.PayloadKind::Tuple => {
              let items = match payload.items() {
                Ok(items) => items
                Err(error) => return Err(error)
              }
              tuple_items = tuple_items + items.length()
              for item in items {
                refs.push(item)
              }
            }
            @core.PayloadKind::Named => {
              let members = match payload.fields() {
                Ok(members) => members
                Err(error) => return Err(error)
              }
              fields = fields + members.length()
              for field in members {
                refs.push(field.type_ref())
              }
            }
          }
        }
      }
      @core.TypeKind::Scalar
      | @core.TypeKind::Array
      | @core.TypeKind::Option
      | @core.TypeKind::Result => ()
    }
    edges = edges + refs.length()
    for target in refs {
      pending.push(target)
    }
  }
  Ok((visited.length(), edges, fields, cases, tuple_items))
}

///|
test "RF-META-01 generic inspector handles new types and finite recursive graphs" {
  let node = reg_ref("InspectNode", [])
  let option_node = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Option, [node]),
  )
  let node_desc = reg_struct(node, [
    reg_field(1, "next", option_node),
    reg_field(2, "value", int_ref()),
  ])
  let first = @registry.RegistryBuilder::new()
  expect_ok(first.add_batch([node_desc]))
  assert_eq(
    expect_ok(inspect_metadata(expect_ok(first.freeze()))),
    (8, 3, 2, 0, 0),
  )

  // Extend only the metadata input. The same inspector handles an enum,
  // a generic identity edge, a container and the Event <-> Peer cycle.
  let event = reg_ref("InspectEvent", [node])
  let peer = reg_ref("InspectPeer", [])
  let array_int = expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Array, [int_ref()]),
  )
  let bool_ref = expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Bool, []))
  let event_desc = expect_ok(
    @core.TypeDesc::enumeration(event, 1, [
      metadata_case(1, "Idle", @core.CasePayload::unit()),
      metadata_case(
        2,
        "Batch",
        expect_ok(@core.CasePayload::tuple([node, array_int])),
      ),
      metadata_case(
        3,
        "Linked",
        expect_ok(
          @core.CasePayload::named([
            reg_field(1, "peer", peer),
            reg_field(2, "active", bool_ref),
          ]),
        ),
      ),
      metadata_case(4, "Empty", expect_ok(@core.CasePayload::named([]))),
    ]),
  )
  let peer_desc = reg_struct(peer, [reg_field(1, "event", event)])
  let forward = @registry.RegistryBuilder::new()
  expect_ok(forward.add_batch([node_desc, event_desc, peer_desc]))
  let reverse = @registry.RegistryBuilder::new()
  expect_ok(reverse.add_batch([peer_desc, event_desc, node_desc]))
  let expected = (11, 10, 5, 4, 2)
  assert_eq(expect_ok(inspect_metadata(expect_ok(forward.freeze()))), expected)
  assert_eq(expect_ok(inspect_metadata(expect_ok(reverse.freeze()))), expected)
}

///|
// A structural observation shared by every backend. Preserve full TypeRefs
// and numeric values so neither Debug formatting nor hash order is involved.
fn inspect_snapshot(
  snapshot : @core.Value,
) -> Array[(@core.TypeRef, Array[@core.PathSegment], Int32, Int64?)] raise {
  let rows = []
  let visitor = @access.ValueVisitor::new(
    fn(value, identity, path, depth) {
      rows.push((identity, path, depth, value.as_int64().to_option()))
      Ok(())
    },
    fn(_, _, _, _) { Ok(()) },
  )
  assert_true(
    @access.walk(snapshot, visitor, @access.WalkLimits::default()) ==
    @access.Completed,
  )
  rows
}

///|
test "RF-BE-01 normalized descriptor, snapshot and failure observations agree across backends" {
  let number = expect_ok(@core.TypeRef::builtin(@core.Int64, []))
  let row = snapshot_array_ref(number)
  let event = reg_ref("Event", [number])
  let payload = expect_ok(
    @core.CasePayload::named([
      reg_field(9, "items", row),
      reg_field(2, "count", number),
    ]),
  )
  let descriptor = expect_ok(
    @core.TypeDesc::enumeration(event, 1, [
      metadata_case(7, "Batch", payload),
      metadata_case(1, "Empty", @core.CasePayload::unit()),
    ]),
  )
  let root = snapshot_array_ref(event)
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch_with_roots([descriptor], [root]))
  let registry = expect_ok(builder.freeze())
  let ordered = registry.descriptors()
  let refs = [@core.BuiltinTag::Unit, Bool, Int, Int64, Double, String].map(tag => {
    expect_ok(@core.TypeRef::builtin(tag, []))
  })
  refs.append([row, root, event])
  assert_true(ordered.map(desc => desc.type_ref()) == refs)
  let cases = expect_ok(ordered[8].cases())
  assert_eq(cases.map(item => (item.id(), item.name())), [
    (7, "Batch"),
    (1, "Empty"),
  ])
  let fields = expect_ok(cases[0].payload().fields())
  assert_eq(fields.map(item => (item.id(), item.name())), [
    (9, "items"),
    (2, "count"),
  ])
  assert_true(fields.map(item => item.type_ref()) == [row, number])
  let wide = 9007199254740993L
  let items = expect_ok(@core.Value::array(row, [@core.Value::int64(wide)]))
  let batch = expect_ok(
    @core.Value::enum_named(descriptor, 7, [
      (9, items),
      (2, @core.Value::int64(1L)),
    ]),
  )
  let empty = expect_ok(@core.Value::enum_unit(descriptor, 1))
  let adapter = @access.Adapter::new(root, fn(values, session) {
    session.array(root, values)
  })
  let source = [batch, empty]
  let snapshot = expect_ok(
    @access.snapshot(
      adapter,
      source,
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  source.clear()
  let expected : Array[(@core.TypeRef, Array[@core.PathSegment], Int32, Int64?)] = [
    (root, [], 0, None),
    (event, [Index(0)], 1, None),
    (row, [Index(0), Case(7), Field(9)], 2, None),
    (number, [Index(0), Case(7), Field(9), Index(0)], 3, Some(wide)),
    (number, [Index(0), Case(7), Field(2)], 2, Some(1L)),
    (event, [Index(1)], 1, None),
  ]
  assert_true(inspect_snapshot(snapshot) == expected)
  let visitor = @access.ValueVisitor::new(fn(_, _, _, _) { Ok(()) }, fn(
    _,
    _,
    _,
    _,
  ) {
    Ok(())
  })
  let rejected = @access.walk(
    snapshot,
    visitor,
    expect_ok(@access.WalkLimits::new(2, 6)),
  )
  guard rejected is WalkerError(error) else { fail("missing depth rejection") }
  assert_eq(error.code(), @core.LimitExceeded)
  assert_eq(error.path(), [Index(0), Case(7), Field(9), Index(0)])
  assert_true(inspect_snapshot(snapshot) == expected)
}
