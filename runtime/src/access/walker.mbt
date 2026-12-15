///|
/// Immutable limits for each walk, independent of snapshot budgets. Depth is
/// measured from root 0 and visits count entered Values, including root and
/// repeated shared subtrees. A Case wrapper is not a visit or a depth level.
pub struct WalkLimits {
  priv max_depth : Int32
  priv max_visits : Int32
}

///|
/// Accept nonnegative inclusive depth and visit bounds; negatives return
/// `LimitExceeded` at []. Zero visits rejects root before any callback. These
/// limits are independent of SnapshotLimits and may exceed its fixed bounds.
pub fn WalkLimits::new(
  max_depth : Int32,
  max_visits : Int32,
) -> Result[WalkLimits, @core.ReflectError] {
  if !@walker.valid_walk_limits(max_depth, max_visits) {
    return Err(access_error(@core.LimitExceeded, []))
  }
  Ok({ max_depth, max_visits, })
}

///|
/// Return a fresh walk configuration allowing depth 64 and 100000 Value visits.
pub fn WalkLimits::default() -> WalkLimits {
  { max_depth: 64, max_visits: 100000, }
}

///|
/// Return the immutable inclusive walk depth limit (root depth 0).
pub fn WalkLimits::max_depth(self : WalkLimits) -> Int32 {
  self.max_depth
}

///|
/// Return the immutable maximum number of entered Values, including root.
pub fn WalkLimits::max_visits(self : WalkLimits) -> Int32 {
  self.max_visits
}

///|
/// Retained enter/leave callbacks for traversing completed immutable Values.
/// Callbacks receive (Value, full TypeRef, copied relative path, root-based depth).
/// They can mutate their own captured state or stop traversal with ReflectError;
/// they receive no business source object. Synchronization of captures is the
/// caller's responsibility, including if callbacks initiate another independent walk.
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
/// Retain both callbacks. Enter precedes children and leave follows them in
/// descriptor/index order. Each callback owns a separate path array, so changing
/// it cannot corrupt traversal. An Err is returned unchanged as VisitorError and
/// immediately stops traversal, including pending leaves. Callback side effects
/// are not rolled back and unbounded user callback work cannot be constrained.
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
/// Walk completion: `Completed` means every enter/leave succeeded;
/// `VisitorError(error)` preserves a consumer callback's error and path;
/// `WalkerError(error)` is the walker's own structural/budget failure at the
/// current relative path. Equality compares both variant and error payload.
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
  let step = @walker.enter_node(
    depth,
    limits.max_depth,
    visits[0],
    limits.max_visits,
  )
  if !step.ok {
    return WalkerError(access_error(@core.LimitExceeded, path))
  }
  visits[0] = step.next_visits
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
/// Depth-first traversal of a completed Value, with a fresh visit counter per
/// call. Enter then children then leave, in public declaration/index order;
/// enum child paths include Case(id), while Some/Ok/Err use Index(0). No source
/// object is retained or accessed. Before enter, depth then visits are checked;
/// excess yields WalkerError(LimitExceeded) at that path. Callback Err yields
/// VisitorError unchanged and stops all subsequent callbacks. No rollback of
/// callback effects occurs. Snapshot/other walk budgets are independent and path
/// arrays are copied per callback; traversal visits every logical occurrence.
///
/// ```mbt check
/// test {
///   let seen : Array[(Int32, Int32, Int32)] = []
///   let visitor = @access.ValueVisitor::new(
///     fn(value, _, path, depth) {
///       seen.push((value.as_int().unwrap(), path.length(), depth))
///       Ok(())
///     },
///     fn(_, _, _, _) { Ok(()) },
///   )
///   assert_true(
///     @access.walk(@core.Value::int(7), visitor, @access.WalkLimits::default()) ==
///     @access.Completed,
///   )
///   assert_eq(seen, [(7, 0, 0)])
/// }
/// ```
pub fn walk(
  value : @core.Value,
  visitor : ValueVisitor,
  limits : WalkLimits,
) -> WalkOutcome {
  walk_node(value, visitor, limits, [], 0, [0])
}
