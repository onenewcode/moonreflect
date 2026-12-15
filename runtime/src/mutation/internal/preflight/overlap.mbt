///|
/// Check whether a candidate prefix length can match a path of length `path_len`.
/// Returns `true` iff `0 <= prefix_len <= path_len`.
pub fn prefix_length_admissible(
  path_len : Int32,
  prefix_len : Int32,
) -> Bool where {
  proof_require: 0 <= path_len && 0 <= prefix_len,
  proof_ensure: result => result == (prefix_len <= path_len),
} {
  prefix_len <= path_len
}

///|
/// Decide `starts_with` from path/prefix lengths and whether all compared
/// prefix segments matched.
pub fn starts_with_decision(
  path_len : Int32,
  prefix_len : Int32,
  all_segments_match : Bool,
) -> Bool where {
  proof_require: 0 <= path_len && 0 <= prefix_len,
  proof_ensure: result => {
    result == (prefix_len <= path_len && all_segments_match)
  },
} {
  prefix_length_admissible(path_len, prefix_len) && all_segments_match
}

///|
/// Reflexivity of `starts_with_decision`: any path starts with itself when all
/// segments match.
pub fn starts_with_reflexive(
  path_len : Int32,
) -> Bool where {
  proof_require: 0 <= path_len,
  proof_ensure: result => result,
} {
  starts_with_decision(path_len, path_len, true)
}

///|
/// Transitivity of `starts_with_decision`: if `a` starts with `b` and `b`
/// starts with `c` (and the shared prefix segments of `c` match `a`), then `a`
/// starts with `c`.
pub fn starts_with_transitive(
  a_len : Int32,
  b_len : Int32,
  c_len : Int32,
) -> Bool where {
  proof_require: 0 <= c_len && c_len <= b_len && b_len <= a_len,
  proof_ensure: result => result,
} {
  let ab = starts_with_decision(a_len, b_len, true)
  let bc = starts_with_decision(b_len, c_len, true)
  let ac = starts_with_decision(a_len, c_len, true)
  !(ab && bc) || ac
}

///|
/// ADR-0002 symmetric overlap detection between two patch target paths:
/// two paths overlap iff either is a prefix of the other.
pub fn paths_overlap(
  a_starts_with_b : Bool,
  b_starts_with_a : Bool,
) -> Bool where {
  proof_ensure: result => result == (a_starts_with_b || b_starts_with_a),
} {
  a_starts_with_b || b_starts_with_a
}

///|
/// Symmetry of `paths_overlap`: swapping the two paths yields the same overlap
/// decision.
pub fn paths_overlap_symmetric(
  a_starts_with_b : Bool,
  b_starts_with_a : Bool,
) -> Bool where {
  proof_ensure: result => result,
} {
  let ab = paths_overlap(a_starts_with_b, b_starts_with_a)
  let ba = paths_overlap(b_starts_with_a, a_starts_with_b)
  if ab {
    ba
  } else {
    !ba
  }
}
