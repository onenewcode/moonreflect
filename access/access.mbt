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
pub struct SnapshotLimits {
  priv max_depth : Int32
  priv max_nodes : Int32
  priv max_collection : Int32
  priv max_string_bytes : Int32
}

///|
pub fn SnapshotLimits::new(
  max_depth : Int32,
  max_nodes : Int32,
  max_collection : Int32,
  max_string_bytes : Int32,
) -> Result[SnapshotLimits, @core.ReflectError] {
  if max_depth < 0 ||
    max_depth > 64 ||
    max_nodes < 0 ||
    max_nodes > 100000 ||
    max_collection < 0 ||
    max_collection > 10000 ||
    max_string_bytes < 0 ||
    max_string_bytes > 1048576 {
    return Err(access_error(@core.LimitExceeded, []))
  }
  Ok({ max_depth, max_nodes, max_collection, max_string_bytes, })
}

///|
pub fn SnapshotLimits::default() -> SnapshotLimits {
  {
    max_depth: 64,
    max_nodes: 100000,
    max_collection: 10000,
    max_string_bytes: 1048576,
  }
}

///|
pub fn SnapshotLimits::max_depth(self : SnapshotLimits) -> Int32 {
  self.max_depth
}

///|
pub fn SnapshotLimits::max_nodes(self : SnapshotLimits) -> Int32 {
  self.max_nodes
}

///|
pub fn SnapshotLimits::max_collection(self : SnapshotLimits) -> Int32 {
  self.max_collection
}

///|
pub fn SnapshotLimits::max_string_bytes(self : SnapshotLimits) -> Int32 {
  self.max_string_bytes
}

///|
/// Opaque sampling context. Adapters use the controlled constructors below to
/// charge the session budget and keep error paths relative to the snapshot root.
pub struct SnapshotContext {
  priv limits : SnapshotLimits
  priv path : Array[@core.PathSegment]
  priv depth : Int32
}

///|
fn snapshot_context(
  limits : SnapshotLimits,
  path : Array[@core.PathSegment],
) -> SnapshotContext {
  { limits, path: path.copy(), depth: 0, }
}

///|
fn snapshot_context_at(
  limits : SnapshotLimits,
  path : Array[@core.PathSegment],
  depth : Int32,
) -> SnapshotContext {
  { limits, path: path.copy(), depth, }
}

///|
pub fn SnapshotContext::path(
  self : SnapshotContext,
) -> Array[@core.PathSegment] {
  self.path.copy()
}

///|
pub fn SnapshotContext::depth(self : SnapshotContext) -> Int32 {
  self.depth
}

///|
pub fn SnapshotContext::child(
  self : SnapshotContext,
  segment : @core.PathSegment,
) -> SnapshotContext {
  snapshot_context_at(self.limits, path_with(self.path, segment), self.depth)
}

///|
/// Enter a child Value. This checks the session depth budget before the adapter
/// recurses, so cyclic sources terminate without relying on the call stack.
pub fn SnapshotContext::descend(
  self : SnapshotContext,
  segment : @core.PathSegment,
) -> Result[SnapshotContext, @core.ReflectError] {
  let path = path_with(self.path, segment)
  if self.depth + 1 > self.limits.max_depth {
    return Err(access_error(@core.LimitExceeded, path))
  }
  Ok(snapshot_context_at(self.limits, path, self.depth + 1))
}

///|
pub fn SnapshotContext::field(
  self : SnapshotContext,
  id : Int32,
) -> SnapshotContext {
  self.child(@core.PathSegment::Field(id))
}

///|
pub fn SnapshotContext::case(
  self : SnapshotContext,
  id : Int32,
) -> SnapshotContext {
  self.child(@core.PathSegment::Case(id))
}

///|
pub fn SnapshotContext::index(
  self : SnapshotContext,
  index : Int32,
) -> SnapshotContext {
  self.child(@core.PathSegment::Index(index))
}

///|
fn check_node_root(
  limits : SnapshotLimits,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  if limits.max_nodes < 1 {
    return Err(access_error(@core.LimitExceeded, path))
  }
  Ok(())
}

///|
fn check_child_budget(
  child : @core.Value,
  limits : SnapshotLimits,
  nodes : Int32,
  depth : Int32,
  path : Array[@core.PathSegment],
) -> Result[(Int32, Int32), @core.ReflectError] {
  if child.depth() + 1 > limits.max_depth {
    return Err(access_error(@core.LimitExceeded, path))
  }
  if child.node_count() > limits.max_nodes - nodes {
    return Err(access_error(@core.LimitExceeded, path))
  }
  Ok((nodes + child.node_count(), depth.max(child.depth() + 1)))
}

///|
fn check_collection(
  length : Int32,
  limits : SnapshotLimits,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  if length > limits.max_collection {
    return Err(access_error(@core.LimitExceeded, path))
  }
  Ok(())
}

///|
pub fn SnapshotContext::unit(
  self : SnapshotContext,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::unit())
  }
}

///|
pub fn SnapshotContext::bool(
  self : SnapshotContext,
  value : Bool,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::bool(value))
  }
}

///|
pub fn SnapshotContext::int(
  self : SnapshotContext,
  value : Int32,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::int(value))
  }
}

///|
pub fn SnapshotContext::int64(
  self : SnapshotContext,
  value : Int64,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::int64(value))
  }
}

///|
pub fn SnapshotContext::double(
  self : SnapshotContext,
  value : Double,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) => Ok(@core.Value::double(value))
  }
}

