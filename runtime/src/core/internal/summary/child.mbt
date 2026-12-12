///|
/// Internal summary result. Rejected means the child would exceed fixed Value
/// depth or node bounds. Accepted carries the new logical node count followed
/// by maximum depth; no source object or mutable state is stored.
#derive(Eq, Debug)
pub(all) enum ChildSummary {
  Rejected
  Accepted(Int32, Int32)
}

///|
/// The exact child validation outcome used by core composite constructors. The
/// identity check is supplied by the caller's real TypeRef equality operation;
/// this package proves the precedence between that check and the cached budget
/// transition without retaining a Value or a mutable container.
#derive(Eq, Debug)
pub(all) enum ChildCheck {
  TypeMismatch
  LimitExceeded
  Accepted(Int32, Int32)
}

///|
/// Fold one immutable child's cached logical node count and depth into a
/// composite summary. Internal callers supply valid Value summaries: counts in
/// 1..100000 and depths in 0..64. Reject child depth 64 or node-budget excess
/// with Rejected; otherwise return the exact sum and maximum child depth plus
/// one. Check remaining capacity before adding, so successful arithmetic fits
/// Int32. No inputs are mutated or retained. This proves summary arithmetic;
/// cached summaries, TypeRefs, public projection and heap separation still need
/// their own implementation correspondence proofs.
pub fn append_child(
  nodes : Int32,
  depth : Int32,
  child_nodes : Int32,
  child_depth : Int32,
) -> ChildSummary where {
  proof_require: 1 <= nodes &&
  nodes <= 100000 &&
  0 <= depth &&
  depth <= 64 &&
  1 <= child_nodes &&
  child_nodes <= 100000 &&
  0 <= child_depth &&
  child_depth <= 64,
  proof_ensure: result => {
    match result {
      Rejected => child_depth == 64 || child_nodes > 100000 - nodes
      Accepted(next_nodes, next_depth) =>
        child_depth < 64 &&
        child_nodes <= 100000 - nodes &&
        next_nodes == nodes + child_nodes &&
        nodes < next_nodes &&
        next_nodes <= 100000 &&
        next_depth ==
        (if depth < child_depth + 1 { child_depth + 1 } else { depth }) &&
        depth <= next_depth &&
        1 <= next_depth &&
        next_depth <= 64
    }
  },
} {
  if child_depth >= 64 || child_nodes > 100000 - nodes {
    Rejected
  } else {
    let next_depth = if depth < child_depth + 1 {
      child_depth + 1
    } else {
      depth
    }
    Accepted(nodes + child_nodes, next_depth)
  }
}

///|
/// Preserve the actual TypeRef mismatch precedence in core's `check_child`
/// before applying the cached child summary transition.
pub fn check_child(
  identity_matches : Bool,
  nodes : Int32,
  depth : Int32,
  child_nodes : Int32,
  child_depth : Int32,
) -> ChildCheck where {
  proof_require: 1 <= nodes &&
  nodes <= 100000 &&
  0 <= depth &&
  depth <= 64 &&
  1 <= child_nodes &&
  child_nodes <= 100000 &&
  0 <= child_depth &&
  child_depth <= 64,
  proof_ensure: result => {
    match result {
      TypeMismatch => !identity_matches
      LimitExceeded =>
        identity_matches && (child_depth == 64 || child_nodes > 100000 - nodes)
      Accepted(next_nodes, next_depth) =>
        identity_matches &&
        child_depth < 64 &&
        child_nodes <= 100000 - nodes &&
        next_nodes == nodes + child_nodes &&
        next_depth ==
        (if depth < child_depth + 1 { child_depth + 1 } else { depth })
    }
  },
} {
  if !identity_matches {
    TypeMismatch
  } else {
    match append_child(nodes, depth, child_nodes, child_depth) {
      Rejected => LimitExceeded
      Accepted(next_nodes, next_depth) => Accepted(next_nodes, next_depth)
    }
  }
}

///|
/// Return the builtin constructor arity from two disjoint classification bits.
/// Core supplies them by matching the actual BuiltinTag; array/map state is not
/// involved in this helper.
pub fn builtin_arity(
  is_unary : Bool,
  is_binary : Bool,
) -> Int32 where {
  proof_require: !(is_unary && is_binary),
  proof_ensure: result => {
    if is_unary {
      result == 1
    } else if is_binary {
      result == 2
    } else {
      result == 0
    }
  },
} {
  if is_unary {
    1
  } else if is_binary {
    2
  } else {
    0
  }
}

///|
/// Compare the label-family discriminants in TypeRef Eq. The caller derives
/// each bit from the actual `RefLabel` constructor before comparing the
/// canonical postorder arrays.
pub fn label_family_equal(
  left_builtin : Bool,
  right_builtin : Bool,
) -> Bool where {
  proof_ensure: result => {
    (result && left_builtin && right_builtin) ||
    (result && !left_builtin && !right_builtin) ||
    (!result && left_builtin && !right_builtin) ||
    (!result && !left_builtin && right_builtin)
  },
} {
  if left_builtin {
    right_builtin
  } else {
    !right_builtin
  }
}

///|
/// Select a Result argument for the actual `Value::ok` and `Value::err`
/// constructors: success uses zero, failure uses one.
pub fn result_slot(
  is_err : Bool,
) -> Int32 where {
  proof_ensure: result => if is_err { result == 1 } else { result == 0 },
} {
  if is_err {
    1
  } else {
    0
  }
}
