///|
fn[T, E] copy_object(
  owner : Rebuilder[T, E],
  source : T,
  projection : @core.Value?,
  registry : @registry.Registry,
  limits : @access.SnapshotLimits,
  work : Ref[Int32],
) -> Result[(T, Int32), WriteError] {
  let budget : CopyBudget = {
    object: @access.SnapshotContext::new(limits),
    work,
    active: true,
    rejected: None,
  }
  if budget.charge(0, []) is Err(_) {
    return Err(failure(LimitExceeded, [], None))
  }
  let root : RebuildContext = { budget, depth: 0, hidden: false, path: [], }
  let result = (owner.copy)(source, root)
  budget.active = false
  let identity = owner.reader.type_ref()
  if budget.rejected is Some(error) {
    return Err(owner_error(error, identity, registry, projection))
  }
  match result {
    Err(error) => Err(owner_error(error, identity, registry, projection))
    Ok(candidate) => Ok((candidate, budget.object.nodes_used()))
  }
}

///|
// Once the original projection and every edit are admitted, structural errors
// in the candidate belong to the owner. Resource and copy-capability failures
// still report their own categories.
fn candidate_error(error : WriteError) -> WriteError {
  match error.code() {
    LimitExceeded | UnsupportedType => error
    _ => failure(InvalidAdapter, error.path(), None)
  }
}

///|
/// Atomically rebuild a new T from an ordered, nonempty batch of independent
/// replacements. Use the matching owner-granted capability and frozen metadata.
/// Keep the source and policy stable until the synchronous call finishes.
/// Request length and path caps precede grant validation. Authorization and
/// overlap checks precede reading the source. Projection, path, full identity,
/// shape, case policy and budget checks precede typed copy and application.
/// Each affected edit reports its zero-based index. Final projection mismatches
/// produce `InvalidAdapter` at the first differing public node, including
/// hidden branches introduced by the owner during application. A hidden case
/// in the original source yields `ProjectionUnavailable` at its public parent.
/// Missing owner copy support yields `UnsupportedType`. Owner business
/// refusals preserve E and an owned public location. Failures discard partial
/// results and leave the grant reusable. A conforming owner recursively copies
/// private and public state, so later mutation on either side is isolated.
/// The two whole-object copies and replacement decoding share one work limit.
/// External callback effects, panics and concurrent writes are outside this
/// guarantee. See the public UserProfile consumer for a complete owner example.
///
/// ```mbt check
/// test {
///   let path = [@core.PathSegment::Index(0)]
///   let edit = @mutation.Edit::replace(path, @core.Value::int(42)).unwrap()
///   path.clear()
///   assert_eq(edit.path(), [@core.Index(0)])
///   assert_eq(edit.replacement().as_int(), Ok(42))
/// }
/// ```
pub fn[T, E] rebuild(
  adapter : Rebuilder[T, E],
  source : T,
  grant : WriteGrant[T],
  edits : Array[Edit],
  registry : @registry.Registry,
  limits : RebuildLimits,
) -> Result[T, MutationFailure[E]] {
  let batch = match check_request(adapter, grant, edits, limits) {
    Err(error) => return Err(Adapt(error))
    Ok(batch) => batch
  }
  let original = match
    @access.snapshot(adapter.reader, source, registry, limits.snapshot) {
    Err(error) =>
      return Err(
        Adapt(owner_error(error, adapter.reader.type_ref(), registry, None)),
      )
    Ok(value) => value
  }
  if preflight(original, batch, adapter.authorize, registry, limits)
    is Err(error) {
    return Err(Adapt(error))
  }
  let work = Ref(limits.max_work)
  let (detached, copied_nodes) = match
    copy_object(
      adapter,
      source,
      Some(original),
      registry,
      limits.snapshot,
      work,
    ) {
    Err(error) => return Err(Adapt(error))
    Ok(result) => result
  }
  if copied_nodes < original.node_count() {
    return Err(Adapt(failure(InvalidAdapter, [], None)))
  }
  let mut candidate = detached
  for i, edit in batch {
    if edit.value.node_count() > work.val {
      return Err(Adapt(failure(LimitExceeded, edit.target, Some(i))))
    }
    work.val -= edit.value.node_count()
    match (adapter.apply)(candidate, edit) {
      Ok(next) => candidate = next
      Err(Unsupported) =>
        return Err(Adapt(failure(UnsupportedType, edit.target, Some(i))))
      Err(Rejected(error, path)) =>
        return Err(business_failure(error, path, original, batch, Some(i)))
    }
  }
  let (result, final_nodes) = match
    copy_object(adapter, candidate, None, registry, limits.snapshot, work) {
    Err(error) => return Err(Adapt(candidate_error(error)))
    Ok(result) => result
  }
  let projected = match
    @access.snapshot(adapter.reader, result, registry, limits.snapshot) {
    Err(error) => {
      let rejected = owner_error(
        error,
        adapter.reader.type_ref(),
        registry,
        None,
      )
      return Err(Adapt(candidate_error(rejected)))
    }
    Ok(value) => value
  }
  if mismatch(original, projected, [], batch) is Some(path) {
    return Err(Adapt(failure(InvalidAdapter, path, None)))
  }
  if final_nodes < projected.node_count() {
    return Err(Adapt(failure(InvalidAdapter, [], None)))
  }
  match (adapter.validate)(result) {
    Ok(_) => Ok(result)
    Err((error, path)) =>
      Err(business_failure(error, path, projected, [], None))
  }
}
