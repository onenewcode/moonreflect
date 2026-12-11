///|
priv struct SnapshotUser {
  mut name : String
  mut age : Int32
  tags : Array[String]
  mut nickname : String?
  mut score : Result[Int32, String]
  matrix : Array[Array[Int32]]
}

///|
priv enum SnapshotTree {
  Leaf(Int32)
  Branch(Array[SnapshotTree])
}

///|
priv enum SnapshotHidden {
  Public(Int32)
  Hidden(String)
}

///|
priv struct SnapshotWrapper {
  inner : SnapshotHidden
}

///|
priv enum SnapshotEvent {
  Ready
  Count(Int32)
  Label(name~ : String)
}

///|
priv struct SnapshotBox[T] {
  value : T
}

///|
priv struct SnapshotAlias {
  left : Array[String]
  right : Array[String]
}

///|
priv struct SnapshotSchema {
  user_ref : @core.TypeRef
  user_desc : @core.TypeDesc
  tree_ref : @core.TypeRef
  tree_desc : @core.TypeDesc
  tags_ref : @core.TypeRef
  nickname_ref : @core.TypeRef
  score_ref : @core.TypeRef
  inner_ref : @core.TypeRef
  matrix_ref : @core.TypeRef
  tree_array_ref : @core.TypeRef
  registry : @registry.Registry
}

///|
fn snapshot_named(name : String, args : Array[@core.TypeRef]) -> @core.TypeRef {
  expect_ok(
    @core.TypeRef::named(
      expect_ok(@core.TypeKey::new("test.snapshot", name, 1)),
      args,
    ),
  )
}

///|
fn snapshot_field(
  id : Int32,
  name : String,
  type_ref : @core.TypeRef,
) -> @core.FieldDesc {
  expect_ok(@core.FieldDesc::new(id, name, type_ref))
}

///|
fn snapshot_case(
  id : Int32,
  name : String,
  payload : @core.CasePayload,
) -> @core.CaseDesc {
  expect_ok(@core.CaseDesc::new(id, name, payload))
}

///|
fn snapshot_int_ref() -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Int, []))
}

///|
fn snapshot_string_ref() -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::String, []))
}

///|
fn snapshot_array_ref(item : @core.TypeRef) -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Array, [item]))
}

///|
fn snapshot_option_ref(item : @core.TypeRef) -> @core.TypeRef {
  expect_ok(@core.TypeRef::builtin(@core.BuiltinTag::Option, [item]))
}

///|
fn snapshot_result_ref(
  ok_type : @core.TypeRef,
  err_type : @core.TypeRef,
) -> @core.TypeRef {
  expect_ok(
    @core.TypeRef::builtin(@core.BuiltinTag::Result, [ok_type, err_type]),
  )
}

///|
fn[T] snapshot_error(
  result : Result[T, @core.ReflectError],
  code : @core.ErrorCode,
  path : Array[@core.PathSegment],
) -> Bool {
  match result {
    Err(error) => error.code() == code && error.path() == path
    Ok(_) => false
  }
}

///|
fn snapshot_schema() -> SnapshotSchema {
  let int_ref = snapshot_int_ref()
  let string_ref = snapshot_string_ref()
  let tags_ref = snapshot_array_ref(string_ref)
  let nickname_ref = snapshot_option_ref(string_ref)
  let score_ref = snapshot_result_ref(int_ref, string_ref)
  let inner_ref = snapshot_array_ref(int_ref)
  let matrix_ref = snapshot_array_ref(inner_ref)
  let user_ref = snapshot_named("User", [])
  let user_desc = expect_ok(
    @core.TypeDesc::structure(user_ref, 0, [
      snapshot_field(1, "name", string_ref),
      snapshot_field(2, "age", int_ref),
      snapshot_field(3, "tags", tags_ref),
      snapshot_field(4, "nickname", nickname_ref),
      snapshot_field(5, "score", score_ref),
      snapshot_field(6, "matrix", matrix_ref),
    ]),
  )
  let tree_ref = snapshot_named("Tree", [])
  let tree_array_ref = snapshot_array_ref(tree_ref)
  let tree_desc = expect_ok(
    @core.TypeDesc::enumeration(tree_ref, 0, [
      snapshot_case(1, "Leaf", expect_ok(@core.CasePayload::tuple([int_ref]))),
      snapshot_case(
        2,
        "Branch",
        expect_ok(@core.CasePayload::tuple([tree_array_ref])),
      ),
    ]),
  )
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([user_desc, tree_desc]))
  let registry = expect_ok(builder.freeze())
  {
    user_ref,
    user_desc,
    tree_ref,
    tree_desc,
    tags_ref,
    nickname_ref,
    score_ref,
    inner_ref,
    matrix_ref,
    tree_array_ref,
    registry,
  }
}