///|
pub fn SnapshotContext::string(
  self : SnapshotContext,
  value : String,
) -> Result[@core.Value, @core.ReflectError] {
  if utf8_bytes(value) > self.limits.max_string_bytes {
    return Err(access_error(@core.LimitExceeded, self.path))
  }
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) =>
      match @core.Value::string(value) {
        Ok(result) => Ok(result)
        Err(error) => Err(prefix_error(error, self.path))
      }
  }
}

///|
pub fn SnapshotContext::structure(
  self : SnapshotContext,
  desc : @core.TypeDesc,
  fields : Array[(Int32, @core.Value)],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(fields.length(), self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut nodes = 1
  let mut depth = 0
  for (id, child) in fields {
    let child_path = path_with(self.path, @core.PathSegment::Field(id))
    match check_child_budget(child, self.limits, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
  }
  match @core.Value::structure(desc, fields) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::enum_unit(
  self : SnapshotContext,
  desc : @core.TypeDesc,
  case_id : Int32,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) =>
      match @core.Value::enum_unit(desc, case_id) {
        Ok(result) => Ok(result)
        Err(error) => Err(prefix_error(error, self.path))
      }
  }
}

///|
pub fn SnapshotContext::enum_tuple(
  self : SnapshotContext,
  desc : @core.TypeDesc,
  case_id : Int32,
  items : Array[@core.Value],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(items.length(), self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self.limits, self.path) {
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
    match check_child_budget(child, self.limits, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
  }
  match @core.Value::enum_tuple(desc, case_id, items) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::enum_named(
  self : SnapshotContext,
  desc : @core.TypeDesc,
  case_id : Int32,
  fields : Array[(Int32, @core.Value)],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(fields.length(), self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self.limits, self.path) {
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
    match check_child_budget(child, self.limits, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
  }
  match @core.Value::enum_named(desc, case_id, fields) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::array(
  self : SnapshotContext,
  type_ref : @core.TypeRef,
  items : Array[@core.Value],
) -> Result[@core.Value, @core.ReflectError] {
  match check_collection(items.length(), self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match check_node_root(self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let mut nodes = 1
  let mut depth = 0
  for i, child in items {
    let child_path = path_with(self.path, @core.PathSegment::Index(i))
    match check_child_budget(child, self.limits, nodes, depth, child_path) {
      Err(error) => return Err(error)
      Ok((next_nodes, next_depth)) => {
        nodes = next_nodes
        depth = next_depth
      }
    }
  }
  match @core.Value::array(type_ref, items) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::none(
  self : SnapshotContext,
  type_ref : @core.TypeRef,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => Err(error)
    Ok(_) =>
      match @core.Value::none(type_ref) {
        Ok(result) => Ok(result)
        Err(error) => Err(prefix_error(error, self.path))
      }
  }
}

///|
pub fn SnapshotContext::some(
  self : SnapshotContext,
  type_ref : @core.TypeRef,
  value : @core.Value,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let child_path = path_with(self.path, @core.PathSegment::Index(0))
  match check_child_budget(value, self.limits, 1, 0, child_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match @core.Value::some(type_ref, value) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::ok(
  self : SnapshotContext,
  type_ref : @core.TypeRef,
  value : @core.Value,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let child_path = path_with(self.path, @core.PathSegment::Index(0))
  match check_child_budget(value, self.limits, 1, 0, child_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match @core.Value::ok(type_ref, value) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::err(
  self : SnapshotContext,
  type_ref : @core.TypeRef,
  value : @core.Value,
) -> Result[@core.Value, @core.ReflectError] {
  match check_node_root(self.limits, self.path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let child_path = path_with(self.path, @core.PathSegment::Index(0))
  match check_child_budget(value, self.limits, 1, 0, child_path) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match @core.Value::err(type_ref, value) {
    Ok(result) => Ok(result)
    Err(error) => Err(prefix_error(error, self.path))
  }
}

///|
pub fn SnapshotContext::projection_unavailable(
  self : SnapshotContext,
) -> Result[@core.Value, @core.ReflectError] {
  Err(access_error(@core.ProjectionUnavailable, self.path))
}

///|
pub fn SnapshotContext::unsupported_type(
  self : SnapshotContext,
) -> Result[@core.Value, @core.ReflectError] {
  Err(access_error(@core.UnsupportedType, self.path))
}

///|
pub struct Adapter[T] {
  priv type_ref : @core.TypeRef
  priv encode : (T, SnapshotContext) -> Result[@core.Value, @core.ReflectError]
}

///|
pub fn[T] Adapter::new(
  type_ref : @core.TypeRef,
  encode : (T, SnapshotContext) -> Result[@core.Value, @core.ReflectError],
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
  if depth > limits.max_depth {
    return Err(access_error(@core.LimitExceeded, path))
  }
  if budget[0] >= limits.max_nodes {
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
              if utf8_bytes(text) > limits.max_string_bytes {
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
      if actual.length() > limits.max_collection {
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
          if actual.length() > limits.max_collection {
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
          if actual.length() > limits.max_collection {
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
      if actual.length() > limits.max_collection {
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
  let context = snapshot_context(limits, [])
  let value = match (adapter.encode)(source, context) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if value.type_ref() != adapter.type_ref {
    return Err(access_error(@core.TypeMismatch, []))
  }
  if value.depth() > limits.max_depth || value.node_count() > limits.max_nodes {
    return Err(access_error(@core.LimitExceeded, []))
  }
  match validate_value(value, registry, limits, [], [0], 0) {
    Ok(_) => Ok(value)
    Err(error) => Err(error)
  }
}
