///|
fn write_code(code : @core.ErrorCode) -> WriteCode {
  match code {
    @core.UnknownType => UnknownType
    @core.UnsupportedType => UnsupportedType
    @core.KindMismatch => KindMismatch
    @core.TypeMismatch => TypeMismatch
    @core.UnknownField => UnknownField
    @core.UnknownCase => UnknownCase
    @core.IndexOutOfBounds => IndexOutOfBounds
    @core.ProjectionUnavailable => ProjectionUnavailable
    @core.LimitExceeded => LimitExceeded
    _ => InvalidAdapter
  }
}

///|
fn index_child(
  value : @core.Value,
  index : Int32,
) -> Result[@core.Value, @core.ReflectError] {
  match value.kind() {
    @core.Option =>
      if index == 0 && value.as_option() is Ok(Some(child)) {
        return Ok(child)
      }
    @core.Result =>
      if index == 0 {
        match value.as_result() {
          Ok(Ok(child)) | Ok(Err(child)) => return Ok(child)
          Err(error) => return Err(error)
        }
      }
    _ => return value.get_index(index)
  }
  Err(@core.ReflectError::new(@core.IndexOutOfBounds, [@core.Index(index)]))
}

///|
// Enum payload selectors are meaningful only immediately after a matching Case.
fn resolve(
  root : @core.Value,
  path : Array[@core.PathSegment],
  ordinal : Int32?,
) -> Result[@core.Value, WriteError] {
  let mut value = root
  let mut selected = false
  let prefix = []
  for step in path {
    if value.kind() == @core.Enum && selected == (step is @core.Case(_)) {
      return Err(failure(KindMismatch, prefix, ordinal))
    }
    let child = match step {
      @core.Field(id) => value.get_field(id)
      @core.Case(id) => value.get_case(id)
      @core.Index(index) => index_child(value, index)
    }
    match child {
      Err(error) => {
        if error.code() != @core.KindMismatch {
          prefix.push(step)
        }
        return Err(failure(write_code(error.code()), prefix, ordinal))
      }
      Ok(next) => value = next
    }
    selected = step is @core.Case(_)
    prefix.push(step)
  }
  Ok(value)
}

///|
// When an owner reader fails there is no Value to query. Restrict diagnostics
// to paths admitted by metadata, including either public Result payload.
fn declared_path(
  registry : @registry.Registry,
  identity : @core.TypeRef,
  path : Array[@core.PathSegment],
  offset : Int32,
  seen : Map[(Int32, @core.TypeRef), Bool],
) -> Bool {
  if offset == path.length() {
    return true
  }
  // Distinct Result alternatives can point back to the same type graph.
  // The remaining query depends only on the current type and path offset.
  let key = (offset, identity)
  if seen.contains(key) {
    return false
  }
  seen.set(key, true)
  let desc = match registry.lookup(identity) {
    Ok(found) => found
    Err(_) => return false
  }
  match (desc.kind(), path[offset]) {
    (@core.Struct, @core.Field(id)) =>
      match desc.lookup_field(id) {
        Ok(field) =>
          declared_path(registry, field.type_ref(), path, offset + 1, seen)
        Err(_) => false
      }
    (@core.Enum, @core.Case(id)) => {
      let payload = match desc.lookup_case(id) {
        Ok(found) => found.payload()
        Err(_) => return false
      }
      if offset + 1 == path.length() {
        return true
      }
      match path[offset + 1] {
        @core.Field(id) =>
          match payload.lookup_field(id) {
            Ok(field) =>
              declared_path(registry, field.type_ref(), path, offset + 2, seen)
            Err(_) => false
          }
        @core.Index(i) =>
          match payload.items() {
            Ok(items) if i >= 0 && i < items.length() =>
              declared_path(registry, items[i], path, offset + 2, seen)
            _ => false
          }
        _ => false
      }
    }
    (@core.Array, @core.Index(i)) if i >= 0 && i < @access.MAX_CHILDREN_LIMIT =>
      declared_path(registry, identity.args()[0], path, offset + 1, seen)
    (@core.Option, @core.Index(0)) =>
      declared_path(registry, identity.args()[0], path, offset + 1, seen)
    (@core.Result, @core.Index(0)) => {
      let args = identity.args()
      declared_path(registry, args[0], path, offset + 1, seen) ||
      (
        args[0] != args[1] &&
        declared_path(registry, args[1], path, offset + 1, seen)
      )
    }
    _ => false
  }
}

///|
fn owner_error(
  error : @core.ReflectError,
  identity : @core.TypeRef,
  registry : @registry.Registry,
  projection : @core.Value?,
) -> WriteError {
  let path = error.path()
  // A depth error can describe the first step beyond the maximum permitted
  // depth, after 64 pairs of Case and payload segments.
  if path.length() > 130 {
    return failure(InvalidAdapter, [], None)
  }
  let valid = match projection {
    Some(root) => resolve(root, path, None) is Ok(_)
    None => declared_path(registry, identity, path, 0, Map([]))
  }
  if !valid {
    return failure(InvalidAdapter, [], None)
  }
  failure(write_code(error.code()), path, None)
}

///|
fn starts_with(
  path : Array[@core.PathSegment],
  prefix : Array[@core.PathSegment],
) -> Bool {
  if !@preflight.prefix_length_admissible(path.length(), prefix.length()) {
    return false
  }
  for i, step in prefix {
    if path[i] != step {
      return false
    }
  }
  true
}

///|
fn[E] business_failure(
  error : E,
  path : Array[@core.PathSegment],
  root : @core.Value,
  edits : Array[Edit],
  ordinal : Int32?,
) -> MutationFailure[E] {
  if path.length() > 129 {
    return Adapt(failure(InvalidAdapter, [], ordinal))
  }
  if resolve(root, path, ordinal) is Ok(_) {
    return Business(error, path.copy())
  }
  if ordinal is Some(index) {
    for i = 0; i <= index; i = i + 1 {
      let edit = edits[i]
      if starts_with(path, edit.target) {
        let suffix = path[edit.target.length():].to_owned()
        if resolve(edit.value, suffix, ordinal) is Ok(_) {
          return Business(error, path.copy())
        }
      }
    }
  }
  Adapt(failure(InvalidAdapter, [], ordinal))
}
