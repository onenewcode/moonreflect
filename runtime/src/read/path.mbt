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
