///|
/// Validate inclusive `GraphLimits` bounds:
/// `0 <= max_nodes <= 10000` and `0 <= max_edges <= 100000`.
pub fn valid_graph_limits(
  max_nodes : Int32,
  max_edges : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      0 <= max_nodes &&
      max_nodes <= 10000 &&
      0 <= max_edges &&
      max_edges <= 100000
    )
  },
} {
  0 <= max_nodes && max_nodes <= 10000 && 0 <= max_edges && max_edges <= 100000
}