///|
fn encode_user(
  user : SnapshotUser,
  ctx : @access.SnapshotSession,
  schema : SnapshotSchema,
) -> Result[@core.Value, @core.ReflectError] {
  let name = match ctx.field(1).string(user.name) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let age = match ctx.field(2).int(user.age) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  match ctx.field(3).check_children(user.tags.length()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let tags : Array[@core.Value] = []
  for i, tag in user.tags {
    let encoded = match ctx.field(3).index(i).string(tag) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    tags.push(encoded)
  }
  let tags_value = match ctx.field(3).array(schema.tags_ref, tags) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let nickname = match user.nickname {
    None =>
      match ctx.field(4).none(schema.nickname_ref) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
    Some(text) => {
      let child = match ctx.field(4).index(0).string(text) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      match ctx.field(4).some(schema.nickname_ref, child) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
    }
  }
  let score = match user.score {
    Ok(number) => {
      let child = match ctx.field(5).index(0).int(number) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      match ctx.field(5).ok(schema.score_ref, child) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
    }
    Err(text) => {
      let child = match ctx.field(5).index(0).string(text) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      match ctx.field(5).err(schema.score_ref, child) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
    }
  }
  match ctx.field(6).check_children(user.matrix.length()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let rows : Array[@core.Value] = []
  for i, row in user.matrix {
    match ctx.field(6).index(i).check_children(row.length()) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    let cells : Array[@core.Value] = []
    for j, cell in row {
      let encoded = match ctx.field(6).index(i).index(j).int(cell) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      cells.push(encoded)
    }
    let encoded_row = match
      ctx.field(6).index(i).array(schema.inner_ref, cells) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    rows.push(encoded_row)
  }
  let matrix = match ctx.field(6).array(schema.matrix_ref, rows) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  ctx.structure(schema.user_desc, [
    (1, name),
    (2, age),
    (3, tags_value),
    (4, nickname),
    (5, score),
    (6, matrix),
  ])
}

///|
fn encode_tree(
  tree : SnapshotTree,
  ctx : @access.SnapshotSession,
  schema : SnapshotSchema,
) -> Result[@core.Value, @core.ReflectError] {
  match tree {
    SnapshotTree::Leaf(number) => {
      let leaf_ctx = match ctx.case(1).descend(@core.PathSegment::Index(0)) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let child = match leaf_ctx.int(number) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ctx.enum_tuple(schema.tree_desc, 1, [child])
    }
    SnapshotTree::Branch(children) => {
      let array_ctx = match ctx.case(2).descend(@core.PathSegment::Index(0)) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      match array_ctx.check_children(children.length()) {
        Err(error) => return Err(error)
        Ok(_) => ()
      }
      let items : Array[@core.Value] = []
      for i, child in children {
        let child_ctx = match array_ctx.descend(@core.PathSegment::Index(i)) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        let encoded = match encode_tree(child, child_ctx, schema) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        items.push(encoded)
      }
      let array = match array_ctx.array(schema.tree_array_ref, items) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ctx.enum_tuple(schema.tree_desc, 2, [array])
    }
  }
}

///|
fn encode_hidden(
  value : SnapshotHidden,
  ctx : @access.SnapshotSession,
  desc : @core.TypeDesc,
) -> Result[@core.Value, @core.ReflectError] {
  match value {
    SnapshotHidden::Public(number) => {
      let child = match ctx.case(1).index(0).int(number) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ctx.enum_tuple(desc, 1, [child])
    }
    SnapshotHidden::Hidden(text) => {
      ignore(text)
      ctx.projection_unavailable()
    }
  }
}

///|
fn encode_event(
  value : SnapshotEvent,
  ctx : @access.SnapshotSession,
  desc : @core.TypeDesc,
) -> Result[@core.Value, @core.ReflectError] {
  match value {
    SnapshotEvent::Ready => ctx.enum_unit(desc, 1)
    SnapshotEvent::Count(number) => {
      let child = match ctx.case(2).descend(@core.PathSegment::Index(0)) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let number = match child.int(number) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ctx.enum_tuple(desc, 2, [number])
    }
    SnapshotEvent::Label(name~) => {
      let child = match ctx.case(3).descend(@core.PathSegment::Field(5)) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      let text = match child.string(name) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      ctx.enum_named(desc, 3, [(5, text)])
    }
  }
}

///|
fn encode_string_array(
  values : Array[String],
  ctx : @access.SnapshotSession,
  type_ref : @core.TypeRef,
) -> Result[@core.Value, @core.ReflectError] {
  match ctx.check_children(values.length()) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let items : Array[@core.Value] = []
  for i, text in values {
    let child = match ctx.index(i).string(text) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    items.push(child)
  }
  ctx.array(type_ref, items)
}

///|
test "RF-VAL-01 typed snapshot copies struct containers and isolates source" {
  let schema = snapshot_schema()
  let user : SnapshotUser = {
    name: "Ada",
    age: 36,
    tags: ["math", "code"],
    nickname: Some("A"),
    score: Ok(7),
    matrix: [[1, 2], [3]],
  }
  let adapter = @access.Adapter::new(schema.user_ref, fn(
    user : SnapshotUser,
    ctx : @access.SnapshotSession,
  ) {
    encode_user(user, ctx, schema)
  })
  let snapshot = expect_ok(
    @access.snapshot(
      adapter,
      user,
      schema.registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_true(snapshot.type_ref() == schema.user_ref)
  assert_true(snapshot.kind() == @core.TypeKind::Struct)
  assert_eq(expect_ok(snapshot.get_field(1)).as_string(), Ok("Ada"))
  assert_eq(expect_ok(snapshot.get_field(2)).as_int(), Ok(36))
  let tags_value = expect_ok(snapshot.get_field(3))
  assert_eq(expect_ok(tags_value.items()).length(), 2)
  let matrix_value = expect_ok(snapshot.get_field(6))
  let first_row = expect_ok(matrix_value.get_index(0))
  assert_eq(expect_ok(first_row.get_index(0)).as_int(), Ok(1))

  user.name = "Grace"
  user.age = 99
  user.tags[0] = "physics"
  user.nickname = Some("G")
  user.score = Err("late")
  user.matrix[0][0] = 42
  assert_eq(expect_ok(snapshot.get_field(1)).as_string(), Ok("Ada"))
  assert_eq(expect_ok(snapshot.get_field(2)).as_int(), Ok(36))
  assert_eq(expect_ok(tags_value.get_index(0)).as_string(), Ok("math"))
  assert_eq(expect_ok(first_row.get_index(0)).as_int(), Ok(1))

  let fields = expect_ok(snapshot.fields())
  fields[0] = (1, expect_ok(@core.Value::string("changed")))
  assert_eq(expect_ok(snapshot.get_field(1)).as_string(), Ok("Ada"))
  let tags = expect_ok(tags_value.items())
  tags[0] = expect_ok(@core.Value::string("changed"))
  assert_eq(expect_ok(tags_value.get_index(0)).as_string(), Ok("math"))
  let rows = expect_ok(matrix_value.items())
  let cells = expect_ok(rows[0].items())
  cells[0] = @core.Value::int(99)
  assert_eq(expect_ok(first_row.get_index(0)).as_int(), Ok(1))
  assert_eq(user.name, "Grace")
  assert_eq(user.tags[0], "physics")
  assert_eq(user.matrix[0][0], 42)
  assert_eq(user.matrix[0].length(), 2)
  assert_eq(user.matrix[1][0], 3)
}

///|
test "RF-VAL-01 recursive enum adapter snapshots legal recursion" {
  let schema = snapshot_schema()
  let tree = SnapshotTree::Branch([
    SnapshotTree::Leaf(1),
    SnapshotTree::Branch([SnapshotTree::Leaf(2)]),
  ])
  let adapter = @access.Adapter::new(schema.tree_ref, fn(
    tree : SnapshotTree,
    ctx : @access.SnapshotSession,
  ) {
    encode_tree(tree, ctx, schema)
  })
  let snapshot = expect_ok(
    @access.snapshot(
      adapter,
      tree,
      schema.registry,
      @access.SnapshotLimits::default(),
    ),
  )
  let root_case = match snapshot.case_id() {
    Ok(value) => value
    Err(_) => abort("root case_id")
  }
  assert_eq(root_case, 2)
  let root_payload = match snapshot.get_index(0) {
    Ok(value) => value
    Err(_) => abort("root payload")
  }
  let children = match root_payload.items() {
    Ok(value) => value
    Err(_) => abort("root children")
  }
  let first_case = match children[0].case_id() {
    Ok(value) => value
    Err(_) => abort("first case_id")
  }
  let second_case = match children[1].case_id() {
    Ok(value) => value
    Err(_) => abort("second case_id")
  }
  assert_eq(first_case, 1)
  assert_eq(second_case, 2)
  let branch_array = match children[1].get_index(0) {
    Ok(value) => value
    Err(_) => abort("branch array")
  }
  let nested = match branch_array.get_index(0) {
    Ok(value) => value
    Err(_) => abort("nested branch")
  }
  let nested_case = match nested.case_id() {
    Ok(value) => value
    Err(_) => abort("nested case_id")
  }
  assert_eq(nested_case, 1)
  let nested_int = match nested.get_index(0) {
    Ok(value) => value
    Err(_) => abort("nested int")
  }
  assert_eq(nested_int.as_int(), Ok(2))
}

///|
test "RF-VAL-01 enum unit tuple named and generic instances snapshot" {
  let int_ref = snapshot_int_ref()
  let string_ref = snapshot_string_ref()
  let event_ref = snapshot_named("Event", [])
  let event_desc = expect_ok(
    @core.TypeDesc::enumeration(event_ref, 0, [
      snapshot_case(1, "Ready", @core.CasePayload::unit()),
      snapshot_case(2, "Count", expect_ok(@core.CasePayload::tuple([int_ref]))),
      snapshot_case(
        3,
        "Label",
        expect_ok(
          @core.CasePayload::named([snapshot_field(5, "name", string_ref)]),
        ),
      ),
    ]),
  )
  let box_ref = snapshot_named("Box", [int_ref])
  let box_desc = expect_ok(
    @core.TypeDesc::structure(box_ref, 1, [snapshot_field(1, "value", int_ref)]),
  )
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([event_desc, box_desc]))
  let registry = expect_ok(builder.freeze())
  let event_adapter = @access.Adapter::new(event_ref, fn(
    value : SnapshotEvent,
    ctx : @access.SnapshotSession,
  ) {
    encode_event(value, ctx, event_desc)
  })
  let ready = expect_ok(
    @access.snapshot(
      event_adapter,
      SnapshotEvent::Ready,
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_eq(expect_ok(ready.case_id()), 1)
  assert_true(snapshot_error(ready.items(), @core.ErrorCode::KindMismatch, []))
  assert_true(snapshot_error(ready.fields(), @core.ErrorCode::KindMismatch, []))
  let count = expect_ok(
    @access.snapshot(
      event_adapter,
      SnapshotEvent::Count(4),
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_eq(expect_ok(count.case_id()), 2)
  assert_eq(expect_ok(count.get_index(0)).as_int(), Ok(4))
  let label = expect_ok(
    @access.snapshot(
      event_adapter,
      SnapshotEvent::Label(name="event"),
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_eq(expect_ok(label.case_id()), 3)
  assert_eq(expect_ok(label.get_field(5)).as_string(), Ok("event"))
  let box_adapter = @access.Adapter::new(box_ref, fn(
    value : SnapshotBox[Int32],
    ctx : @access.SnapshotSession,
  ) {
    let child = match ctx.field(1).int(value.value) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    ctx.structure(box_desc, [(1, child)])
  })
  let boxed = expect_ok(
    @access.snapshot(
      box_adapter,
      { value: 9, },
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_true(boxed.type_ref() == box_ref)
  assert_eq(expect_ok(boxed.get_field(1)).as_int(), Ok(9))
}

///|
test "RF-VAL-01 shared source arrays are sampled without aliases" {
  let string_ref = snapshot_string_ref()
  let tags_ref = snapshot_array_ref(string_ref)
  let alias_ref = snapshot_named("Alias", [])
  let alias_desc = expect_ok(
    @core.TypeDesc::structure(alias_ref, 0, [
      snapshot_field(1, "left", tags_ref),
      snapshot_field(2, "right", tags_ref),
    ]),
  )
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([alias_desc]))
  let registry = expect_ok(builder.freeze())
  let shared = ["shared"]
  let source : SnapshotAlias = { left: shared, right: shared, }
  let adapter = @access.Adapter::new(alias_ref, fn(
    value : SnapshotAlias,
    ctx : @access.SnapshotSession,
  ) {
    let left = match encode_string_array(value.left, ctx.field(1), tags_ref) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let right = match encode_string_array(value.right, ctx.field(2), tags_ref) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    ctx.structure(alias_desc, [(1, left), (2, right)])
  })
  let snapshot = expect_ok(
    @access.snapshot(
      adapter,
      source,
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_eq(snapshot.node_count(), 5)
  shared[0] = "changed"
  assert_eq(
    expect_ok(expect_ok(snapshot.get_field(1)).get_index(0)).as_string(),
    Ok("shared"),
  )
  assert_eq(
    expect_ok(expect_ok(snapshot.get_field(2)).get_index(0)).as_string(),
    Ok("shared"),
  )
  let left_items = expect_ok(expect_ok(snapshot.get_field(1)).items())
  left_items[0] = expect_ok(@core.Value::string("changed"))
  assert_eq(
    expect_ok(expect_ok(snapshot.get_field(2)).get_index(0)).as_string(),
    Ok("shared"),
  )
}

///|
test "RF-VAL-01 caller limits reject before copy with structured paths" {
  let schema = snapshot_schema()
  let user : SnapshotUser = {
    name: "Ada",
    age: 36,
    tags: ["math", "code"],
    nickname: None,
    score: Ok(1),
    matrix: [],
  }
  let adapter = @access.Adapter::new(schema.user_ref, fn(
    user : SnapshotUser,
    ctx : @access.SnapshotSession,
  ) {
    encode_user(user, ctx, schema)
  })
  let pair_ref = snapshot_named("LimitPair", [])
  let int_ref = snapshot_int_ref()
  let pair_desc = expect_ok(
    @core.TypeDesc::structure(pair_ref, 0, [
      snapshot_field(1, "left", int_ref),
      snapshot_field(2, "right", int_ref),
    ]),
  )
  let pair_builder = @registry.RegistryBuilder::new()
  expect_ok(pair_builder.add_batch([pair_desc]))
  let pair_registry = expect_ok(pair_builder.freeze())
  let pair_adapter = @access.Adapter::new(pair_ref, fn(
    _ : Unit,
    ctx : @access.SnapshotSession,
  ) {
    let left = match ctx.field(1).int(1) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let right = match ctx.field(2).int(2) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    ctx.structure(pair_desc, [(1, left), (2, right)])
  })
  let node_limits = expect_ok(
    @access.SnapshotLimits::new(64, 2, 10000, 1048576),
  )
  assert_true(
    snapshot_error(
      @access.snapshot(pair_adapter, (), pair_registry, node_limits),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Field(2)],
    ),
  )
  let collection_limits = expect_ok(
    @access.SnapshotLimits::new(64, 100000, 1, 1048576),
  )
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, user, schema.registry, collection_limits),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Field(3)],
    ),
  )
  let text_limits = expect_ok(@access.SnapshotLimits::new(64, 100000, 10000, 2))
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, user, schema.registry, text_limits),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Field(1)],
    ),
  )
  let tree = SnapshotTree::Branch([
    SnapshotTree::Leaf(1),
    SnapshotTree::Branch([SnapshotTree::Leaf(2)]),
  ])
  let tree_adapter = @access.Adapter::new(schema.tree_ref, fn(
    tree : SnapshotTree,
    ctx : @access.SnapshotSession,
  ) {
    encode_tree(tree, ctx, schema)
  })
  let depth_limits = expect_ok(
    @access.SnapshotLimits::new(2, 100000, 10000, 1048576),
  )
  assert_true(
    snapshot_error(
      @access.snapshot(tree_adapter, tree, schema.registry, depth_limits),
      @core.ErrorCode::LimitExceeded,
      [
        @core.PathSegment::Case(2),
        @core.PathSegment::Index(0),
        @core.PathSegment::Index(0),
        @core.PathSegment::Case(1),
        @core.PathSegment::Index(0),
      ],
    ),
  )
  let fixed_adapter = @access.Adapter::new(schema.inner_ref, fn(
    _ : Unit,
    _ctx : @access.SnapshotSession,
  ) {
    let items = Array::make(10001, @core.Value::int(1))
    @core.Value::array(schema.inner_ref, items)
  })
  assert_true(
    snapshot_error(
      @access.snapshot(
        fixed_adapter,
        (),
        schema.registry,
        @access.SnapshotLimits::default(),
      ),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )
}

///|
test "RF-VAL-01 shared subtrees are counted at every occurrence" {
  let schema = snapshot_schema()
  let leaf = expect_ok(@core.Value::string("x"))
  let adapter = @access.Adapter::new(schema.tags_ref, fn(
    _ : Unit,
    ctx : @access.SnapshotSession,
  ) {
    ctx.array(schema.tags_ref, [leaf, leaf])
  })
  let limits = expect_ok(@access.SnapshotLimits::new(64, 2, 10000, 1048576))
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, (), schema.registry, limits),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Index(1)],
    ),
  )
  let exact = expect_ok(@access.SnapshotLimits::new(64, 3, 10000, 1048576))
  let snapshot = expect_ok(
    @access.snapshot(adapter, (), schema.registry, exact),
  )
  assert_eq(snapshot.node_count(), 3)
}

