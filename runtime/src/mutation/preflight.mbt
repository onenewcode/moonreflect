///|
fn[T, E] check_request(
  owner : Rebuilder[T, E],
  grant : WriteGrant[T],
  edits : Array[Edit],
  limits : RebuildLimits,
) -> Result[Array[Edit], WriteError] {
  let mut first_bad_path : Int32? = None
  if edits.length() <= limits.max_edits {
    for i, edit in edits {
      if edit.target.length() > limits.max_path {
        first_bad_path = Some(i)
        break
      }
    }
  }
  match
    @preflight.classify_request_preflight(
      edits.length(),
      limits.max_edits,
      first_bad_path is Some(_),
      physical_equal(owner.seal, grant.seal),
    ) {
    @preflight.GlobalEditLimitExceeded =>
      return Err(failure(LimitExceeded, [], None))
    @preflight.PathLimitExceeded =>
      return Err(failure(LimitExceeded, [], first_bad_path))
    @preflight.GrantUnavailable =>
      return Err(failure(WriteUnavailable, [], None))
    @preflight.EmptyPatch => return Err(failure(InvalidPatch, [], None))
    @preflight.Admit => ()
  }
  let batch = edits.copy()
  for i, edit in batch {
    let path = edit.target
    if !@preflight.valid_patch_target(
        path.length(),
        path.last() is Some(@core.Case(_)),
      ) {
      return Err(failure(InvalidPatch, path, Some(i)))
    }
    let prefix = []
    for step in path {
      prefix.push(step)
      if !(owner.authorize)(prefix.copy(), prefix.length() == path.length()) {
        let code = match step {
          @core.Field(_) => WriteCode::UnknownField
          @core.Case(_) => WriteCode::UnknownCase
          @core.Index(_) => WriteCode::IndexOutOfBounds
        }
        return Err(failure(code, prefix, Some(i)))
      }
    }
    for j = 0; j < i; j = j + 1 {
      let previous = batch[j].target
      if @preflight.paths_overlap(
          starts_with(path, previous),
          starts_with(previous, path),
        ) {
        return Err(failure(InvalidPatch, path, Some(i)))
      }
    }
  }
  Ok(batch)
}

///|
fn authorize_cases(
  edit : Edit,
  authorize : (Array[@core.PathSegment], Bool) -> Bool,
) -> Result[Unit, @core.ReflectError] {
  let visitor = @access.ValueVisitor::new(
    fn(value, _, relative, _) {
      if value.case_id() is Ok(id) {
        let path = edit.path()
        path.append(relative)
        path.push(@core.Case(id))
        if !authorize(path.copy(), false) {
          return Err(@core.ReflectError::new(@core.UnknownCase, path))
        }
      }
      Ok(())
    },
    fn(_, _, _, _) { Ok(()) },
  )
  match @access.walk(edit.value, visitor, @access.WalkLimits::default()) {
    @access.Completed => Ok(())
    @access.VisitorError(error) | @access.WalkerError(error) => Err(error)
  }
}

///|
fn preflight(
  source : @core.Value,
  batch : Array[Edit],
  authorize : (Array[@core.PathSegment], Bool) -> Bool,
  registry : @registry.Registry,
  limits : RebuildLimits,
) -> Result[Unit, WriteError] {
  if limits.max_work == 0 {
    return Err(failure(LimitExceeded, [], None))
  }
  let mut remaining = limits.max_work
  let mut final_nodes = source.node_count()
  for i, edit in batch {
    let current = match resolve(source, edit.target, Some(i)) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if current.kind() != edit.value.kind() {
      return Err(failure(KindMismatch, edit.target, Some(i)))
    }
    if current.type_ref() != edit.value.type_ref() {
      return Err(failure(TypeMismatch, edit.target, Some(i)))
    }
    let mut depth = 0
    for step in edit.target {
      if !(step is @core.Case(_)) {
        depth += 1
      }
    }
    if edit.value.depth() > limits.snapshot.max_depth() - depth ||
      edit.value.node_count() > remaining {
      return Err(failure(LimitExceeded, edit.target, Some(i)))
    }
    remaining -= edit.value.node_count()
    final_nodes += edit.value.node_count() - current.node_count()
    let reader = @access.Adapter::new(current.type_ref(), fn(value, _) {
      Ok(value)
    })
    match @access.snapshot(reader, edit.value, registry, limits.snapshot) {
      Err(error) => {
        let path = edit.path()
        path.append(error.path())
        return Err(failure(write_code(error.code()), path, Some(i)))
      }
      Ok(_) => ()
    }
    match authorize_cases(edit, authorize) {
      Err(error) =>
        return Err(failure(write_code(error.code()), error.path(), Some(i)))
      Ok(_) => ()
    }
  }
  if final_nodes > limits.snapshot.max_nodes() {
    return Err(failure(LimitExceeded, [], None))
  }
  Ok(())
}
