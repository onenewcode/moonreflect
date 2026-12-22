///|
/// A position in one descriptor's ordered groups of reference occurrences.
/// The first group holds generic arguments. Later groups hold fields or tuple
/// items. Repeated references have distinct positions.
pub struct ReferenceCursor {
  group : Int32
  offset : Int32
}

///|
fn[Item] first_occupied(
  groups : ReadOnlyArray[ReadOnlyArray[Item]],
  first : Int32,
) -> ReferenceCursor? where {
  proof_require: 0 <= first && first <= groups.length(),
  proof_ensure: result => first_occupied_group(groups, first, result),
} {
  for index = first; index < groups.length(); index = index + 1 {
    if groups[index].length() > 0 {
      break Some({ group: index, offset: 0, })
    }
  } nobreak {
    None
  } where {
    proof_invariant: first <= index && index <= groups.length(),
    proof_invariant: skipped_groups_empty(groups, first, index),
    proof_yield: result => first_occupied_group(groups, first, result),
  }
}

///|
/// Return the first occurrence, skipping all leading empty groups. An empty
/// descriptor or a sequence of empty groups yields None.
pub fn[Item] first_reference(
  groups : ReadOnlyArray[ReadOnlyArray[Item]],
) -> ReferenceCursor? where {
  proof_ensure: result => first_occupied_group(groups, 0, result),
} {
  first_occupied(groups, 0)
}

///|
/// Advance exactly one occurrence in the same immutable groups that produced
/// this cursor. Skip empty groups and return None after the last occurrence.
pub fn[Item] ReferenceCursor::next(
  self : ReferenceCursor,
  groups : ReadOnlyArray[ReadOnlyArray[Item]],
) -> ReferenceCursor? where {
  proof_require: cursor_in_bounds(groups, self),
  proof_ensure: result => exact_successor(groups, self, result),
} {
  let offset = self.offset + 1
  if offset < groups[self.group].length() {
    Some({ group: self.group, offset, })
  } else {
    first_occupied(groups, self.group + 1)
  }
}
