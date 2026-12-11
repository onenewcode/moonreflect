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
