///|
/// Inclusive maximum snapshot Value depth, 64, with root at depth 0. Case and
/// payload wrappers do not add a Value level. Session limits can only tighten it.
pub const MAX_DEPTH_LIMIT : Int32 = 64

///|
/// Inclusive maximum logical nodes per snapshot, 100000, counting root and every
/// occurrence of a shared subtree. This counts logical Values, not allocations.
pub const MAX_NODE_LIMIT : Int32 = 100000

///|
/// Inclusive maximum repeated children at one node, 10000: Array elements,
/// struct/named fields or tuple items. It is separate from the total node budget.
pub const MAX_CHILDREN_LIMIT : Int32 = 10000

///|
/// Inclusive per-string UTF-8 budget, 1048576 bytes. A lone UTF-16 surrogate
/// costs replacement width 3 while the original language string is retained.
pub const MAX_TEXT_LIMIT : Int32 = 1048576

///|
fn limit_error(
  code : @core.ErrorCode,
  path : Array[@core.PathSegment],
) -> @core.ReflectError {
  @core.ReflectError::new(code, path)
}

///|
/// Immutable snapshot limits with private fields. Depth, logical node count,
/// repeated children per node and UTF-8 bytes per string are independent inclusive
/// bounds, never exceeding the MAX_* constants. Root depth is 0 and root counts
/// as one node; Case wrappers count as neither a node nor a level.
pub struct SnapshotLimits {
  priv depth : Int32
  priv nodes : Int32
  priv children : Int32
  priv text : Int32
}

///|
/// Set per-snapshot bounds in 0..MAX_DEPTH_LIMIT, 0..MAX_NODE_LIMIT,
/// 0..MAX_CHILDREN_LIMIT and 0..MAX_TEXT_LIMIT. Reject negative values or relaxed
/// bounds with `LimitExceeded` at []. Zero nodes prevents even the root; zero
/// children/text still permits empty collections/strings. No state is mutated.
pub fn SnapshotLimits::new(
  max_depth : Int32,
  max_nodes : Int32,
  max_children : Int32,
  max_text_bytes : Int32,
) -> Result[SnapshotLimits, @core.ReflectError] {
  if max_depth < 0 ||
    max_depth > MAX_DEPTH_LIMIT ||
    max_nodes < 0 ||
    max_nodes > MAX_NODE_LIMIT ||
    max_children < 0 ||
    max_children > MAX_CHILDREN_LIMIT ||
    max_text_bytes < 0 ||
    max_text_bytes > MAX_TEXT_LIMIT {
    return Err(limit_error(@core.LimitExceeded, []))
  }
  Ok({
    depth: max_depth,
    nodes: max_nodes,
    children: max_children,
    text: max_text_bytes,
  })
}

///|
/// Return the inclusive fixed maximums: depth 64, nodes 100000, children 10000,
/// and 1048576 UTF-8 bytes per string. Each snapshot starts fresh counters.
pub fn SnapshotLimits::default() -> SnapshotLimits {
  {
    depth: MAX_DEPTH_LIMIT,
    nodes: MAX_NODE_LIMIT,
    children: MAX_CHILDREN_LIMIT,
    text: MAX_TEXT_LIMIT,
  }
}

///|
/// Return the immutable maximum depth, with the snapshot root at 0.
pub fn SnapshotLimits::max_depth(self : SnapshotLimits) -> Int32 {
  self.depth
}

///|
/// Return the immutable total logical-node limit, including the root.
pub fn SnapshotLimits::max_nodes(self : SnapshotLimits) -> Int32 {
  self.nodes
}

///|
/// Return the immutable limit on repeated children of any one node.
pub fn SnapshotLimits::max_children(self : SnapshotLimits) -> Int32 {
  self.children
}

///|
/// Return the immutable per-string budget in UTF-8 bytes, not code units.
pub fn SnapshotLimits::max_text_bytes(self : SnapshotLimits) -> Int32 {
  self.text
}

///|
/// Public low-level mutable budget counters with private representation. Aliases
/// share counters; this context neither builds Values nor validates a registry.
/// Balance successful enter/leave calls and charge nodes explicitly. Each failing
/// primitive leaves its own counters unchanged; earlier successful charges remain.
/// Independent contexts do not share budgets. Use SnapshotSession inside typed
/// adapters; this low-level API is not itself a snapshot or isolation guarantee.
pub struct SnapshotContext {
  priv limits : SnapshotLimits
  priv counters : @budget.Counters
}