///|
test "RF-VAL-01 collection budget rejects before adapter iteration" {
  let schema = snapshot_schema()
  let calls = [0]
  let adapter = @access.Adapter::new(schema.tags_ref, fn(
    values : Array[String],
    ctx : @access.SnapshotSession,
  ) {
    match ctx.check_children(values.length()) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    let items : Array[@core.Value] = []
    for i, text in values {
      calls[0] = calls[0] + 1
      let child = match ctx.index(i).string(text) {
        Ok(value) => value
        Err(error) => return Err(error)
      }
      items.push(child)
    }
    ctx.array(schema.tags_ref, items)
  })
  let limits = expect_ok(
    @access.SnapshotLimits::new(64, 100000, 10000, 1048576),
  )
  let large = Array::make(10001, "x")
  match @access.snapshot(adapter, large, schema.registry, limits) {
    Err(error) => {
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      assert_eq(error.path(), [])
    }
    Ok(_) => abort("collection budget must reject before iteration")
  }
  assert_eq(calls[0], 0)
}

///|
test "RF-VAL-01 node budget rejects before large child construction" {
  let schema = snapshot_schema()
  let constructed = [0]
  let adapter = @access.Adapter::new(schema.tags_ref, fn(
    values : Array[String],
    ctx : @access.SnapshotSession,
  ) {
    match ctx.check_children(values.length()) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    let items : Array[@core.Value] = []
    for i, text in values {
      let child_ctx = match ctx.descend(@core.PathSegment::Index(i)) {
        Err(error) => return Err(error)
        Ok(value) => value
      }
      let child = match child_ctx.string(text) {
        Err(error) => return Err(error)
        Ok(value) => value
      }
      constructed[0] = constructed[0] + 1
      items.push(child)
    }
    ctx.array(schema.tags_ref, items)
  })
  let limits = expect_ok(@access.SnapshotLimits::new(64, 1, 10000, 1048576))
  match
    @access.snapshot(adapter, Array::make(1000, "x"), schema.registry, limits) {
    Err(error) => {
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      assert_eq(error.path(), [@core.PathSegment::Index(0)])
    }
    Ok(_) => abort("node budget must reject before child construction")
  }
  assert_eq(constructed[0], 0)
}

