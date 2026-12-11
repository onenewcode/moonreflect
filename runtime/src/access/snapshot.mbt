///|
/// Take a typed, recursively isolated read-only snapshot of `source` through an
/// explicit adapter and frozen registry. Caller must keep all source state
/// stable during sampling; this is not a transaction against concurrent/callback
/// mutation. The encoder must check budgets before recursion/allocation. The
/// completed Value stores no source, callback or session; queries expose only
/// immutable children or copied arrays. Shared sources may be sampled repeatedly.
/// Reserve root before invoking encode (zero nodes rejects without a callback),
/// propagate encoder errors, check root TypeRef (`TypeMismatch` at []), then
/// depth/nodes and shared accounting (`LimitExceeded`). Finally validate every
/// node against registry: unknown identity `UnknownType`, kind `KindMismatch`,
/// shape/type `TypeMismatch`, missing public case `UnknownCase`, and text/child/
/// depth/node excess `LimitExceeded`, at the relative failing Value path.
/// No partial snapshot escapes. Each call gets fresh counters even after failure;
/// callback side effects cannot be rolled back and malicious callbacks can still
/// loop/allocate. Adapter T restrictions are compile-time, never a runtime cast.
///
/// ```mbt check
/// test {
///   let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
///   let adapter = @access.Adapter::new(int_type, fn(number : Int32, session) {
///     session.int(number)
///   })
///   let registry = @registry.RegistryBuilder::new().freeze().unwrap()
///   let value = @access.snapshot(
///     adapter,
///     42,
///     registry,
///     @access.SnapshotLimits::default(),
///   ).unwrap()
///   assert_eq(value.as_int(), Ok(42))
/// }
/// ```
///
/// Nested collection sampling checks children before recursion. Source mutation
/// and mutation of a returned collection leave the completed snapshot unchanged.
///
/// ```mbt check
/// test {
///   let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
///   let row_type = @core.TypeRef::builtin(@core.Array, [int_type]).unwrap()
///   let matrix_type = @core.TypeRef::builtin(@core.Array, [row_type]).unwrap()
///   let key = @core.TypeKey::new("example.matrix", "Root", 1).unwrap()
///   let root_type = @core.TypeRef::named(key, []).unwrap()
///   let field = @core.FieldDesc::new(1, "matrix", matrix_type).unwrap()
///   let descriptor = @core.TypeDesc::structure(root_type, 0, [field]).unwrap()
///   let builder = @registry.RegistryBuilder::new()
///   builder.add_batch([descriptor]).unwrap()
///   let registry = builder.freeze().unwrap()
///   let adapter = @access.Adapter::new(root_type, fn(
///     source : Array[Array[Int32]],
///     session,
///   ) {
///     let matrix_session = match session.descend(@core.Field(1)) {
///       Ok(child) => child
///       Err(error) => return Err(error)
///     }
///     match matrix_session.check_children(source.length()) {
///       Err(error) => return Err(error)
///       Ok(_) => ()
///     }
///     let rows = []
///     for row_index, row in source {
///       let row_session = match matrix_session.descend(@core.Index(row_index)) {
///         Ok(child) => child
///         Err(error) => return Err(error)
///       }
///       match row_session.check_children(row.length()) {
///         Err(error) => return Err(error)
///         Ok(_) => ()
///       }
///       let items = []
///       for index, number in row {
///         let child = match row_session.descend(@core.Index(index)) {
///           Ok(child) => child
///           Err(error) => return Err(error)
///         }
///         match child.int(number) {
///           Ok(value) => items.push(value)
///           Err(error) => return Err(error)
///         }
///       }
///       match row_session.array(row_type, items) {
///         Ok(value) => rows.push(value)
///         Err(error) => return Err(error)
///       }
///     }
///     let matrix = match matrix_session.array(matrix_type, rows) {
///       Ok(value) => value
///       Err(error) => return Err(error)
///     }
///     session.structure(descriptor, [(1, matrix)])
///   })
///   let source = [[7, 8]]
///   let value = @access.snapshot(
///     adapter,
///     source,
///     registry,
///     @access.SnapshotLimits::default(),
///   ).unwrap()
///   source[0][0] = 99
///   let row = value.get_field(1).unwrap().get_index(0).unwrap()
///   row.items().unwrap().clear()
///   assert_eq(row.get_index(0).unwrap().as_int(), Ok(7))
///   assert_eq(row.get_index(1).unwrap().as_int(), Ok(8))
///   assert_eq(source[0][0], 99)
/// }
/// ```
pub fn[T] snapshot(
  adapter : Adapter[T],
  source : T,
  registry : @registry.Registry,
  limits : SnapshotLimits,
) -> Result[@core.Value, @core.ReflectError] {
  let context = snapshot_session(limits, [])
  match check_node_root(context) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let value = match (adapter.encode)(source, context) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if value.type_ref() != adapter.type_ref {
    return Err(access_error(@core.TypeMismatch, []))
  }
  if value.depth() > limits.max_depth() ||
    value.node_count() > limits.max_nodes() {
    return Err(access_error(@core.LimitExceeded, []))
  }
  match context.account_value(value) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match validate_value(value, registry, limits, [], [0], 0) {
    Ok(_) => Ok(value)
    Err(error) => Err(error)
  }
}
