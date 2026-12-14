///|
/// Immutable progress of the freeze work list, with inclusive limits. Roots and
/// discovered builtins reserve a node before insertion; every outgoing edge
/// occurrence charges once. A node is processed only after its edges resolve.
struct GraphProgress {
  node_limit : Int32
  edge_limit : Int32
  nodes : Int32
  edges : Int32
  processed : Int32
}

///|
/// Create the empty traversal state using validated graph limits. As in
/// GraphLimits, callers must supply at most 10000 nodes and 100000 edges.
pub fn GraphProgress::new(
  node_limit : Int32,
  edge_limit : Int32,
) -> GraphProgress where {
  proof_require: 0 <= node_limit && node_limit <= 10000,
  proof_require: 0 <= edge_limit && edge_limit <= 100000,
  proof_ensure: result => {
    graph_progress_valid(result) &&
    result.node_limit == node_limit &&
    result.edge_limit == edge_limit &&
    result.nodes == 0 &&
    result.edges == 0 &&
    result.processed == 0
  },
} {
  { node_limit, edge_limit, nodes: 0, edges: 0, processed: 0, }
}

///|
/// Reserve exactly one node before a work-list insertion, or return None at
/// the node limit. The old state is immutable and other counts are unchanged.
pub fn GraphProgress::reserve(
  self : GraphProgress,
) -> GraphProgress? where {
  proof_require: graph_progress_valid(self),
  proof_ensure: result => {
    match result {
      None => self.nodes == self.node_limit
      Some(next) =>
        same_graph_limits(self, next) &&
        graph_progress_valid(next) &&
        next.nodes == self.nodes + 1 &&
        next.edges == self.edges &&
        next.processed == self.processed
    }
  },
} {
  let nodes = reserve_node(self.nodes, self.node_limit)
  if nodes < 0 {
    None
  } else {
    Some({
      node_limit: self.node_limit,
      edge_limit: self.edge_limit,
      nodes,
      edges: self.edges,
      processed: self.processed,
    })
  }
}

///|
/// Read the unused edge budget before obtaining a descriptor's references.
/// The count includes repeated occurrences and does not advance the cursor.
pub fn GraphProgress::remaining_edges(
  self : GraphProgress,
) -> Int32 where {
  proof_require: graph_progress_valid(self),
  proof_ensure: result => 0 <= result && result == self.edge_limit - self.edges,
} {
  self.edge_limit - self.edges
}

///|
/// Charge a nonnegative number of edges (at most 100000) from a descriptor.
/// Return None rather than exceeding the edge limit; no state is mutated.
pub fn GraphProgress::charge(
  self : GraphProgress,
  count : Int32,
) -> GraphProgress? where {
  proof_require: graph_progress_valid(self),
  proof_require: 0 <= count && count <= 100000,
  proof_ensure: result => {
    match result {
      None => count > self.edge_limit - self.edges
      Some(next) =>
        same_graph_limits(self, next) &&
        graph_progress_valid(next) &&
        next.nodes == self.nodes &&
        next.edges == self.edges + count &&
        next.processed == self.processed
    }
  },
} {
  let edges = record_edges(self.edges, count, self.edge_limit)
  if edges < 0 {
    None
  } else {
    Some({
      node_limit: self.node_limit,
      edge_limit: self.edge_limit,
      nodes: self.nodes,
      edges,
      processed: self.processed,
    })
  }
}

///|
/// Return the index of the next reserved node, or None when all are processed.
/// The index requires an insertion for every reservation in queue order.
pub fn GraphProgress::pending_index(
  self : GraphProgress,
) -> Int32? where {
  proof_require: graph_progress_valid(self),
  proof_ensure: result => {
    match result {
      None => self.processed == self.nodes
      Some(index) => index == self.processed && 0 <= index && index < self.nodes
    }
  },
} {
  if self.processed == self.nodes {
    None
  } else {
    Some(self.processed)
  }
}

///|
/// Complete one pending node after resolving its edges. No completion can be
/// skipped or repeated: the index advances once, reducing the remaining steps
/// even when the node's edges discover more work. A drained queue is unchanged.
pub fn GraphProgress::complete(
  self : GraphProgress,
) -> GraphProgress where {
  proof_require: graph_progress_valid(self),
  proof_ensure: result => {
    same_graph_limits(self, result) &&
    graph_progress_valid(result) &&
    result.nodes == self.nodes &&
    result.edges == self.edges &&
    (if self.processed == self.nodes {
      result.processed == self.processed
    } else {
      result.processed == self.processed + 1 &&
      self.node_limit - result.processed < self.node_limit - self.processed
    })
  },
} {
  if self.processed == self.nodes {
    self
  } else {
    {
      node_limit: self.node_limit,
      edge_limit: self.edge_limit,
      nodes: self.nodes,
      edges: self.edges,
      processed: self.processed + 1,
    }
  }
}