///|
test "RF-VIS-01 hidden projection and unsupported type keep bounded paths" {
  let int_ref = snapshot_int_ref()
  let hidden_ref = snapshot_named("Hidden", [])
  let hidden_desc = expect_ok(
    @core.TypeDesc::enumeration(hidden_ref, 0, [
      snapshot_case(1, "Public", expect_ok(@core.CasePayload::tuple([int_ref]))),
    ]),
  )
  let wrapper_ref = snapshot_named("Wrapper", [])
  let wrapper_desc = expect_ok(
    @core.TypeDesc::structure(wrapper_ref, 0, [
      snapshot_field(7, "inner", hidden_ref),
    ]),
  )
  let builder = @registry.RegistryBuilder::new()
  expect_ok(builder.add_batch([hidden_desc, wrapper_desc]))
  let registry = expect_ok(builder.freeze())
  let hidden_adapter = @access.Adapter::new(hidden_ref, fn(
    value : SnapshotHidden,
    ctx : @access.SnapshotSession,
  ) {
    encode_hidden(value, ctx, hidden_desc)
  })
  match
    @access.snapshot(
      hidden_adapter,
      SnapshotHidden::Hidden("secret-sentinel"),
      registry,
      @access.SnapshotLimits::default(),
    ) {
    Err(error) => {
      assert_eq(error.code(), @core.ErrorCode::ProjectionUnavailable)
      assert_eq(error.path(), [])
      let text = @debug.to_string(error)
      assert_true(!text.contains("secret-sentinel"))
      assert_true(!text.contains("Hidden"))
    }
    Ok(_) => abort("hidden branch must not produce a snapshot")
  }
  let wrapper_adapter = @access.Adapter::new(wrapper_ref, fn(
    wrapper : SnapshotWrapper,
    ctx : @access.SnapshotSession,
  ) {
    let inner = match encode_hidden(wrapper.inner, ctx.field(7), hidden_desc) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    ctx.structure(wrapper_desc, [(7, inner)])
  })
  match
    @access.snapshot(
      wrapper_adapter,
      { inner: SnapshotHidden::Hidden("secret-sentinel"), },
      registry,
      @access.SnapshotLimits::default(),
    ) {
    Err(error) => {
      assert_eq(error.code(), @core.ErrorCode::ProjectionUnavailable)
      assert_eq(error.path(), [@core.PathSegment::Field(7)])
      let text = @debug.to_string(error)
      assert_true(!text.contains("secret-sentinel"))
      assert_true(!text.contains("Hidden"))
    }
    Ok(_) => abort("nested hidden branch must not produce a snapshot")
  }
  let unsupported = @access.Adapter::new(hidden_ref, fn(
    _ : SnapshotHidden,
    ctx : @access.SnapshotSession,
  ) {
    ctx.unsupported_type()
  })
  assert_true(
    snapshot_error(
      @access.snapshot(
        unsupported,
        SnapshotHidden::Public(1),
        registry,
        @access.SnapshotLimits::default(),
      ),
      @core.ErrorCode::UnsupportedType,
      [],
    ),
  )
}

