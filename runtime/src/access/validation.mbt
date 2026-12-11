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
