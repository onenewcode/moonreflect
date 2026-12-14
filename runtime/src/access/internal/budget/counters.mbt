///|
/// One private store for the node and depth counters. Copies of the handle
/// share the store. Only this package can update it; the bounds never change.
pub struct Counters {
  priv state : FixedArray[Int32]
  priv node_limit : Int32
  priv depth_limit : Int32
}

///|
/// Allocate independent counters at zero. The caller supplies inclusive node
/// and depth limits already validated against the fixed snapshot bounds.
pub fn Counters::new(
  node_limit : Int32,
  depth_limit : Int32,
) -> Counters where {
  proof_require: 0 <= node_limit && node_limit <= 100000,
  proof_require: 0 <= depth_limit && depth_limit <= 64,
  proof_ensure: result => {
    valid_counters(result) &&
    result.node_limit == node_limit &&
    result.depth_limit == depth_limit &&
    result.state[0] == 0 &&
    result.state[1] == 0
  },
} {
  { state: [0, 0], node_limit, depth_limit, }
}

///|
/// Observe the logical nodes already charged, without modifying either counter.
pub fn Counters::nodes(
  self : Counters,
) -> Int32 where {
  proof_require: valid_counters(self),
  proof_ensure: result => result == self.state[0],
} {
  self.state[0]
}

///|
/// Observe the current root-relative depth without modifying either counter.
pub fn Counters::depth(
  self : Counters,
) -> Int32 where {
  proof_require: valid_counters(self),
  proof_ensure: result => result == self.state[1],
} {
  self.state[1]
}

///|
/// Observe the remaining inclusive node capacity. This subtraction uses the
/// same bounded counter that receives every successful charge.
pub fn Counters::remaining(
  self : Counters,
) -> Int32 where {
  proof_require: valid_counters(self),
  proof_ensure: result => {
    result == self.node_limit - self.state[0] &&
    0 <= result &&
    result <= self.node_limit
  },
} {
  self.node_limit - self.state[0]
}

///|
fn store_charge(
  self : Counters,
  count : Int32,
  nodes : Int32,
  depth : Int32,
) -> Bool where {
  proof_require: valid_counters(self),
  proof_require: self.state[0] == nodes && self.state[1] == depth,
  proof_ensure: result => {
    valid_counters(self) &&
    self.state[1] == depth &&
    (if count < 0 || count > self.node_limit - nodes {
      !result && self.state[0] == nodes
    } else {
      result && self.state[0] == nodes + count
    })
  },
} {
  let next = charge(nodes, count, self.node_limit)
  if next < 0 {
    false
  } else {
    self.state[0] = next
    true
  }
}

///|
/// Apply a signed charge to the shared store. Reject negative charges and
/// charges exceeding remaining capacity without changing either counter.
/// A successful charge does not change depth and reaches the limit exactly.
pub fn Counters::take(
  self : Counters,
  count : Int32,
  nodes : Int32,
  depth : Int32,
) -> Bool where {
  proof_require: valid_counters(self),
  proof_require: self.state[0] == nodes && self.state[1] == depth,
  proof_ensure: result => {
    valid_counters(self) &&
    self.state[1] == depth &&
    (if count < 0 || count > self.node_limit - nodes {
      !result && self.state[0] == nodes
    } else {
      result && self.state[0] == nodes + count
    })
  },
} {
  store_charge(self, count, nodes, depth)
}

///|
fn store_enter(
  self : Counters,
  nodes : Int32,
  depth : Int32,
) -> Bool where {
  proof_require: valid_counters(self),
  proof_require: self.state[0] == nodes && self.state[1] == depth,
  proof_ensure: result => {
    valid_counters(self) &&
    self.state[0] == nodes &&
    (if depth == self.depth_limit {
      !result && self.state[1] == depth
    } else {
      result && self.state[1] == depth + 1
    })
  },
} {
  let next = enter(depth, self.depth_limit)
  if next < 0 {
    false
  } else {
    self.state[1] = next
    true
  }
}

///|
/// Enter one depth level without charging a node. At the inclusive limit both
/// counters remain unchanged and the operation reports failure.
pub fn Counters::enter(
  self : Counters,
  nodes : Int32,
  depth : Int32,
) -> Bool where {
  proof_require: valid_counters(self),
  proof_require: self.state[0] == nodes && self.state[1] == depth,
  proof_ensure: result => {
    valid_counters(self) &&
    self.state[0] == nodes &&
    (if depth == self.depth_limit {
      !result && self.state[1] == depth
    } else {
      result && self.state[1] == depth + 1
    })
  },
} {
  store_enter(self, nodes, depth)
}

///|
fn store_leave(
  self : Counters,
  nodes : Int32,
  depth : Int32,
) -> Unit where {
  proof_require: valid_counters(self),
  proof_require: self.state[0] == nodes && self.state[1] == depth,
  proof_ensure: valid_counters(self) &&
  self.state[0] == nodes &&
  self.state[1] == (if depth == 0 { 0 } else { depth - 1 }),
} {
  self.state[1] = leave(depth)
}

///|
/// Decrement positive depth and leave zero depth and all node charges intact.
pub fn Counters::leave(
  self : Counters,
  nodes : Int32,
  depth : Int32,
) -> Unit where {
  proof_require: valid_counters(self),
  proof_require: self.state[0] == nodes && self.state[1] == depth,
  proof_ensure: valid_counters(self) &&
  self.state[0] == nodes &&
  self.state[1] == (if depth == 0 { 0 } else { depth - 1 }),
} {
  store_leave(self, nodes, depth)
}
