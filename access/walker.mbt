///|
pub struct WalkLimits {
  priv max_depth : Int32
  priv max_visits : Int32
}

///|
pub fn WalkLimits::new(
  max_depth : Int32,
  max_visits : Int32,
) -> Result[WalkLimits, @core.ReflectError] {
  if max_depth < 0 || max_visits < 0 {
    return Err(access_error(@core.LimitExceeded, []))
  }
  Ok({ max_depth, max_visits, })
}

///|
pub fn WalkLimits::default() -> WalkLimits {
  { max_depth: 64, max_visits: 100000, }
}

///|
pub fn WalkLimits::max_depth(self : WalkLimits) -> Int32 {
  self.max_depth
}

///|
pub fn WalkLimits::max_visits(self : WalkLimits) -> Int32 {
  self.max_visits
}

///|
pub struct ValueVisitor {
  priv enter : (@core.Value, @core.TypeRef, Array[@core.PathSegment], Int32) -> Result[
    Unit,
    @core.ReflectError,
  ]
  priv leave : (@core.Value, @core.TypeRef, Array[@core.PathSegment], Int32) -> Result[
    Unit,
    @core.ReflectError,
  ]
}

///|
pub fn ValueVisitor::new(
  enter : (@core.Value, @core.TypeRef, Array[@core.PathSegment], Int32) -> Result[
    Unit,
    @core.ReflectError,
  ],
  leave : (@core.Value, @core.TypeRef, Array[@core.PathSegment], Int32) -> Result[
    Unit,
    @core.ReflectError,
  ],
) -> ValueVisitor {
  { enter, leave, }
}

///|
#derive(Eq)
pub(all) enum WalkOutcome {
  Completed
  VisitorError(@core.ReflectError)
  WalkerError(@core.ReflectError)
}

///|
fn walk_children(
  value : @core.Value,
  visitor : ValueVisitor,
  limits : WalkLimits,
  path : Array[@core.PathSegment],
  depth : Int32,
  visits : Array[Int32],
) -> WalkOutcome {
  match value.kind() {
    @core.Scalar => Completed
    @core.Struct =>
      match value.fields() {
        Ok(fields) => {
          for (id, child) in fields {
            match
              walk_node(
                child,
                visitor,
                limits,
                path_with(path, @core.PathSegment::Field(id)),
                depth + 1,
                visits,
              ) {
              Completed => ()
              outcome => return outcome
            }
          }
          Completed
        }
        Err(error) => return WalkerError(prefix_error(error, path))
      }
    @core.Enum => {
      let case_id = match value.case_id() {
        Ok(id) => id
        Err(error) => return WalkerError(prefix_error(error, path))
      }
      match value.fields() {
        Ok(fields) => {
          for (id, child) in fields {
            match
              walk_node(
                child,
                visitor,
                limits,
                path_with(
                  path_with(path, @core.PathSegment::Case(case_id)),
                  @core.PathSegment::Field(id),
                ),
                depth + 1,
                visits,
              ) {
              Completed => ()
              outcome => return outcome
            }
          }
          Completed
        }
        Err(_) =>
          match value.items() {
            Ok(items) => {
              for i, child in items {
                match
                  walk_node(
                    child,
                    visitor,
                    limits,
                    path_with(
                      path_with(path, @core.PathSegment::Case(case_id)),
                      @core.PathSegment::Index(i),
                    ),
                    depth + 1,
                    visits,
                  ) {
                  Completed => ()
                  outcome => return outcome
                }
              }
              Completed
            }
            Err(_) => Completed
          }
      }
    }
    @core.Array =>
      match value.items() {
        Ok(items) => {
          for i, child in items {
            match
              walk_node(
                child,
                visitor,
                limits,
                path_with(path, @core.PathSegment::Index(i)),
                depth + 1,
                visits,
              ) {
              Completed => ()
              outcome => return outcome
            }
          }
          Completed
        }
        Err(error) => return WalkerError(prefix_error(error, path))
      }
    @core.Option =>
      match value.as_option() {
        Ok(None) => Completed
        Ok(Some(child)) => {
          match
            walk_node(
              child,
              visitor,
              limits,
              path_with(path, @core.PathSegment::Index(0)),
              depth + 1,
              visits,
            ) {
            Completed => ()
            outcome => return outcome
          }
          Completed
        }
        Err(error) => return WalkerError(prefix_error(error, path))
      }
    @core.Result =>
      match value.as_result() {
        Ok(Ok(child)) => {
          match
            walk_node(
              child,
              visitor,
              limits,
              path_with(path, @core.PathSegment::Index(0)),
              depth + 1,
              visits,
            ) {
            Completed => ()
            outcome => return outcome
          }
          Completed
        }
        Ok(Err(child)) => {
          match
            walk_node(
              child,
              visitor,
              limits,
              path_with(path, @core.PathSegment::Index(0)),
              depth + 1,
              visits,
            ) {
            Completed => ()
            outcome => return outcome
          }
          Completed
        }
        Err(error) => return WalkerError(prefix_error(error, path))
      }
  }
}

///|
fn walk_node(
  value : @core.Value,
  visitor : ValueVisitor,
  limits : WalkLimits,
  path : Array[@core.PathSegment],
  depth : Int32,
  visits : Array[Int32],
) -> WalkOutcome {
  if depth > limits.max_depth {
    return WalkerError(access_error(@core.LimitExceeded, path))
  }
  if visits[0] >= limits.max_visits {
    return WalkerError(access_error(@core.LimitExceeded, path))
  }
  visits[0] = visits[0] + 1
  let type_ref = value.type_ref()
  match (visitor.enter)(value, type_ref, path.copy(), depth) {
    Err(error) => return VisitorError(error)
    Ok(_) => ()
  }
  match walk_children(value, visitor, limits, path, depth, visits) {
    Completed => ()
    outcome => return outcome
  }
  match (visitor.leave)(value, type_ref, path.copy(), depth) {
    Err(error) => VisitorError(error)
    Ok(_) => Completed
  }
}

///|
pub fn walk(
  value : @core.Value,
  visitor : ValueVisitor,
  limits : WalkLimits,
) -> WalkOutcome {
  walk_node(value, visitor, limits, [], 0, [0])
}
