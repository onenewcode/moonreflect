///|
fn[Atom : Compare] compare_atom(
  left : Atom,
  right : Atom,
) -> Int32 where {
  proof_ensure: result => (result < 0) == (left < right),
  proof_ensure: result => (result == 0) == (left == right),
  proof_ensure: result => (result > 0) == (left > right),
} {
  left.compare(right)
}

///|
fn compare_named_key(
  left_ns : String,
  left_name : String,
  left_version : Int32,
  right_ns : String,
  right_name : String,
  right_version : Int32,
) -> Int32 where {
  proof_ensure: result => {
    orders_named_key(
      left_ns, left_name, left_version, right_ns, right_name, right_version, result,
    )
  },
} {
  let namespace_order = compare_atom(left_ns, right_ns)
  if namespace_order != 0 {
    namespace_order
  } else {
    let name_order = compare_atom(left_name, right_name)
    if name_order != 0 {
      name_order
    } else if left_version < right_version {
      -1
    } else if left_version > right_version {
      1
    } else {
      0
    }
  }
}

///|
/// Orders declarations by namespace, name, then numeric schema version.
/// Reads identity fields without retaining inputs or changing their members.
pub fn compare_declarations(
  left : DeclarationExpr,
  right : DeclarationExpr,
) -> Int32 where {
  proof_ensure: result => {
    orders_named_key(
      left.ns,
      left.name,
      left.schema_version,
      right.ns,
      right.name,
      right.schema_version,
      result,
    )
  },
} {
  compare_named_key(
    left.ns,
    left.name,
    left.schema_version,
    right.ns,
    right.name,
    right.schema_version,
  )
}

///|
fn[Item : Eq] next_root(
  sorted : ReadOnlyArray[Item],
  first : Int32,
) -> Int32 where {
  proof_require: 0 <= first && first < sorted.length(),
  proof_ensure: result => first_distinct(sorted, first, result),
} {
  for index = first + 1; index < sorted.length(); index = index + 1 {
    if sorted[index] != sorted[first] {
      break index
    }
  } nobreak {
    sorted.length()
  } where {
    proof_invariant: first < index && index <= sorted.length(),
    proof_invariant: ∀ prior : Int32,
      first <= prior && prior < index → sorted[prior] == sorted[first],
    proof_yield: result => first_distinct(sorted, first, result),
  }
}
