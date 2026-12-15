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
// At a given offset in a path, each possible identity has either no selected
// case or the payload of the single Case segment just read. Coalescing these
// states prevents shared Result branches from multiplying on recursive graphs.
fn advance_path(
  desc : @core.TypeDesc,
  selected : @core.CasePayload?,
  step : @core.PathSegment,
  child : @core.Value?,
  next : Map[@core.TypeRef, @core.CasePayload?],
) -> Unit {
  match step {
    @core.Case(id) =>
      if selected is None && desc.lookup_case(id) is Ok(branch) {
        next[desc.type_ref()] = Some(branch.payload())
      }
    @core.Field(id) => {
      let field = match selected {
        Some(payload) => payload.lookup_field(id)
        None => desc.lookup_field(id)
      }
      if field is Ok(field) {
        next[field.type_ref()] = None
      }
    }
    @core.Index(index) => {
      if index < 0 || index >= @access.MAX_CHILDREN_LIMIT {
        return
      }
      if selected is Some(payload) {
        if payload.items() is Ok(items) && index < items.length() {
          next[items[index]] = None
        }
        return
      }
      match desc.kind() {
        @core.Array => next[desc.type_ref().args()[0]] = None
        @core.Option if index == 0 => next[desc.type_ref().args()[0]] = None
        @core.Result if index == 0 =>
          for branch in desc.type_ref().args() {
            // An input supplies its real selected branch. A failed output
            // has no completed Value, so follow either declared alternative.
            if child is Some(value) && value.type_ref() != branch {
              continue
            }
            next[branch] = None
          }
        _ => ()
      }
    }
  }
}

///|
// Follow only descriptor-approved segments. Arguments must also match the
// actual immutable value, including case selection and collection length.
fn public_prefix(
  metadata : @registry.Registry,
  root : @core.TypeRef,
  source : @core.Value?,
  requested : Array[@core.PathSegment],
  max_depth~ : Int32 = @access.MAX_DEPTH_LIMIT,
  limit_failure~ : Bool = false,
) -> Array[@core.PathSegment] {
  let path = []
  let mut candidates : Map[@core.TypeRef, @core.CasePayload?] = Map([])
  candidates[root] = None
  let mut actual = source
  let mut depth = 0
  for step in requested {
    if actual is Some(value) {
      actual = match step {
        @core.Case(id) => value.get_case(id).to_option()
        @core.Field(id) => value.get_field(id).to_option()
        @core.Index(index) => indexed_child(value, index)
      }
      if actual is None {
        break
      }
    }
    let next = Map([])
    for identity, selected in candidates {
      if metadata.lookup(identity) is Ok(desc) {
        advance_path(desc, selected, step, actual, next)
      }
    }
    if next.is_empty() {
      break
    }
    if !(step is @core.Case(_)) {
      depth += 1
    }
    if depth > max_depth {
      if limit_failure {
        path.push(step)
      }
      break
    }
    path.push(step)
    candidates = next
  }
  path
}
