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
