///|
/// Compute an inclusive node-budget transition for counters satisfying
/// `0 <= used <= limit <= 100000`. Any negative charge or excess returns `-1`;
/// otherwise return the new counter. No state is retained or mutated. The
/// subtraction is checked before addition, whose successful result fits Int32.
/// This internal kernel does not establish its caller's mutable invariant.
pub fn charge(
  used : Int32,
  count : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= used && used <= limit && limit <= 100000,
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
/// Enter one child under `0 <= depth <= limit <= 64`. Return `-1` when already
/// at the inclusive depth bound, otherwise return depth plus one. The caller
/// mutates its counter only after success and checks before recursion.
pub fn enter(
  depth : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: 0 <= depth && depth <= limit && limit <= 64,
  proof_ensure: result => {
    if depth == limit {
      result == -1
    } else {
      result == depth + 1 && 0 < result && result <= limit
    }
  },
} {
  if depth >= limit {
    -1
  } else {
    depth + 1
  }
}

///|
/// Leave one child under `0 <= depth <= 64`. Return zero at the root and
/// otherwise depth minus one. This pure transition never refunds node charges.
pub fn leave(
  depth : Int32,
) -> Int32 where {
  proof_require: 0 <= depth && depth <= 64,
  proof_ensure: result => {
    result == (if depth == 0 { 0 } else { depth - 1 }) &&
    0 <= result &&
    result <= depth
  },
} {
  if depth > 0 {
    depth - 1
  } else {
    0
  }
}
