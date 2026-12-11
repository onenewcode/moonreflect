///|
/// Internal summary result. Rejected means the child would exceed fixed Value
/// depth or node bounds. Accepted carries the new logical node count followed
/// by maximum depth; no source object or mutable state is stored.
#derive(Eq, Debug)
pub(all) enum ChildSummary {
  Rejected
  Accepted(Int32, Int32)
}

///|
/// Fold one immutable child's cached logical node count and depth into a
/// composite summary. Internal callers supply valid Value summaries: counts in
/// 1..100000 and depths in 0..64. Reject child depth 64 or node-budget excess
/// with Rejected; otherwise return the exact sum and maximum child depth plus
/// one. Check remaining capacity before adding, so successful arithmetic fits
/// Int32. No inputs are mutated or retained. This proves summary arithmetic;
/// cached summaries, TypeRefs, public projection and heap separation still need
/// their own implementation correspondence proofs.
pub fn append_child(
  nodes : Int32,
  depth : Int32,
  child_nodes : Int32,
  child_depth : Int32,
) -> ChildSummary where {
  proof_require: 1 <= nodes &&
  nodes <= 100000 &&
  0 <= depth &&
  depth <= 64 &&
  1 <= child_nodes &&
  child_nodes <= 100000 &&
  0 <= child_depth &&
  child_depth <= 64,
  proof_ensure: result => {
    match result {
      Rejected => child_depth == 64 || child_nodes > 100000 - nodes
      Accepted(next_nodes, next_depth) =>
        child_depth < 64 &&
        child_nodes <= 100000 - nodes &&
        next_nodes == nodes + child_nodes &&
        nodes < next_nodes &&
        next_nodes <= 100000 &&
        next_depth ==
        (if depth < child_depth + 1 { child_depth + 1 } else { depth }) &&
        depth <= next_depth &&
        1 <= next_depth &&
        next_depth <= 64
    }
  },
} {
  if child_depth >= 64 || child_nodes > 100000 - nodes {
    Rejected
  } else {
    let next_depth = if depth < child_depth + 1 {
      child_depth + 1
    } else {
      depth
    }
    Accepted(nodes + child_nodes, next_depth)
  }
}