///|
test "RF-VAL-01 RF-SAFE-01 snapshot checks frozen descriptors and reuses after mismatch" {
  let schema = snapshot_schema()
  let missing_ref = snapshot_named("Missing", [])
  let missing_desc = expect_ok(@core.TypeDesc::structure(missing_ref, 0, []))
  let missing = @access.Adapter::new(missing_ref, fn(
    _ : Unit,
    ctx : @access.SnapshotSession,
  ) {
    ctx.structure(missing_desc, [])
  })
  assert_true(
    snapshot_error(
      @access.snapshot(
        missing,
        (),
        schema.registry,
        @access.SnapshotLimits::default(),
      ),
      @core.ErrorCode::UnknownType,
      [],
    ),
  )
  let wrong_root = @access.Adapter::new(schema.user_ref, fn(
    _ : Unit,
    _ctx : @access.SnapshotSession,
  ) {
    Ok(@core.Value::int(1))
  })
  assert_true(
    snapshot_error(
      @access.snapshot(
        wrong_root,
        (),
        schema.registry,
        @access.SnapshotLimits::default(),
      ),
      @core.ErrorCode::TypeMismatch,
      [],
    ),
  )
  let pair_ref = snapshot_named("Pair", [])
  let string_ref = snapshot_string_ref()
  let int_ref = snapshot_int_ref()
  let pair_desc = expect_ok(
    @core.TypeDesc::structure(pair_ref, 0, [
      snapshot_field(1, "left", string_ref),
      snapshot_field(2, "right", int_ref),
    ]),
  )
  let pair_builder = @registry.RegistryBuilder::new()
  expect_ok(pair_builder.add_batch([pair_desc]))
  let pair_registry = expect_ok(pair_builder.freeze())
  let alternate_desc = expect_ok(
    @core.TypeDesc::structure(pair_ref, 0, [
      snapshot_field(1, "left", int_ref),
      snapshot_field(2, "right", int_ref),
    ]),
  )
  assert_true(alternate_desc.type_ref() == pair_desc.type_ref())
  assert_true(alternate_desc != pair_desc)
  let alternate = @access.Adapter::new(pair_ref, fn(
    use_alternate : Bool,
    ctx : @access.SnapshotSession,
  ) {
    let left_result = if use_alternate {
      ctx.field(1).int(1)
    } else {
      ctx.field(1).string("left")
    }
    let left = match left_result {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    let right = match ctx.field(2).int(2) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    ctx.structure(if use_alternate { alternate_desc } else { pair_desc }, [
      (1, left),
      (2, right),
    ])
  })
  assert_true(
    snapshot_error(
      @access.snapshot(
        alternate,
        true,
        pair_registry,
        @access.SnapshotLimits::default(),
      ),
      @core.ErrorCode::TypeMismatch,
      [@core.PathSegment::Field(1)],
    ),
  )
  let retried = expect_ok(
    @access.snapshot(
      alternate,
      false,
      pair_registry,
      @access.SnapshotLimits::default(),
    ),
  )
  assert_true(retried.type_ref() == pair_ref)
  assert_eq(expect_ok(retried.get_field(1)).as_string(), Ok("left"))
  assert_eq(expect_ok(retried.get_field(2)).as_int(), Ok(2))
}

///|
test "RF-SAFE-01 cyclic source terminates through the session budget" {
  let schema = snapshot_schema()
  let children : Array[SnapshotTree] = []
  let cyclic = SnapshotTree::Branch(children)
  children.push(cyclic)
  let adapter = @access.Adapter::new(schema.tree_ref, fn(
    tree : SnapshotTree,
    ctx : @access.SnapshotSession,
  ) {
    encode_tree(tree, ctx, schema)
  })
  match
    @access.snapshot(
      adapter,
      cyclic,
      schema.registry,
      @access.SnapshotLimits::default(),
    ) {
    Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    Ok(_) => abort("cyclic source must not produce a snapshot")
  }
}

///|
fn snapshot_walk_fixture() -> (@core.Value, @core.TypeRef, @core.TypeRef) {
  let pair_ref = snapshot_named("WalkerPair", [])
  let int_ref = snapshot_int_ref()
  let string_ref = snapshot_string_ref()
  let desc = expect_ok(
    @core.TypeDesc::structure(pair_ref, 0, [
      snapshot_field(1, "number", int_ref),
      snapshot_field(2, "text", string_ref),
    ]),
  )
  let value = expect_ok(
    @core.Value::structure(desc, [
      (1, @core.Value::int(7)),
      (2, expect_ok(@core.Value::string("x"))),
    ]),
  )
  (value, int_ref, string_ref)
}

///|
test "RF-VAL-01 walker reports enter leave order types and paths" {
  let (value, int_ref, string_ref) = snapshot_walk_fixture()
  let enters : Array[Array[@core.PathSegment]] = []
  let leaves : Array[Array[@core.PathSegment]] = []
  let types : Array[@core.TypeRef] = []
  let visitor = @access.ValueVisitor::new(
    fn(_value, type_ref, path, _depth) {
      enters.push(path)
      types.push(type_ref)
      Ok(())
    },
    fn(_value, _type_ref, path, _depth) {
      leaves.push(path)
      Ok(())
    },
  )
  let outcome = @access.walk(value, visitor, @access.WalkLimits::default())
  assert_true(outcome == @access.WalkOutcome::Completed)
  assert_eq(enters.length(), 3)
  assert_eq(leaves.length(), 3)
  assert_true(enters[0].is_empty())
  assert_eq(enters[1], [@core.PathSegment::Field(1)])
  assert_eq(enters[2], [@core.PathSegment::Field(2)])
  assert_eq(leaves[0], [@core.PathSegment::Field(1)])
  assert_eq(leaves[1], [@core.PathSegment::Field(2)])
  assert_true(leaves[2].is_empty())
  assert_eq(types.length(), 3)
  assert_true(types[0] == value.type_ref())
  assert_true(types[1] == int_ref)
  assert_true(types[2] == string_ref)
}

///|
test "RF-VAL-01 walker stops on visitor errors and keeps its own budget" {
  let (value, _, _) = snapshot_walk_fixture()
  let visited : Array[Array[@core.PathSegment]] = []
  let stopping = @access.ValueVisitor::new(
    fn(_value, _type_ref, path, _depth) {
      visited.push(path)
      if path.length() == 1 {
        Err(@core.ReflectError::new(@core.ErrorCode::UnsupportedType, path))
      } else {
        Ok(())
      }
    },
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
  )
  match @access.walk(value, stopping, @access.WalkLimits::default()) {
    @access.WalkOutcome::VisitorError(error) =>
      assert_eq(error.code(), @core.ErrorCode::UnsupportedType)
    _ => abort("walker must report visitor errors")
  }
  assert_eq(visited.length(), 2)
  assert_eq(visited[1], [@core.PathSegment::Field(1)])
  let counting = @access.ValueVisitor::new(
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
  )
  let visit_limits = expect_ok(@access.WalkLimits::new(64, 1))
  match @access.walk(value, counting, visit_limits) {
    @access.WalkOutcome::WalkerError(error) => {
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      assert_eq(error.path(), [@core.PathSegment::Field(1)])
    }
    _ => abort("walker must report its own visit budget")
  }
  let depth_limits = expect_ok(@access.WalkLimits::new(0, 100000))
  match @access.walk(value, counting, depth_limits) {
    @access.WalkOutcome::WalkerError(error) => {
      assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
      assert_eq(error.path(), [@core.PathSegment::Field(1)])
    }
    _ => abort("walker must report its own depth budget")
  }
}

///|
test "RF-VAL-01 zero nodes reject the root before calling the adapter" {
  let schema = snapshot_schema()
  let calls = [0]
  let adapter = @access.Adapter::new(snapshot_int_ref(), fn(
    number : Int32,
    ctx : @access.SnapshotSession,
  ) {
    calls[0] = calls[0] + 1
    ctx.int(number)
  })
  let zero = expect_ok(@access.SnapshotLimits::new(64, 0, 10000, 1048576))
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, 7, schema.registry, zero),
      @core.ErrorCode::LimitExceeded,
      [],
    ),
  )
  assert_eq(calls[0], 0)
  let one = expect_ok(@access.SnapshotLimits::new(64, 1, 10000, 1048576))
  let scalar = expect_ok(@access.snapshot(adapter, 7, schema.registry, one))
  assert_eq(scalar.node_count(), 1)
  assert_eq(scalar.as_int(), Ok(7))
  assert_eq(calls[0], 1)
}

