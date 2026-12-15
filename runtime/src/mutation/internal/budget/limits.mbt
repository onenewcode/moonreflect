///|
/// Validate the inclusive mutation-specific bounds:
/// `0 <= max_edits <= 256`, `0 <= max_path <= 128`, `0 <= max_work <= 1000000`.
pub fn valid_rebuild_limits(
  max_edits : Int32,
  max_path : Int32,
  max_work : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      0 <= max_edits &&
      max_edits <= 256 &&
      0 <= max_path &&
      max_path <= 128 &&
      0 <= max_work &&
      max_work <= 1000000
    )
  },
} {
  0 <= max_edits &&
  max_edits <= 256 &&
  0 <= max_path &&
  max_path <= 128 &&
  0 <= max_work &&
  max_work <= 1000000
}

///|
/// Validate all inclusive rebuild and snapshot bounds together:
/// edits <= 256, path <= 128, work_nodes <= 1000000, depth <= 64,
/// nodes <= 100000, children <= 10000, text <= 1048576.
pub fn valid_full_limits(
  max_edits : Int32,
  max_path : Int32,
  max_work : Int32,
  max_depth : Int32,
  max_nodes : Int32,
  max_children : Int32,
  max_text : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      0 <= max_edits &&
      max_edits <= 256 &&
      0 <= max_path &&
      max_path <= 128 &&
      0 <= max_work &&
      max_work <= 1000000 &&
      0 <= max_depth &&
      max_depth <= 64 &&
      0 <= max_nodes &&
      max_nodes <= 100000 &&
      0 <= max_children &&
      max_children <= 10000 &&
      0 <= max_text &&
      max_text <= 1048576
    )
  },
} {
  valid_rebuild_limits(max_edits, max_path, max_work) &&
  0 <= max_depth &&
  max_depth <= 64 &&
  0 <= max_nodes &&
  max_nodes <= 100000 &&
  0 <= max_children &&
  max_children <= 10000 &&
  0 <= max_text &&
  max_text <= 1048576
}

///|
/// Validate an edit path length against the fixed inclusive bound `0..128`.
pub fn valid_edit_path_length(
  length : Int32,
) -> Bool where {
  proof_ensure: result => result == (0 <= length && length <= 128),
} {
  0 <= length && length <= 128
}

///|
/// Check a repeated child count against a validated inclusive limit `0..10000`.
pub fn check_children(
  count : Int32,
  max_children : Int32,
) -> Bool where {
  proof_require: 0 <= max_children && max_children <= 10000,
  proof_ensure: result => result == (0 <= count && count <= max_children),
} {
  0 <= count && count <= max_children
}

///|
/// Check a UTF-8 byte length against a validated inclusive limit `0..1048576`.
pub fn check_text(
  byte_len : Int32,
  max_text : Int32,
) -> Bool where {
  proof_require: 0 <= max_text && max_text <= 1048576,
  proof_ensure: result => result == (0 <= byte_len && byte_len <= max_text),
} {
  0 <= byte_len && byte_len <= max_text
}
