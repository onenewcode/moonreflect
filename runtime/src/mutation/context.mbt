///|
priv struct CopyBudget {
  object : @access.SnapshotContext
  work : Ref[Int32]
  mut active : Bool
  mut rejected : @core.ReflectError?
}

///|
/// Scoped position inside one owner copy. Aliases and children share the
/// per-object counters and the transaction's work allowance. The root is
/// already charged. Propagate each failure immediately. A failed budget check
/// invalidates the copy even when a callback ignores it. All positions expire
/// on callback return. Later operations return `UnsupportedType` at [].
struct RebuildContext {
  budget : CopyBudget
  depth : Int32
  hidden : Bool
  path : Array[@core.PathSegment]
}

///|
fn CopyBudget::unavailable(self : CopyBudget) -> @core.ReflectError? {
  if self.active {
    self.rejected
  } else {
    Some(@core.ReflectError::new(@core.UnsupportedType, []))
  }
}

///|
fn[T] CopyBudget::reject(
  self : CopyBudget,
  error : @core.ReflectError,
) -> Result[T, @core.ReflectError] {
  self.rejected = Some(error)
  Err(error)
}

///|
fn CopyBudget::charge(
  self : CopyBudget,
  depth : Int32,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  let next_work = @budget.charge_work(self.work.val, 1, 1000000)
  if depth > self.object.max_depth() || next_work < 0 {
    return self.reject(@core.ReflectError::new(@core.LimitExceeded, path))
  }
  match self.object.take_node(path) {
    Err(error) => self.reject(error)
    Ok(_) => {
      self.work.val = next_work
      Ok(())
    }
  }
}

///|
/// Check a repeated child count before allocating a copy. A negative count
/// or one above max_children fails with `LimitExceeded` at the current public
/// location. No nodes are charged. Expired contexts return `UnsupportedType`.
pub fn RebuildContext::check_children(
  self : RebuildContext,
  count : Int32,
) -> Result[Unit, @core.ReflectError] {
  if self.budget.unavailable() is Some(error) {
    return Err(error)
  }
  if !@budget.check_children(count, self.budget.object.max_children()) {
    return self.budget.reject(
      @core.ReflectError::new(@core.LimitExceeded, self.path),
    )
  }
  Ok(())
}

///|
/// Scan a string before copying. Exceeding the inclusive UTF-8 byte limit
/// (three bytes per lone surrogate) fails with `LimitExceeded` at the current
/// public location. No bytes are retained and no nodes are charged. An expired
/// context yields `UnsupportedType`.
pub fn RebuildContext::check_text(
  self : RebuildContext,
  text : String,
) -> Result[Unit, @core.ReflectError] {
  if self.budget.unavailable() is Some(error) {
    return Err(error)
  }
  match self.budget.object.check_text(text, self.path) {
    Ok(_) => Ok(())
    Err(error) => self.budget.reject(error)
  }
}

///|
fn extended(
  path : Array[@core.PathSegment],
  segment : @core.PathSegment,
) -> Array[@core.PathSegment] {
  let result = path.copy()
  result.push(segment)
  result
}

///|
/// Reserve one child before recursion or allocation. A public Field or Index
/// extends the location. None hides this node and every descendant while still
/// charging all of them. Excess depth, object nodes or shared work returns
/// `LimitExceeded` at that public location. Pass Case to `case` instead.
/// Misplaced Case steps and expired contexts return `UnsupportedType`.
pub fn RebuildContext::descend(
  self : RebuildContext,
  segment : @core.PathSegment?,
) -> Result[RebuildContext, @core.ReflectError] {
  if self.budget.unavailable() is Some(error) {
    return Err(error)
  }
  let path = match segment {
    Some(@core.Case(_)) =>
      return self.budget.reject(
        @core.ReflectError::new(@core.UnsupportedType, self.path),
      )
    Some(step) if !self.hidden => extended(self.path, step)
    _ => self.path
  }
  let depth = @budget.descend(self.depth, self.budget.object.max_depth())
  if depth < 0 {
    return self.budget.reject(
      @core.ReflectError::new(@core.LimitExceeded, path),
    )
  }
  match self.budget.charge(depth, path) {
    Err(error) => Err(error)
    Ok(_) =>
      Ok({
        budget: self.budget,
        depth,
        hidden: self.hidden || segment is None,
        path,
      })
  }
}

///|
/// Mark the selected public enum case for subsequent payload children. This
/// consumes neither a node nor a depth level. Private descendants stay hidden.
/// Consecutive public Case steps or an expired context yield `UnsupportedType`.
pub fn RebuildContext::case(
  self : RebuildContext,
  id : Int32,
) -> Result[RebuildContext, @core.ReflectError] {
  if self.budget.unavailable() is Some(error) {
    return Err(error)
  }
  if self.hidden {
    return Ok(self)
  }
  if self.path.last() is Some(@core.Case(_)) {
    return self.budget.reject(
      @core.ReflectError::new(@core.UnsupportedType, self.path),
    )
  }
  let depth = @budget.case_depth(self.depth, self.budget.object.max_depth())
  Ok({ ..self, depth, path: extended(self.path, @core.Case(id)), })
}
