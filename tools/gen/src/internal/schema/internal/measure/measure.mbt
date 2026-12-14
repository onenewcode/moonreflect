///|
/// Returns whether the schema resolver may insert one more distinct instance.
/// At the inclusive limit it refuses the item without changing the source count.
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
/// Advances the actual finite schema work-list cursor by one queued instance.
pub fn advance_instance_cursor(
  cursor : Int32,
  queued : Int32,
) -> Int32 where {
  proof_require: 0 <= cursor && cursor < queued && queued <= 10000,
  proof_ensure: result => {
    result == cursor + 1 &&
    cursor < result &&
    result <= queued &&
    0 <= 10000 - result &&
    10000 - result < 10000 - cursor
  },
} {
  cursor + 1
}

///|
/// Advances the parser's one-based type expression depth before descending.
pub fn advance_type_depth(
  depth : Int32,
) -> Int32 where {
  proof_require: 1 <= depth && depth <= 64,
  proof_ensure: result => result == depth + 1 && depth < result && result <= 65,
} {
  depth + 1
}
