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
/// Path-aware adapter session. `SnapshotContext` (limits.mbt) owns the budget
/// primitives; this wrapper adds the relative path and the controlled
/// constructors used by adapters.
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
pub fn SnapshotSession::path(
  self : SnapshotSession,
) -> Array[@core.PathSegment] {
  self.path.copy()
}

///|
pub fn SnapshotSession::depth(self : SnapshotSession) -> Int32 {
  self.depth
}

///|
pub fn SnapshotSession::check_children(
  self : SnapshotSession,
  count : Int32,
) -> Result[Unit, @core.ReflectError] {
  self.context.check_children(count, self.path)
}

///|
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
/// Enter a child Value. This checks the session depth budget before the adapter
/// recurses, so cyclic sources terminate without relying on the call stack.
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
pub fn SnapshotSession::field(
  self : SnapshotSession,
  id : Int32,
) -> SnapshotSession {
  self.child(@core.PathSegment::Field(id))
}

///|
pub fn SnapshotSession::case(
  self : SnapshotSession,
  id : Int32,
) -> SnapshotSession {
  self.child(@core.PathSegment::Case(id))
}

///|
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
pub fn SnapshotSession::unit(
  self : SnapshotSession,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::unit())
  }
}

///|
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
pub fn SnapshotSession::projection_unavailable(
  self : SnapshotSession,
) -> Result[@core.Value, @core.ReflectError] {
  Err(access_error(@core.ProjectionUnavailable, self.path))
}

///|
pub fn SnapshotSession::unsupported_type(
  self : SnapshotSession,
) -> Result[@core.Value, @core.ReflectError] {
  Err(access_error(@core.UnsupportedType, self.path))
}

///|
pub struct Adapter[T] {
  priv type_ref : @core.TypeRef
  priv encode : (T, SnapshotSession) -> Result[@core.Value, @core.ReflectError]
}

///|
pub fn[T] Adapter::new(
  type_ref : @core.TypeRef,
  encode : (T, SnapshotSession) -> Result[@core.Value, @core.ReflectError],
) -> Adapter[T] {
  { type_ref, encode, }
}

///|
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
