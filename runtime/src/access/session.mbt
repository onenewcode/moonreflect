///|
/// Positions use array indices rather than parent/child object references, so
/// the shared session cannot retain reference cycles on the native backend.
priv struct SnapshotPosition {
  parent : Int32
  children : Map[(Int32, Int32), Int32]
  path : Array[@core.PathSegment]
  is_value : Bool
  mut reserved : Bool
  mut covered : Int32
}

///|
fn snapshot_position(
  parent : Int32,
  path : Array[@core.PathSegment],
  is_value : Bool,
) -> SnapshotPosition {
  { parent, children: Map([]), path, is_value, reserved: false, covered: 0, }
}

///|
fn position_child(
  positions : Array[SnapshotPosition],
  index : Int32,
  segment : @core.PathSegment,
) -> Int32 {
  let (tag, id, is_value) = match segment {
    @core.PathSegment::Field(id) => (0, id, true)
    @core.PathSegment::Case(id) => (1, id, false)
    @core.PathSegment::Index(index) => (2, index, true)
  }
  let position = positions[index]
  match position.children.get((tag, id)) {
    Some(child) => child
    None => {
      let child = positions.length()
      positions.push(
        snapshot_position(index, path_with(position.path, segment), is_value),
      )
      position.children.set((tag, id), child)
      child
    }
  }
}

///|
fn position_add_coverage(
  positions : Array[SnapshotPosition],
  index : Int32,
  count : Int32,
) -> Unit {
  let mut cursor = index
  while cursor >= 0 {
    let position = positions[cursor]
    position.covered = position.covered + count
    cursor = position.parent
  }
}

///|
fn position_reserve(
  positions : Array[SnapshotPosition],
  index : Int32,
  context : SnapshotContext,
) -> Result[Unit, @core.ReflectError] {
  let position = positions[index]
  if position.reserved {
    return Ok(())
  }
  if position.parent >= 0 {
    match position_reserve(positions, position.parent, context) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
  }
  if position.is_value {
    match context.take_node(position.path) {
      Err(error) => return Err(error)
      Ok(_) => position_add_coverage(positions, index, 1)
    }
  }
  position.reserved = true
  Ok(())
}

///|
/// Path-aware encoding session supplied only by `snapshot`. Aliases and child
/// sessions share node reservations; each distinct Value path pays once during
/// encoding, and reused subtrees pay their full logical count at each occurrence.
/// Paths are relative to the snapshot root. Use `descend` before recursively
/// sampling a child, and check collection sizes before allocating encoded arrays.
/// Path-only helpers do not check depth. Do not retain/use sessions beyond their
/// callback or reuse them after an encoding failure: earlier reservations can
/// remain charged. Sessions are not concurrent/reentrant budget transactions.
/// Completed Values contain no source objects, sessions or callback getters.
pub struct SnapshotSession {
  priv context : SnapshotContext
  priv path : Array[@core.PathSegment]
  priv depth : Int32
  priv positions : Array[SnapshotPosition]
  priv position : Int32
}

///|
fn snapshot_session(
  limits : SnapshotLimits,
  path : Array[@core.PathSegment],
) -> SnapshotSession {
  {
    context: SnapshotContext::new(limits),
    path: path.copy(),
    depth: 0,
    positions: [snapshot_position(-1, path.copy(), true)],
    position: 0,
  }
}

///|
fn snapshot_session_at(
  context : SnapshotContext,
  path : Array[@core.PathSegment],
  depth : Int32,
  positions : Array[SnapshotPosition],
  position : Int32,
) -> SnapshotSession {
  { context, path: path.copy(), depth, positions, position, }
}

///|
/// Copy this session's relative path. Mutating the result cannot change any
/// session, sibling, node reservation or future error path.
pub fn SnapshotSession::path(
  self : SnapshotSession,
) -> Array[@core.PathSegment] {
  self.path.copy()
}

///|
/// Return the explicit recursion depth, root 0. Only `descend` increases it;
/// path-only child/field/case/index helpers leave it unchanged.
pub fn SnapshotSession::depth(self : SnapshotSession) -> Int32 {
  self.depth
}