///|
test "RF-VAL-01 nested session nodes have exact shared accounting" {
  let schema = snapshot_schema()
  let constructed = [0]
  let adapter = @access.Adapter::new(schema.matrix_ref, fn(
    rows : Array[Array[Int32]],
    ctx : @access.SnapshotSession,
  ) {
    match ctx.check_children(rows.length()) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
    let items : Array[@core.Value] = []
    for i, row in rows {
      let row_ctx = match ctx.descend(@core.PathSegment::Index(i)) {
        Err(error) => return Err(error)
        Ok(value) => value
      }
      match row_ctx.check_children(row.length()) {
        Err(error) => return Err(error)
        Ok(_) => ()
      }
      let cells : Array[@core.Value] = []
      for j, cell in row {
        let cell_ctx = match row_ctx.descend(@core.PathSegment::Index(j)) {
          Err(error) => return Err(error)
          Ok(value) => value
        }
        let encoded = match cell_ctx.int(cell) {
          Err(error) => return Err(error)
          Ok(value) => value
        }
        constructed[0] = constructed[0] + 1
        cells.push(encoded)
      }
      let encoded = match row_ctx.array(schema.inner_ref, cells) {
        Err(error) => return Err(error)
        Ok(value) => value
      }
      items.push(encoded)
    }
    ctx.array(schema.matrix_ref, items)
  })
  let exact = expect_ok(@access.SnapshotLimits::new(64, 6, 10000, 1048576))
  let value = expect_ok(
    @access.snapshot(adapter, [[1, 2], [3]], schema.registry, exact),
  )
  assert_eq(value.node_count(), 6)
  assert_eq(constructed[0], 3)
  constructed[0] = 0
  let exceeded = expect_ok(@access.SnapshotLimits::new(64, 5, 10000, 1048576))
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, [[1, 2], [3]], schema.registry, exceeded),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Index(1), @core.PathSegment::Index(0)],
    ),
  )
  assert_eq(constructed[0], 2)
}

