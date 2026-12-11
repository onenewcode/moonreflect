///|
/// Opaque immutable inclusive graph budgets: at most 10000 descriptor nodes and
/// 100000 reference edges. Six builtin scalars always count as nodes at freeze.
/// Edges count each direct TypeRef argument and each public field/tuple/named
/// payload type occurrence; repeated edges count again. Case wrappers add none.
struct GraphLimits {
  nodes : Int32
  edges : Int32
}

///|
/// Accept node/edge bounds in 0..10000 and 0..100000 respectively. Outside these
/// ranges return `LimitExceeded` at []. Zero is valid configuration, although
/// freeze needs at least six nodes even for an empty builder.
pub fn GraphLimits::new(
  max_nodes : Int32,
  max_edges : Int32,
) -> Result[GraphLimits, @core.ReflectError] {
  if max_nodes < 0 || max_nodes > 10000 || max_edges < 0 || max_edges > 100000 {
    return Err(error(@core.LimitExceeded))
  }
  Ok({ nodes: max_nodes, edges: max_edges, })
}
