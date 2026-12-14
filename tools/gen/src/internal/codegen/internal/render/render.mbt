///|
/// Advances the renderer's finite identity-reference work-list cursor.
/// The caller invokes this transition only when `cursor < total`.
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