///|
test "RF-VAL-01 constructed and prebuilt shared subtrees pay each occurrence" {
  let schema = snapshot_schema()
  let prebuilt = expect_ok(
    @core.Value::array(schema.inner_ref, [
      @core.Value::int(1),
      @core.Value::int(2),
    ]),
  )
  let from_prebuilt = @access.Adapter::new(schema.matrix_ref, fn(
    _ : Unit,
    ctx : @access.SnapshotSession,
  ) {
    ctx.array(schema.matrix_ref, [prebuilt, prebuilt])
  })
  let from_session = @access.Adapter::new(schema.matrix_ref, fn(
    _ : Unit,
    ctx : @access.SnapshotSession,
  ) {
    let row_ctx = match ctx.descend(@core.PathSegment::Index(0)) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    let first = match row_ctx.index(0).int(1) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    let second = match row_ctx.index(1).int(2) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    let row = match row_ctx.array(schema.inner_ref, [first, second]) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    ctx.array(schema.matrix_ref, [row, row])
  })
  for adapter in [from_prebuilt, from_session] {
    let exact = expect_ok(@access.SnapshotLimits::new(64, 7, 10000, 1048576))
    let value = expect_ok(@access.snapshot(adapter, (), schema.registry, exact))
    assert_eq(value.node_count(), 7)
    let exceeded = expect_ok(@access.SnapshotLimits::new(64, 6, 10000, 1048576))
    assert_true(
      snapshot_error(
        @access.snapshot(adapter, (), schema.registry, exceeded),
        @core.ErrorCode::LimitExceeded,
        [@core.PathSegment::Index(1)],
      ),
    )
  }
}

///|
test "RF-VAL-01 enum case paths never charge an extra Value node" {
  let schema = snapshot_schema()
  let adapter = @access.Adapter::new(schema.tree_ref, fn(
    number : Int32,
    ctx : @access.SnapshotSession,
  ) {
    let child_ctx = match ctx.case(1).descend(@core.PathSegment::Index(0)) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    let child = match child_ctx.int(number) {
      Err(error) => return Err(error)
      Ok(value) => value
    }
    ctx.enum_tuple(schema.tree_desc, 1, [child])
  })
  let exact = expect_ok(@access.SnapshotLimits::new(64, 2, 10000, 1048576))
  let value = expect_ok(@access.snapshot(adapter, 7, schema.registry, exact))
  assert_eq(value.node_count(), 2)
  assert_eq(value.depth(), 1)
  let exceeded = expect_ok(@access.SnapshotLimits::new(64, 1, 10000, 1048576))
  assert_true(
    snapshot_error(
      @access.snapshot(adapter, 7, schema.registry, exceeded),
      @core.ErrorCode::LimitExceeded,
      [@core.PathSegment::Case(1), @core.PathSegment::Index(0)],
    ),
  )
}
