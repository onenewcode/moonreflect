///|
/// Pure registration commit gate used by the runtime builder immediately before
/// it publishes a staged batch. `-2` means Frozen; `-1` means a node or edge
/// budget failure. The inputs are counts maintained by the caller; this kernel
/// does not retain or mutate registry state.
pub fn commit_add(
  frozen : Bool,
  nodes : Int32,
  edges : Int32,
  added_nodes : Int32,
  added_edges : Int32,
  node_limit : Int32,
  edge_limit : Int32,
) -> Int32 where {
  proof_require: 0 <= nodes &&
  nodes <= node_limit &&
  0 <= edges &&
  edges <= edge_limit &&
  0 <= added_nodes &&
  added_nodes <= 10000 &&
  0 <= added_edges &&
  added_edges <= 100000 &&
  0 <= node_limit &&
  node_limit <= 10000 &&
  0 <= edge_limit &&
  edge_limit <= 100000,
  proof_ensure: result => {
    if frozen {
      result == -2
    } else if added_nodes > node_limit - nodes ||
      added_edges > edge_limit - edges {
      result == -1
    } else {
      result == edges + added_edges &&
      nodes + added_nodes <= node_limit &&
      edges <= result &&
      result <= edge_limit
    }
  },
} {
  if frozen {
    -2
  } else if added_nodes > node_limit - nodes || added_edges > edge_limit - edges {
    -1
  } else {
    edges + added_edges
  }
}

///|
/// Record the direct references extracted from one descriptor. The runtime
/// calls this before adding any reference-derived nodes, so an excess edge
/// count leaves the work-list state unchanged.
pub fn record_edges(
  edges : Int32,
  added : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= edges &&
  edges <= limit &&
  0 <= added &&
  added <= 100000 &&
  0 <= limit &&
  limit <= 100000,
  proof_ensure: result => {
    if added > limit - edges {
      result == -1
    } else {
      result == edges + added && edges <= result && result <= limit
    }
  },
} {
  if added > limit - edges {
    -1
  } else {
    edges + added
  }
}

///|
/// Reserve one graph node for the actual freeze work list. A result of `-1`
/// means the caller must reject before inserting a descriptor or queue item.
pub fn reserve_node(
  nodes : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= nodes && nodes <= limit && 0 <= limit && limit <= 10000,
  proof_ensure: result => {
    if nodes == limit {
      result == -1
    } else {
      result == nodes + 1 && nodes < result && result <= limit
    }
  },
} {
  if nodes >= limit {
    -1
  } else {
    nodes + 1
  }
}

///|
/// Classify a Named edge using the same precedence as registry freeze: an
/// arity mismatch for a known declaration is `-2`, an absent closed identity is
/// `-1`, and an indexed identity is `0`. The booleans are observations made by
/// the actual declaration and index maps; no alternate graph is modeled here.
pub fn resolve_named(
  has_declaration : Bool,
  arity_matches : Bool,
  indexed : Bool,
) -> Int32 where {
  proof_ensure: result => {
    if has_declaration && !arity_matches {
      result == -2
    } else if !indexed {
      result == -1
    } else {
      result == 0
    }
  },
} {
  if has_declaration && !arity_matches {
    -2
  } else if !indexed {
    -1
  } else {
    0
  }
}

///|
/// Complete the Open-to-Frozen transition after the actual graph traversal has
/// succeeded. A failed graph or an already frozen builder leaves the caller's
/// state Open or Frozen respectively; the runtime performs no mutation until
/// this result is accepted.
pub fn freeze_commit(
  frozen : Bool,
  graph_ok : Bool,
) -> Bool where {
  proof_ensure: result => result == (!frozen && graph_ok),
} {
  !frozen && graph_ok
}
