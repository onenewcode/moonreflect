///|
test "RF-VAL-01 shared nested sampling retries with fresh budgets and isolated outputs" {
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let row_type = @core.TypeRef::builtin(@core.Array, [int_type]).unwrap()
  let matrix_type = @core.TypeRef::builtin(@core.Array, [row_type]).unwrap()
  let key = @core.TypeKey::new("test.lifecycle", "Matrix", 1).unwrap()
  let root_type = @core.TypeRef::named(key, []).unwrap()
  let field = @core.FieldDesc::new(1, "matrix", matrix_type).unwrap()
  let descriptor = @core.TypeDesc::structure(root_type, 0, [field]).unwrap()
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch([descriptor]).unwrap()
  let registry = builder.freeze().unwrap()
  let reads = [0]
  let adapter = @access.Adapter::new(root_type, fn(
    source : Array[Array[Int32]],
    session,
  ) {
    let matrix_session = match session.descend(@core.Field(1)) {
      Ok(child) => child
      Err(error) => return Err(error)
    }
    match matrix_session.check_children(source.length()) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    let rows = []
    for row_index, row in source {
      let row_session = match matrix_session.descend(@core.Index(row_index)) {
        Ok(child) => child
        Err(error) => return Err(error)
      }
      match row_session.check_children(row.length()) {
        Ok(_) => ()
        Err(error) => return Err(error)
      }
      let items = []
      for index, number in row {
        let child = match row_session.descend(@core.Index(index)) {
          Ok(child) => child
          Err(error) => return Err(error)
        }
        reads[0] = reads[0] + 1
        match child.int(number) {
          Ok(value) => items.push(value)
          Err(error) => return Err(error)
        }
      }
      match row_session.array(row_type, items) {
        Ok(value) => rows.push(value)
        Err(error) => return Err(error)
      }
    }
    let matrix = match matrix_session.array(matrix_type, rows) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    session.structure(descriptor, [(1, matrix)])
  })
  let shared = [4, 5]
  let source = [shared, shared]
  let short = @access.SnapshotLimits::new(3, 7, 2, 0).unwrap()
  let failure = match @access.snapshot(adapter, source, registry, short) {
    Err(error) => error
    Ok(_) => abort("the second occurrence must consume its own subtree budget")
  }
  assert_eq(failure.code(), @core.LimitExceeded)
  assert_eq(failure.path(), [@core.Field(1), @core.Index(1), @core.Index(1)])
  failure.path().clear()
  assert_eq(failure.path(), [@core.Field(1), @core.Index(1), @core.Index(1)])
  assert_eq(reads[0], 3)
  assert_eq(shared, [4, 5])
  assert_eq(source[0], [4, 5])
  assert_eq(source[1], [4, 5])
  let exact = @access.SnapshotLimits::new(3, 8, 2, 0).unwrap()
  let value = @access.snapshot(adapter, source, registry, exact).unwrap()
  assert_eq(reads[0], 7)
  assert_eq(value.node_count(), 8)
  assert_eq(value.depth(), 3)
  let matrix = value.get_field(1).unwrap()
  let first = matrix.get_index(0).unwrap()
  let second = matrix.get_index(1).unwrap()
  shared[0] = 99
  first.items().unwrap().clear()
  matrix.items().unwrap().clear()
  assert_eq(matrix.items().unwrap().length(), 2)
  assert_eq(
    value
    .get_field(1)
    .unwrap()
    .get_index(0)
    .unwrap()
    .get_index(0)
    .unwrap()
    .as_int(),
    Ok(4),
  )
  assert_eq(first.get_index(0).unwrap().as_int(), Ok(4))
  assert_eq(second.get_index(0).unwrap().as_int(), Ok(4))
  assert_eq(first.get_index(1).unwrap().as_int(), Ok(5))
  assert_eq(second.get_index(1).unwrap().as_int(), Ok(5))
  assert_eq(shared, [99, 5])
  assert_eq(source[0], [99, 5])
  assert_eq(source[1], [99, 5])
  let refreshed = @access.snapshot(adapter, source, registry, exact).unwrap()
  assert_eq(reads[0], 11)
  assert_eq(
    refreshed
    .get_field(1)
    .unwrap()
    .get_index(1)
    .unwrap()
    .get_index(0)
    .unwrap()
    .as_int(),
    Ok(99),
  )
  assert_eq(second.get_index(0).unwrap().as_int(), Ok(4))
}
