///|
fn access_error(
  code : @core.ErrorCode,
  path : Array[@core.PathSegment],
) -> @core.ReflectError {
  @core.ReflectError::new(code, path)
}

///|
fn path_with(
  path : Array[@core.PathSegment],
  segment : @core.PathSegment,
) -> Array[@core.PathSegment] {
  let next = path.copy()
  next.push(segment)
  next
}

///|
fn prefix_error(
  error : @core.ReflectError,
  prefix : Array[@core.PathSegment],
) -> @core.ReflectError {
  let path = prefix.copy()
  for segment in error.path() {
    path.push(segment)
  }
  access_error(error.code(), path)
}

///|
fn utf8_bytes(value : String) -> Int32 {
  let mut bytes = 0
  for character in value.iter() {
    let code = character.to_int()
    let width = if code <= 0x7f {
      1
    } else if code <= 0x7ff {
      2
    } else if code <= 0xffff {
      3
    } else {
      4
    }
    bytes = bytes + width
  }
  bytes
}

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
  if self.depth + 1 > self.context.max_depth() {
    return Err(access_error(@core.LimitExceeded, path))
  }
  let child = snapshot_session_at(
    self.context,
    path,
    self.depth + 1,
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

///|
fn check_child_budget(
  child : @core.Value,
  context : SnapshotContext,
  nodes : Int32,
  depth : Int32,
  path : Array[@core.PathSegment],
) -> Result[(Int32, Int32), @core.ReflectError] {
  if child.depth() + 1 > context.max_depth() {
    return Err(access_error(@core.LimitExceeded, path))
  }
  if child.node_count() > context.max_nodes() - nodes {
    return Err(access_error(@core.LimitExceeded, path))
  }
  Ok((nodes + child.node_count(), depth.max(child.depth() + 1)))
}

///|
fn check_collection(
  length : Int32,
  context : SnapshotContext,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  context.check_children(length, path)
}

///|
/// Reserve this Value position and unreserved ancestors, then create builtin
/// Unit. Node-budget excess returns `LimitExceeded` at the first uncharged path.
/// Reusing a position does not charge it twice; no source reference is retained.
pub fn SnapshotSession::unit(
  self : SnapshotSession,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::unit())
  }
}

///|
/// Reserve this position/ancestors and encode builtin Bool. Node-budget excess
/// returns `LimitExceeded` at the failing reservation path. No partial Value is
/// returned; abandon this encoding after failure because earlier charges remain.
pub fn SnapshotSession::bool(
  self : SnapshotSession,
  value : Bool,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::bool(value))
  }
}

///|
/// Reserve this position/ancestors and store Int32 exactly as builtin Int.
/// Node-budget excess returns `LimitExceeded` at its reservation path; earlier
/// reservations remain charged on failure. No source object is retained.
pub fn SnapshotSession::int(
  self : SnapshotSession,
  value : Int32,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::int(value))
  }
}

///|
/// Reserve this position/ancestors and store builtin Int64 without a Double
/// conversion. Node-budget excess is `LimitExceeded` at its reservation path;
/// success preserves values beyond 2^53 and stores no source object.
pub fn SnapshotSession::int64(
  self : SnapshotSession,
  value : Int64,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::int64(value))
  }
}

///|
/// Reserve this position/ancestors and store builtin Double, including NaN,
/// infinities and negative zero. Node-budget excess is `LimitExceeded` at the
/// failing reservation path. This is value encoding, not JSON serialization.
pub fn SnapshotSession::double(
  self : SnapshotSession,
  value : Double,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::double(value))
  }
}

///|
/// Check the per-string UTF-8 budget before reserving this node, then store the
/// immutable String using core's fixed fallback bound. Excess returns
/// `LimitExceeded` at this path (or an ancestor node reservation path). Empty and
/// exact-boundary strings succeed; lone UTF-16 surrogates cost 3 bytes. Counters
/// already charged are not rolled back on failure; no encoded buffer is made
/// before the text check.
pub fn SnapshotSession::string(
  self : SnapshotSession,
  value : String,
) -> Result[@core.Value, @core.ReflectError] {
  match self.context.check_text(value, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) =>
      match @core.Value::string(value) {
        Ok(result) => Ok(result)
        Err(error) => Err(prefix_error(error, self.path))
      }
  }
}

