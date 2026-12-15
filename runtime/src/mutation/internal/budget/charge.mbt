///|
/// Charge a non-negative `cost` against a remaining work budget satisfying
/// `0 <= remaining <= limit <= 1000000`. Return `-1` on negative cost or
/// insufficient remaining budget; otherwise return `remaining - cost`.
pub fn charge_work(
  remaining : Int32,
  cost : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= remaining && remaining <= limit && limit <= 1000000,
  proof_ensure: result => {
    if cost < 0 || cost > remaining {
      result == -1
    } else {
      result == remaining - cost && 0 <= result && result <= remaining
    }
  },
} {
  if cost < 0 || cost > remaining {
    -1
  } else {
    remaining - cost
  }
}

///|
/// Charge a non-negative `count` against a used-counter budget satisfying
/// `0 <= used <= limit <= 1000000`. Subtraction is checked before addition so
/// the successful result never overflows `Int32`. Return `-1` on rejection.
pub fn charge_used(
  used : Int32,
  count : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= used && used <= limit && limit <= 1000000,
  proof_ensure: result => {
    if count < 0 || count > limit - used {
      result == -1
    } else {
      result == used + count && used <= result && result <= limit
    }
  },
} {
  if count < 0 || count > limit - used {
    -1
  } else {
    used + count
  }
}

///|
/// Outcome of an atomic one-node charge for candidate and work counters.
#derive(Eq, Debug)
pub(all) struct CopyChargeResult {
  ok : Bool
  nodes_used : Int32
  work_used : Int32
}

///|
/// Atomic one-node charge for both candidate nodes (`0..100000`) and
/// cumulative work nodes (`0..1000000`). Rejection leaves both counters
/// unchanged; acceptance increments both within their inclusive limits.
pub fn charge_copy_node(
  nodes_used : Int32,
  node_limit : Int32,
  work_used : Int32,
  work_limit : Int32,
) -> CopyChargeResult where {
  proof_require: 0 <= nodes_used &&
  nodes_used <= node_limit &&
  node_limit <= 100000,
  proof_require: 0 <= work_used &&
  work_used <= work_limit &&
  work_limit <= 1000000,
  proof_ensure: result => {
    if nodes_used == node_limit || work_used == work_limit {
      !result.ok &&
      result.nodes_used == nodes_used &&
      result.work_used == work_used
    } else {
      result.ok &&
      result.nodes_used == nodes_used + 1 &&
      result.work_used == work_used + 1 &&
      result.nodes_used <= node_limit &&
      result.work_used <= work_limit
    }
  },
} {
  let next_nodes = charge_used(nodes_used, 1, node_limit)
  let next_work = charge_used(work_used, 1, work_limit)
  if next_nodes < 0 || next_work < 0 {
    { ok: false, nodes_used, work_used, }
  } else {
    { ok: true, nodes_used: next_nodes, work_used: next_work, }
  }
}

///|
/// Enter one child under `0 <= depth <= max_depth <= 64`. Return `-1` when
/// already at the inclusive depth bound; otherwise return `depth + 1`.
pub fn descend(
  depth : Int32,
  max_depth : Int32,
) -> Int32 where {
  proof_require: 0 <= depth && depth <= max_depth && max_depth <= 64,
  proof_ensure: result => {
    if depth == max_depth {
      result == -1
    } else {
      result == depth + 1 && 0 < result && result <= max_depth
    }
  },
} {
  if depth >= max_depth {
    -1
  } else {
    depth + 1
  }
}

///|
/// Preserve depth on a `case` step under `0 <= depth <= max_depth <= 64`.
pub fn case_depth(
  depth : Int32,
  max_depth : Int32,
) -> Int32 where {
  proof_require: 0 <= depth && depth <= max_depth && max_depth <= 64,
  proof_ensure: result => result == depth && 0 <= result && result <= max_depth,
} {
  depth
}
