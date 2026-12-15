///|
/// Validate inclusive `WalkLimits` bounds: both `max_depth` and `max_visits`
/// must be non-negative.
pub fn valid_walk_limits(
  max_depth : Int32,
  max_visits : Int32,
) -> Bool where {
  proof_ensure: result => result == (0 <= max_depth && 0 <= max_visits),
} {
  0 <= max_depth && 0 <= max_visits
}

///|
/// Outcome of checking depth and visit limits before entering a node during a
/// walk.
#derive(Eq, Debug)
pub(all) struct WalkStepResult {
  ok : Bool
  next_visits : Int32
}

///|
/// Check `depth <= max_depth` and `visits < max_visits` before entering a node.
/// Rejection leaves `visits` unchanged; acceptance increments `visits` by 1
/// without exceeding `max_visits` (and without `Int32` overflow because
/// `visits < max_visits <= Int32::max`).
pub fn enter_node(
  depth : Int32,
  max_depth : Int32,
  visits : Int32,
  max_visits : Int32,
) -> WalkStepResult where {
  proof_require: 0 <= depth &&
  0 <= max_depth &&
  0 <= visits &&
  visits <= max_visits,
  proof_ensure: result => {
    if depth > max_depth || visits >= max_visits {
      !result.ok && result.next_visits == visits
    } else {
      result.ok &&
      result.next_visits == visits + 1 &&
      visits < result.next_visits &&
      result.next_visits <= max_visits
    }
  },
} {
  if depth > max_depth || visits >= max_visits {
    { ok: false, next_visits: visits, }
  } else {
    { ok: true, next_visits: visits + 1, }
  }
}

///|
/// Compute the child depth for a nested node under `0 <= depth <= max_depth`
/// where `max_depth < 2147483647`.
pub fn next_depth(
  depth : Int32,
  max_depth : Int32,
) -> Int32 where {
  proof_require: 0 <= depth && depth <= max_depth && max_depth < 2147483647,
  proof_ensure: result => result == depth + 1 && depth < result,
} {
  depth + 1
}