///|
/// Build a complete public struct using core's descriptor/order/type checks.
/// Before core construction, check collection length, reserve root/ancestors,
/// then each child's subtree depth/node bounds and shared accounting in order.
/// Session excess is `LimitExceeded` at this root or Field(child); core errors
/// (`KindMismatch`, `TypeMismatch`, fallback `LimitExceeded`) are prefixed by this
/// session path. Copy the fields array and share only immutable Values. No
/// partial Value escapes; charges can remain after failure. Sample recursive
/// children with descend first and keep source stable during the entire snapshot.
pub fn SnapshotSession::structure(
  self : SnapshotSession,
  desc : @core.TypeDesc,
  fields : Array[(Int32, @core.Value)],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(fields.length(), self.context, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut nodes = 1
  let mut depth = 0
  for (id, child) in fields {
    let child_path = path_with(self.path, @core.PathSegment::Field(id))
    match check_child_budget(child, self.context, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
    match self.field(id).account_value(child) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
  }
  match @core.Value::structure(desc, fields) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Reserve the node and construct a public enum unit case. Session node excess
/// is `LimitExceeded`; core reports `KindMismatch`, `UnknownCase` or
/// `TypeMismatch` with paths prefixed by this session path. A unit case adds no
/// payload node. Failure returns no partial Value and can leave charges consumed.
pub fn SnapshotSession::enum_unit(
  self : SnapshotSession,
  desc : @core.TypeDesc,
  case_id : Int32,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) =>
      match @core.Value::enum_unit(desc, case_id) {
        Ok(result) => Ok(result)
        Err(error) => Err(prefix_error(error, self.path))
      }
  }
}

///|
/// Encode a complete public tuple case, copying `items` in declaration order.
/// First check collection length and reserve this node; then check/account child
/// subtree depth/nodes at Case(case_id)/Index(i), before core's enum kind/case/
/// shape/type validation. Session excess is `LimitExceeded`; core errors are
/// prefixed by this path. Shared children count per occurrence, with no wrapper
/// node. Failure yields no partial Value and does not refund prior reservations.
pub fn SnapshotSession::enum_tuple(
  self : SnapshotSession,
  desc : @core.TypeDesc,
  case_id : Int32,
  items : Array[@core.Value],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(items.length(), self.context, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut nodes = 1
  let mut depth = 0
  for i, child in items {
    let child_path = path_with(
      path_with(self.path, @core.PathSegment::Case(case_id)),
      @core.PathSegment::Index(i),
    )
    match check_child_budget(child, self.context, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
    match self.case(case_id).index(i).account_value(child) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
  }
  match @core.Value::enum_tuple(desc, case_id, items) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Encode a complete public Named case, copying ordered FieldId/Value pairs.
/// Check collection length, reserve root, and check/account child subtree budgets
/// at Case(case_id)/Field(id) before core's kind/case/shape/order/type checks.
/// Session excess is `LimitExceeded`; core errors are prefixed by this path.
/// Empty Named stays distinct from Unit. Returned children are immutable;
/// failure yields no partial Value and prior node charges can remain consumed.
pub fn SnapshotSession::enum_named(
  self : SnapshotSession,
  desc : @core.TypeDesc,
  case_id : Int32,
  fields : Array[(Int32, @core.Value)],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(fields.length(), self.context, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut nodes = 1
  let mut depth = 0
  for (id, child) in fields {
    let child_path = path_with(
      path_with(self.path, @core.PathSegment::Case(case_id)),
      @core.PathSegment::Field(id),
    )
    match check_child_budget(child, self.context, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
    match self.case(case_id).field(id).account_value(child) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
  }
  match @core.Value::enum_named(desc, case_id, fields) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Encode a builtin Array, copying `items`, possibly empty. Check collection size,
/// reserve root, then check/account each child's depth/logical nodes before core
/// checks Array identity and child TypeRefs. Session excess is `LimitExceeded`
/// at this path or Index(i); core errors are prefixed by this path. Shared
/// immutable subtrees count per occurrence; no partial Value escapes on failure
/// and prior reservations remain. Check size before allocating the input array.
pub fn SnapshotSession::array(
  self : SnapshotSession,
  type_ref : @core.TypeRef,
  items : Array[@core.Value],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(items.length(), self.context, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut nodes = 1
  let mut depth = 0
  for i, child in items {
    let child_path = path_with(self.path, @core.PathSegment::Index(i))
    match check_child_budget(child, self.context, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
    match self.index(i).account_value(child) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
  }
  match @core.Value::array(type_ref, items) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Reserve this node and encode builtin None. Wrong Option identity returns
/// core `KindMismatch` prefixed by this path; node excess is `LimitExceeded` at
/// its reservation path. None has no child and is distinct from encoding failure.
pub fn SnapshotSession::none(
  self : SnapshotSession,
  type_ref : @core.TypeRef,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) =>
      match @core.Value::none(type_ref) {
        Ok(result) => Ok(result)
        Err(error) => Err(prefix_error(error, self.path))
      }
  }
}

///|
/// Reserve root, check/account the child's subtree budget at Index(0), then
/// encode builtin Some with matching full argument TypeRef. Core kind/type/
/// fallback errors are prefixed by this session path; session excess is
/// `LimitExceeded`. The child is immutable, no partial Value is returned, and
/// prior node reservations remain charged after failure.
pub fn SnapshotSession::some(
  self : SnapshotSession,
  type_ref : @core.TypeRef,
  value : @core.Value,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let child_path = path_with(self.path, @core.PathSegment::Index(0))
  match check_child_budget(value, self.context, 1, 0, child_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match self.index(0).account_value(value) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match @core.Value::some(type_ref, value) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Reserve root, check/account the child at Index(0), and encode builtin Result
/// Ok using argument 0. Session excess is `LimitExceeded`; core kind/type/fallback
/// errors are prefixed by this path. Immutable child sharing is safe; failure
/// returns no partial Value and does not roll back previous charges.
pub fn SnapshotSession::ok(
  self : SnapshotSession,
  type_ref : @core.TypeRef,
  value : @core.Value,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let child_path = path_with(self.path, @core.PathSegment::Index(0))
  match check_child_budget(value, self.context, 1, 0, child_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match self.index(0).account_value(value) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match @core.Value::ok(type_ref, value) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Reserve root, check/account the child at Index(0), and encode builtin Result
/// Err using argument 1. The stored Err is a value, not encoding failure. Session
/// excess is `LimitExceeded`; core kind/type/fallback errors are prefixed by this
/// path. No partial Value or mutable alias escapes; prior charges are not refunded.
pub fn SnapshotSession::err(
  self : SnapshotSession,
  type_ref : @core.TypeRef,
  value : @core.Value,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let child_path = path_with(self.path, @core.PathSegment::Index(0))
  match check_child_budget(value, self.context, 1, 0, child_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match self.index(0).account_value(value) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match @core.Value::err(type_ref, value) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
/// Fail with `ProjectionUnavailable` at this public parent path, without charging
/// nodes. Use before adding hidden case/field details so neither the error nor
/// path reveals hidden names, IDs or source values. No partial Value is returned.
pub fn SnapshotSession::projection_unavailable(
  self : SnapshotSession,
) -> Result[@core.Value, @core.ReflectError] {
  Err(access_error(@core.ProjectionUnavailable, self.path))
}

///|
/// Fail with `UnsupportedType` at this path, without charging nodes or storing
/// a source value. Use for source types without a supported public encoding.
pub fn SnapshotSession::unsupported_type(
  self : SnapshotSession,
) -> Result[@core.Value, @core.ReflectError] {
  Err(access_error(@core.UnsupportedType, self.path))
}

///|
/// A typed read-only projection from MoonBit T to one schema TypeRef. Private
/// fields retain the encoder and identity; T is checked by the compiler, and the
/// TypeRef cannot justify casting an unknown object. Encoders must opt in public
/// members, keep sources unmodified/stable during sampling, and obey session
/// checks before recursion/allocation. Custom callback loops or side effects
/// cannot be automatically constrained. The adapter retains its callback/captures;
/// a completed Value retains neither the adapter nor the source.
pub struct Adapter[T] {
  priv type_ref : @core.TypeRef
  priv encode : (T, SnapshotSession) -> Result[@core.Value, @core.ReflectError]
}

///|
/// Retain an immutable target TypeRef and typed encoder without invoking it or
/// resolving a registry. The encoder receives a fresh snapshot-owned session;
/// it must propagate errors with public relative paths and build complete Values.
/// Root identity and all nodes are verified by snapshot. The adapter may be
/// reused across calls; synchronization of captured mutable state is the caller's
/// responsibility. It grants no access to private source members.
pub fn[T] Adapter::new(
  type_ref : @core.TypeRef,
  encode : (T, SnapshotSession) -> Result[@core.Value, @core.ReflectError],
) -> Adapter[T] {
  { type_ref, encode, }
}

///|
/// Return the immutable target schema identity, not a cast/type witness for T.
pub fn[T] Adapter::type_ref(self : Adapter[T]) -> @core.TypeRef {
  self.type_ref
}

///|
fn validate_value(
  value : @core.Value,
  registry : @registry.Registry,
  limits : SnapshotLimits,
  path : Array[@core.PathSegment],
  budget : Array[Int32],
  depth : Int32,
) -> Result[Unit, @core.ReflectError] {
  if depth > limits.max_depth() {
    return Err(access_error(@core.LimitExceeded, path))
  }
  if budget[0] >= limits.max_nodes() {
    return Err(access_error(@core.LimitExceeded, path))
  }
  budget[0] = budget[0] + 1
  let desc = match registry.lookup(value.type_ref()) {
    Ok(desc) => desc
    Err(error) => return Err(access_error(error.code(), path))
  }
  if desc.kind() != value.kind() {
    return Err(access_error(@core.KindMismatch, path))
  }
  match value.kind() {
    @core.Scalar =>
      match value.type_ref().builtin_tag() {
        Some(@core.String) =>
          match value.as_string() {
            Ok(text) =>
              if utf8_bytes(text) > limits.max_text_bytes() {
                Err(access_error(@core.LimitExceeded, path))
              } else {
                Ok(())
              }
            Err(_) => Err(access_error(@core.TypeMismatch, path))
          }
        _ => Ok(())
      }
    @core.Struct => {
      let expected = match desc.fields() {
        Ok(fields) => fields
        Err(_) => return Err(access_error(@core.KindMismatch, path))
      }
      let actual = match value.fields() {
        Ok(fields) => fields
        Err(_) => return Err(access_error(@core.TypeMismatch, path))
      }
      if actual.length() > limits.max_children() {
        return Err(access_error(@core.LimitExceeded, path))
      }
      if actual.length() != expected.length() {
        return Err(access_error(@core.TypeMismatch, path))
      }
      for i, (id, child) in actual {
        let field = expected[i]
        if id != field.id() {
          return Err(access_error(@core.TypeMismatch, path))
        }
        let child_path = path_with(path, @core.PathSegment::Field(id))
        if child.type_ref() != field.type_ref() {
          return Err(access_error(@core.TypeMismatch, child_path))
        }
        match
          validate_value(child, registry, limits, child_path, budget, depth + 1) {
          Err(error) => return Err(error)
          Ok(_) => ()
        }
      }
      Ok(())
    }
    @core.Enum => {
      let case_id = match value.case_id() {
        Ok(id) => id
        Err(_) => return Err(access_error(@core.TypeMismatch, path))
      }
      let case = match desc.lookup_case(case_id) {
        Ok(case) => case
        Err(error) =>
          return Err(
            access_error(
              error.code(),
              path_with(path, @core.PathSegment::Case(case_id)),
            ),
          )
      }
      let payload = case.payload()
      match payload.kind() {
        @core.Unit =>
          match (value.items(), value.fields()) {
            (Err(_), Err(_)) => Ok(())
            _ => Err(access_error(@core.TypeMismatch, path))
          }
        @core.Tuple => {
          let expected = match payload.items() {
            Ok(items) => items
            Err(_) => return Err(access_error(@core.KindMismatch, path))
          }
          let actual = match value.items() {
            Ok(items) => items
            Err(_) => return Err(access_error(@core.TypeMismatch, path))
          }
          if actual.length() > limits.max_children() {
            return Err(access_error(@core.LimitExceeded, path))
          }
          if actual.length() != expected.length() {
            return Err(access_error(@core.TypeMismatch, path))
          }
          for i, child in actual {
            let child_path = path_with(
              path_with(path, @core.PathSegment::Case(case_id)),
              @core.PathSegment::Index(i),
            )
            if child.type_ref() != expected[i] {
              return Err(access_error(@core.TypeMismatch, child_path))
            }
            match
              validate_value(
                child,
                registry,
                limits,
                child_path,
                budget,
                depth + 1,
              ) {
              Err(error) => return Err(error)
              Ok(_) => ()
            }
          }
          Ok(())
        }
        @core.Named => {
          let expected = match payload.fields() {
            Ok(fields) => fields
            Err(_) => return Err(access_error(@core.KindMismatch, path))
          }
          let actual = match value.fields() {
            Ok(fields) => fields
            Err(_) => return Err(access_error(@core.TypeMismatch, path))
          }
          if actual.length() > limits.max_children() {
            return Err(access_error(@core.LimitExceeded, path))
          }
          if actual.length() != expected.length() {
            return Err(access_error(@core.TypeMismatch, path))
          }
          for i, (id, child) in actual {
            let field = expected[i]
            if id != field.id() {
              return Err(access_error(@core.TypeMismatch, path))
            }
            let child_path = path_with(
              path_with(path, @core.PathSegment::Case(case_id)),
              @core.PathSegment::Field(id),
            )
            if child.type_ref() != field.type_ref() {
              return Err(access_error(@core.TypeMismatch, child_path))
            }
            match
              validate_value(
                child,
                registry,
                limits,
                child_path,
                budget,
                depth + 1,
              ) {
              Err(error) => return Err(error)
              Ok(_) => ()
            }
          }
          Ok(())
        }
      }
    }
    @core.Array => {
      let args = desc.type_ref().args()
      if args.length() != 1 {
        return Err(access_error(@core.KindMismatch, path))
      }
      let actual = match value.items() {
        Ok(items) => items
        Err(_) => return Err(access_error(@core.TypeMismatch, path))
      }
      if actual.length() > limits.max_children() {
        return Err(access_error(@core.LimitExceeded, path))
      }
      for i, child in actual {
        let child_path = path_with(path, @core.PathSegment::Index(i))
        if child.type_ref() != args[0] {
          return Err(access_error(@core.TypeMismatch, child_path))
        }
        match
          validate_value(child, registry, limits, child_path, budget, depth + 1) {
          Err(error) => return Err(error)
          Ok(_) => ()
        }
      }
      Ok(())
    }
    @core.Option => {
      let args = desc.type_ref().args()
      if args.length() != 1 {
        return Err(access_error(@core.KindMismatch, path))
      }
      match value.as_option() {
        Ok(None) => Ok(())
        Ok(Some(child)) => {
          let child_path = path_with(path, @core.PathSegment::Index(0))
          if child.type_ref() != args[0] {
            return Err(access_error(@core.TypeMismatch, child_path))
          }
          validate_value(child, registry, limits, child_path, budget, depth + 1)
        }
        Err(_) => Err(access_error(@core.TypeMismatch, path))
      }
    }
    @core.Result => {
      let args = desc.type_ref().args()
      if args.length() != 2 {
        return Err(access_error(@core.KindMismatch, path))
      }
      match value.as_result() {
        Ok(Ok(child)) => {
          let child_path = path_with(path, @core.PathSegment::Index(0))
          if child.type_ref() != args[0] {
            return Err(access_error(@core.TypeMismatch, child_path))
          }
          validate_value(child, registry, limits, child_path, budget, depth + 1)
        }
        Ok(Err(child)) => {
          let child_path = path_with(path, @core.PathSegment::Index(0))
          if child.type_ref() != args[1] {
            return Err(access_error(@core.TypeMismatch, child_path))
          }
          validate_value(child, registry, limits, child_path, budget, depth + 1)
        }
        Err(_) => Err(access_error(@core.TypeMismatch, path))
      }
    }
  }
}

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
