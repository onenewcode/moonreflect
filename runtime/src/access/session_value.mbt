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
