///|
/// Returns whether a finite instance budget admits one more distinct instance.
/// The result is `1` when `count < limit` and `-1` at the inclusive limit.
/// This scalar transition is called by the schema resolver before inserting a
/// new instance; it does not mutate the resolver's map or queue.
pub fn admit_instance(
  count : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= count && count <= limit && limit <= 10000,
  proof_ensure: result => if count < limit { result == 1 } else { result == -1 },
} {
  if count < limit {
    1
  } else {
    -1
  }
}

///|
/// Advances a finite work-list cursor by one item.
/// The resolver calls this only while `cursor < queued`; the inclusive limit
/// prevents an unbounded instantiation loop from being accepted silently.
pub fn advance_instance_cursor(
  cursor : Int32,
  queued : Int32,
) -> Int32 where {
  proof_require: 0 <= cursor && cursor < queued && queued <= 10000,
  proof_ensure: result => {
    result == cursor + 1 && cursor < result && result <= queued
  },
} {
  cursor + 1
}

///|
/// Compares two canonical builtin ranks used by the actual IR comparator.
/// It returns the sign of the ordered relation and is independent of mutable
/// schema storage.
pub fn compare_rank(
  left : Int32,
  right : Int32,
) -> Int32 where {
  proof_require: 0 <= left && left <= 9 && 0 <= right && right <= 9,
  proof_ensure: result => {
    if left < right {
      result == -1
    } else if left > right {
      result == 1
    } else {
      result == 0
    }
  },
} {
  if left < right {
    -1
  } else if left > right {
    1
  } else {
    0
  }
}

///|
/// Advances a deterministic rendering cursor over a finite ordered list.
/// Code generation uses this transition in its actual work-list renderer;
/// emitted text remains a separate filesystem-free pure computation. The
/// bound is the representable Int32 collection length, not a schema policy cap.
pub fn advance_render_cursor(
  cursor : Int32,
  total : Int32,
) -> Int32 where {
  proof_require: 0 <= cursor && cursor < total && total <= 2147483647,
  proof_ensure: result => {
    result == cursor + 1 && cursor < result && result <= total
  },
} {
  cursor + 1
}