///|
/// Start independent counters at root depth 0 and zero used nodes under `limits`.
/// Creating a context does not reserve the root; call `take_node` before building.
pub fn SnapshotContext::new(limits : SnapshotLimits) -> SnapshotContext {
  { limits, counters: @budget.Counters::new(limits.nodes, limits.depth), }
}

///|
/// Return the configured inclusive depth bound without changing counters.
pub fn SnapshotContext::max_depth(self : SnapshotContext) -> Int32 {
  self.limits.max_depth()
}

///|
/// Return the configured total node bound without changing counters.
pub fn SnapshotContext::max_nodes(self : SnapshotContext) -> Int32 {
  self.limits.max_nodes()
}

///|
/// Return the configured repeated-child bound per node.
pub fn SnapshotContext::max_children(self : SnapshotContext) -> Int32 {
  self.limits.max_children()
}

///|
/// Return the configured per-string UTF-8 byte bound.
pub fn SnapshotContext::max_text_bytes(self : SnapshotContext) -> Int32 {
  self.limits.max_text_bytes()
}

///|
/// Return the number of nodes successfully charged so far across context aliases.
pub fn SnapshotContext::nodes_used(self : SnapshotContext) -> Int32 {
  self.counters.nodes()
}

///|
/// Return max_nodes minus nodes_used. Failed charges do not reduce this remainder.
pub fn SnapshotContext::remaining_nodes(self : SnapshotContext) -> Int32 {
  self.counters.remaining()
}

///|
/// Return the current manually balanced depth, initially 0. Node charges do not
/// change depth and leave does not refund charged nodes.
pub fn SnapshotContext::depth(self : SnapshotContext) -> Int32 {
  self.counters.depth()
}

///|
/// Consume one logical node before the node is created. Reaching the limit is
/// allowed; exceeding it fails with `LimitExceeded` at a copy of caller-supplied
/// `path` without changing counters. A successful charge is not refundable.
pub fn SnapshotContext::take_node(
  self : SnapshotContext,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  self.take_nodes(1, path)
}

///|
fn SnapshotContext::take_nodes(
  self : SnapshotContext,
  count : Int32,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  if self.counters.take(count, self.counters.nodes(), self.counters.depth()) {
    Ok(())
  } else {
    Err(limit_error(@core.LimitExceeded, path))
  }
}

///|
/// Increment depth before entering a child, without charging a node. If the next
/// level exceeds max_depth, return `LimitExceeded` at a copy of `path` and leave
/// depth unchanged. Pair each successful enter with leave; caller supplies the
/// path relative to its workflow root and must not mutate source during sampling.
pub fn SnapshotContext::enter(
  self : SnapshotContext,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  if self.counters.enter(self.counters.nodes(), self.counters.depth()) {
    Ok(())
  } else {
    Err(limit_error(@core.LimitExceeded, path))
  }
}

///|
/// Leave one successfully entered child, decreasing positive depth by one.
/// At root depth 0 this is a no-op; it never refunds node charges.
pub fn SnapshotContext::leave(self : SnapshotContext) -> Unit {
  self.counters.leave(self.counters.nodes(), self.counters.depth())
}

///|
/// Check a nonnegative collection length before copying or appending its children.
/// `count > max_children` returns `LimitExceeded` at a copy of `path`; equality
/// succeeds. This stateless check neither charges nodes nor validates `count`
/// as a collection length; callers must supply a nonnegative count.
pub fn SnapshotContext::check_children(
  self : SnapshotContext,
  count : Int32,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  if count > self.limits.children {
    return Err(limit_error(@core.LimitExceeded, path))
  }
  Ok(())
}

///|
/// Check the per-string (not cumulative) UTF-8 byte bound before building a node.
/// Scan code points without an encoded buffer; lone UTF-16 surrogates cost 3.
/// Excess returns `LimitExceeded` at a copy of `path`. Empty/exact-boundary text
/// succeeds. No string or path alias is retained and counters are unchanged.
pub fn SnapshotContext::check_text(
  self : SnapshotContext,
  value : String,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  let mut remaining = self.limits.text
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
    if width > remaining {
      return Err(limit_error(@core.LimitExceeded, path))
    }
    remaining = remaining - width
  }
  Ok(())
}
