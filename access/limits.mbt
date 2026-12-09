///|
/// Session limits can only tighten the frozen fallback limits of a completed
/// `Value`: depth 64, 100000 logical nodes, 10000 repeated children per node
/// and 1048576 UTF-8 bytes per string.
pub const MAX_DEPTH_LIMIT : Int32 = 64

///|
pub const MAX_NODE_LIMIT : Int32 = 100000

///|
pub const MAX_CHILDREN_LIMIT : Int32 = 10000

///|
pub const MAX_TEXT_LIMIT : Int32 = 1048576

///|
fn limit_error(
  code : @core.ErrorCode,
  path : Array[@core.PathSegment],
) -> @core.ReflectError {
  @core.ReflectError::new(code, path)
}

///|
/// Frozen fallback limits of a completed `Value`; session limits never exceed
/// these bounds.
pub struct SnapshotLimits {
  priv depth : Int32
  priv nodes : Int32
  priv children : Int32
  priv text : Int32
}

///|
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
pub fn SnapshotLimits::default() -> SnapshotLimits {
  {
    depth: MAX_DEPTH_LIMIT,
    nodes: MAX_NODE_LIMIT,
    children: MAX_CHILDREN_LIMIT,
    text: MAX_TEXT_LIMIT,
  }
}

///|
pub fn SnapshotLimits::max_depth(self : SnapshotLimits) -> Int32 {
  self.depth
}

///|
pub fn SnapshotLimits::max_nodes(self : SnapshotLimits) -> Int32 {
  self.nodes
}

///|
pub fn SnapshotLimits::max_children(self : SnapshotLimits) -> Int32 {
  self.children
}

///|
pub fn SnapshotLimits::max_text_bytes(self : SnapshotLimits) -> Int32 {
  self.text
}

///|
/// Controlled session budget handed to adapters. Counters are private and can
/// only move through the methods below, so an adapter cannot rewrite them.
pub struct SnapshotContext {
  priv limits : SnapshotLimits
  priv mut nodes_used : Int32
  priv mut depth : Int32
}

///|
pub fn SnapshotContext::new(limits : SnapshotLimits) -> SnapshotContext {
  { limits, nodes_used: 0, depth: 0, }
}

///|
pub fn SnapshotContext::max_depth(self : SnapshotContext) -> Int32 {
  self.limits.max_depth()
}

///|
pub fn SnapshotContext::max_nodes(self : SnapshotContext) -> Int32 {
  self.limits.max_nodes()
}

///|
pub fn SnapshotContext::max_children(self : SnapshotContext) -> Int32 {
  self.limits.max_children()
}

///|
pub fn SnapshotContext::max_text_bytes(self : SnapshotContext) -> Int32 {
  self.limits.max_text_bytes()
}

///|
pub fn SnapshotContext::nodes_used(self : SnapshotContext) -> Int32 {
  self.nodes_used
}

///|
pub fn SnapshotContext::remaining_nodes(self : SnapshotContext) -> Int32 {
  self.limits.nodes - self.nodes_used
}

///|
pub fn SnapshotContext::depth(self : SnapshotContext) -> Int32 {
  self.depth
}

///|
/// Consume one logical node before the node is created. Reaching the limit is
/// allowed; exceeding it fails with `LimitExceeded` at `path`.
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
  if count > self.limits.nodes - self.nodes_used {
    return Err(limit_error(@core.LimitExceeded, path))
  }
  self.nodes_used = self.nodes_used + count
  Ok(())
}

///|
/// Enter a child node: depth is checked before descending.
pub fn SnapshotContext::enter(
  self : SnapshotContext,
  path : Array[@core.PathSegment],
) -> Result[Unit, @core.ReflectError] {
  if self.depth >= self.limits.depth {
    return Err(limit_error(@core.LimitExceeded, path))
  }
  self.depth = self.depth + 1
  Ok(())
}

///|
pub fn SnapshotContext::leave(self : SnapshotContext) -> Unit {
  if self.depth > 0 {
    self.depth = self.depth - 1
  }
}

///|
/// Check the repeated-child budget of a single node before the collection is
/// copied.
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
/// Check the remaining UTF-8 byte budget before a string node is built. The
/// source string is scanned code point by code point without allocating an
/// encoded buffer.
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
