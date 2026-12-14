///|
/// A descriptor in discovery order. `slot` is the result of looking up the
/// descriptor's complete identity in the final index. A missing key uses -1.
pub(all) struct Vertex[Key] {
  identity : Key
  slot : Int32
  named : Bool
}

///|
/// One direct reference as encountered during freeze. `owner` and `target`
/// use queue positions. `reference` retains the projected identity so that an
/// in-bounds but incorrect lookup cannot silently resolve a different type.
pub(all) struct Occurrence[Key] {
  owner : Int32
  target : Int32
  reference : Key
}

///|
fn[Key] check_vertices(
  vertices : ReadOnlyArray[Vertex[Key]],
  roots : Int32,
) -> Bool where {
  proof_ensure: result => result → indexed(vertices, roots, vertices.length()),
} {
  for index = 0; index < vertices.length(); index = index + 1 {
    let vertex = vertices[index]
    if vertex.slot != index ||
      (vertex.named && (index < 6 || index >= roots)) ||
      (!vertex.named && index >= 6 && index < roots) {
      break false
    }
  } nobreak {
    true
  } where {
    proof_invariant: 0 <= index && index <= vertices.length(),
    proof_invariant: indexed(vertices, roots, index),
    proof_yield: result => {
      result → indexed(vertices, roots, vertices.length())
    },
  }
}

///|
/// Accept only a drained queue with its charged nodes and edge occurrences.
/// The six scalars precede Named roots up to `named_end` (exclusive), then
/// explicit builtin roots up to `roots` (exclusive). Each later node must be
/// a builtin first discovered by an edge from an earlier node.
/// Each occurrence must resolve to its full identity. An accepted queue is
/// contained in every set that includes the roots and follows these edges.
pub fn[Key : Eq] GraphProgress::verify_closure(
  self : GraphProgress,
  vertices : ReadOnlyArray[Vertex[Key]],
  named_end : Int32,
  roots : Int32,
  edges : ReadOnlyArray[Occurrence[Key]],
) -> Bool where {
  proof_ensure: result => {
    result → certified_graph(self, vertices, named_end, roots, edges)
  },
} {
  if self.nodes != vertices.length() ||
    self.processed != self.nodes ||
    self.edges != edges.length() ||
    self.nodes > self.node_limit ||
    self.node_limit > 10000 ||
    self.edges > self.edge_limit ||
    self.edge_limit > 100000 ||
    named_end < 6 ||
    roots < named_end ||
    roots > vertices.length() ||
    !check_vertices(vertices, named_end) {
    false
  } else {
    for offset = 0, seen = roots; offset < edges.length(); {
      let edge = edges[offset]
      if edge.owner < 0 ||
        edge.owner >= seen ||
        edge.target < 0 ||
        edge.target > seen ||
        edge.target >= vertices.length() ||
        vertices[edge.target].identity != edge.reference {
        break false
      }
      let next = if edge.target == seen { seen + 1 } else { seen }
      continue offset + 1, next
    } nobreak {
      seen == vertices.length()
    } where {
      proof_invariant: 0 <= offset && offset <= edges.length(),
      proof_invariant: roots <= seen && seen <= vertices.length(),
      proof_invariant: resolved(vertices, edges, offset),
      proof_invariant: discovered(edges, roots, seen, offset),
      proof_invariant: required_prefix(edges, roots, seen, vertices.length()),
      proof_yield: result => {
        result → certified_graph(self, vertices, named_end, roots, edges)
      },
    }
  }
}