///|
/// Check a nonnegative source collection length against the per-node child
/// bound before allocating/copying its encoded children. Equality succeeds;
/// excess returns `LimitExceeded` at this path. No node is charged by this check.
pub fn SnapshotSession::check_children(
  self : SnapshotSession,
  count : Int32,
) -> Result[Unit, @core.ReflectError] {
  self.context.check_children(count, self.path)
}

///|
/// Append a path segment while sharing node accounting and keeping depth
/// unchanged. It neither reserves a Value nor checks recursion depth. This is
/// a path annotation helper; use `descend` for recursive child sampling. Case
/// annotations reserve no additional Value when later accounted.
pub fn SnapshotSession::child(
  self : SnapshotSession,
  segment : @core.PathSegment,
) -> SnapshotSession {
  snapshot_session_at(
    self.context,
    path_with(self.path, segment),
    self.depth,
    self.positions,
    position_child(self.positions, self.position, segment),
  )
}

///|
/// Enter a child Value before recursive encoding: append `segment`, increment
/// depth and reserve uncharged ancestor/child Value positions. Check depth first,
/// then shared node budget; excess returns `LimitExceeded` at the child/current
/// reservation path. Case is a path wrapper, so normally use `case(id)` then
/// descend with Field/Index for its child. Successful child sessions share
/// accounting. A failure may leave earlier ancestor reservations charged; abort
/// that encoding. Cyclic sources terminate only if adapters obey these checks.
pub fn SnapshotSession::descend(
  self : SnapshotSession,
  segment : @core.PathSegment,
) -> Result[SnapshotSession, @core.ReflectError] {
  let path = path_with(self.path, segment)
  let depth = @budget.enter(self.depth, self.context.max_depth())
  if depth < 0 {
    return Err(access_error(@core.LimitExceeded, path))
  }
  let child = snapshot_session_at(
    self.context,
    path,
    depth,
    self.positions,
    position_child(self.positions, self.position, segment),
  )
  match check_node_root(child) {
    Err(error) => Err(error)
    Ok(_) => Ok(child)
  }
}

///|
/// Annotate Field(id) at unchanged depth, sharing accounting. This does not
/// validate the ID/descriptor or check recursion; use descend(Field(id)) before
/// recursive sampling, then validate the completed struct through `structure`.
pub fn SnapshotSession::field(
  self : SnapshotSession,
  id : Int32,
) -> SnapshotSession {
  self.child(@core.PathSegment::Field(id))
}

///|
/// Annotate Case(id) without increasing depth or charging an extra Value. It
/// does not validate that the case is public; the enum factory performs that
/// check. Descend from here with a Field/Index when sampling payload children.
pub fn SnapshotSession::case(
  self : SnapshotSession,
  id : Int32,
) -> SnapshotSession {
  self.child(@core.PathSegment::Case(id))
}

///|
/// Annotate Index(index) at unchanged depth; does not check bounds or recursion.
/// Node accounting is shared. Use descend(Index(index)) before child recursion.
pub fn SnapshotSession::index(
  self : SnapshotSession,
  index : Int32,
) -> SnapshotSession {
  self.child(@core.PathSegment::Index(index))
}

///|
fn check_node_root(
  session : SnapshotSession,
) -> Result[Unit, @core.ReflectError] {
  position_reserve(session.positions, session.position, session.context)
}

///|
/// Charge an existing immutable subtree only for positions that have not
/// already been reserved while encoding. Each different path pays its full
/// logical subtree count, even when the same Value appears more than once.
fn SnapshotSession::account_value(
  self : SnapshotSession,
  value : @core.Value,
) -> Result[Unit, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let missing = value.node_count() - self.positions[self.position].covered
  if missing > 0 {
    match self.context.take_nodes(missing, self.path) {
      Err(error) => return Err(error)
      Ok(_) => position_add_coverage(self.positions, self.position, missing)
    }
  }
  Ok(())
}
