///|
fn[Atom : Eq] identity_atom_equal(
  left : Atom,
  right : Atom,
) -> Bool where {
  proof_ensure: result => result == (left == right),
} {
  left == right
}

///|
fn ref_label_equal(
  left : RefLabel,
  right : RefLabel,
) -> Bool where {
  proof_ensure: result => result == labels_match(left, right),
} {
  match (left, right) {
    (Builtin(first), Builtin(second)) => identity_atom_equal(first, second)
    (Named(first), Named(second)) =>
      identity_atom_equal(first.namespace_value, second.namespace_value) &&
      identity_atom_equal(first.name_value, second.name_value) &&
      first.version_value == second.version_value
    _ => false
  }
}

///|
fn ordered_edges_equal(
  left : ReadOnlyArray[Int32],
  right : ReadOnlyArray[Int32],
) -> Bool where {
  proof_ensure: result => result == ordered_edges_match(left, right),
} {
  if left.length() != right.length() {
    false
  } else {
    for index = 0; index < left.length(); index = index + 1 {
      if left[index] != right[index] {
        break false
      }
    } nobreak {
      true
    } where {
      proof_invariant: 0 <= index && index <= left.length(),
      proof_invariant: ∀ prior : Int32,
        0 <= prior && prior < index → left[prior] == right[prior],
      proof_yield: result => result == ordered_edges_match(left, right),
    }
  }
}

///|
fn canonical_node_equal(
  left : CanonicalNode,
  right : CanonicalNode,
) -> Bool where {
  proof_ensure: result => result == canonical_nodes_match(left, right),
} {
  ref_label_equal(left.label, right.label) &&
  ordered_edges_equal(left.children, right.children)
}

///|
fn canonical_table_equal(
  left : ReadOnlyArray[CanonicalNode],
  right : ReadOnlyArray[CanonicalNode],
) -> Bool where {
  proof_ensure: result => result == canonical_tables_match(left, right),
} {
  if left.length() != right.length() {
    false
  } else {
    for index = 0; index < left.length(); index = index + 1 {
      if !canonical_node_equal(left[index], right[index]) {
        break false
      }
    } nobreak {
      true
    } where {
      proof_invariant: 0 <= index && index <= left.length(),
      proof_invariant: ∀ prior : Int32,
        0 <= prior && prior < index →
        canonical_nodes_match(left[prior], right[prior]),
      proof_yield: result => result == canonical_tables_match(left, right),
    }
  }
}

///|
fn identity_equal(
  left : TypeRef,
  right : TypeRef,
) -> Bool where {
  proof_ensure: result => result == identities_match(left, right),
} {
  let left_builtin = match left.repr {
    Builtin(_) => true
    Named(_) => false
  }
  let right_builtin = match right.repr {
    Builtin(_) => true
    Named(_) => false
  }
  @summary.label_family_equal(left_builtin, right_builtin) &&
  canonical_table_equal(left.canonical, right.canonical)
}
