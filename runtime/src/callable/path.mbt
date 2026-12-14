///|
fn indexed_child(value : @core.Value, index : Int32) -> @core.Value? {
  match value.kind() {
    @core.Option if index == 0 => value.as_option().unwrap()
    @core.Result if index == 0 =>
      match value.as_result().unwrap() {
        Ok(child) | Err(child) => Some(child)
      }
    _ =>
      match value.get_index(index) {
        Ok(child) => Some(child)
        Err(_) => None
      }
  }
}

///|
/// Follow only descriptor-approved segments. For arguments a second check
/// against the actual immutable value rejects absent cases and out-of-range
/// indices. Failed output adapters may have produced no value to inspect.
fn public_prefix(
  metadata : @registry.Registry,
  root : @core.TypeRef,
  source : @core.Value?,
  requested : Array[@core.PathSegment],
) -> Array[@core.PathSegment] {
  let path = []
  let mut current = root
  let mut actual = source
  let mut selected : @core.CasePayload? = None
  let mut depth = 0
  for step in requested {
    guard metadata.lookup(current) is Ok(desc) else { break }
    match step {
      @core.Case(id) => {
        guard selected is None && desc.lookup_case(id) is Ok(branch) else {
          break
        }
        if actual is Some(value) && value.case_id() != Ok(id) {
          break
        }
        selected = Some(branch.payload())
      }
      @core.Field(id) => {
        let field = match selected {
          Some(payload) => payload.lookup_field(id)
          None => desc.lookup_field(id)
        }
        guard field is Ok(field) else { break }
        if actual is Some(value) {
          guard value.get_field(id) is Ok(child) else { break }
          actual = Some(child)
        }
        current = field.type_ref()
        selected = None
        depth += 1
      }
      @core.Index(index) => {
        if index < 0 || index >= @access.MAX_CHILDREN_LIMIT {
          break
        }
        if actual is Some(value) {
          guard indexed_child(value, index) is Some(child) else { break }
          actual = Some(child)
        }
        match selected {
          Some(payload) => {
            guard payload.items() is Ok(items) && index < items.length() else {
              break
            }
            current = items[index]
          }
          None =>
            match desc.kind() {
              @core.Array => current = current.args()[0]
              @core.Option if index == 0 => current = current.args()[0]
              @core.Result if index == 0 => {
                // Without a completed output, a Result's selected branch is
                // unknown. Its public child index is the last certain step.
                guard actual is Some(child) else {
                  path.push(step)
                  break
                }
                current = child.type_ref()
              }
              _ => break
            }
        }
        selected = None
        depth += 1
      }
    }
    if depth > @access.MAX_DEPTH_LIMIT {
      break
    }
    path.push(step)
  }
  path
}
