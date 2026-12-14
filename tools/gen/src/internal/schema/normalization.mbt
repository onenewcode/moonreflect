///|
#derive(Eq)
priv struct ReferenceOrder {
  value : TypeRef
}

///|
impl Compare for ReferenceOrder with fn compare(self, other) {
  compare_type_refs(self.value, other.value)
}

///|
fn[Key : Compare] check_order(
  keys : ReadOnlyArray[Key],
  order : ReadOnlyArray[Int32],
  positions : ReadOnlyArray[Int32],
) -> Bool where {
  proof_ensure: result => result → canonical_order(keys, order, positions),
} {
  if positions.length() != keys.length() || order.length() > keys.length() {
    false
  } else {
    let ordered = for index = 0; index < order.length(); index = index + 1 {
      let source = order[index]
      if source < 0 ||
        source >= keys.length() ||
        (index > 0 && keys[order[index - 1]] >= keys[source]) {
        break false
      }
    } nobreak {
      true
    } where {
      proof_invariant: 0 <= index && index <= order.length(),
      proof_invariant: increasing_sources(keys, order, index),
      proof_yield: result => {
        result → increasing_sources(keys, order, order.length())
      },
    }
    if !ordered {
      false
    } else {
      for index = 0; index < keys.length(); index = index + 1 {
        let position = positions[index]
        if position < 0 ||
          position >= order.length() ||
          keys[order[position]] != keys[index] {
          break false
        }
      } nobreak {
        true
      } where {
        proof_invariant: 0 <= index && index <= keys.length(),
        proof_invariant: covered_sources(keys, order, positions, index),
        proof_yield: result => {
          result → canonical_order(keys, order, positions)
        },
      }
    }
  }
}

///|
fn[Key : Compare] canonical_indices(
  keys : ReadOnlyArray[Key],
) -> ReadOnlyArray[Int32] {
  let permutation = Array::makei(keys.length(), fn(index) { index })
  permutation.sort_by(fn(left, right) { keys[left].compare(keys[right]) })
  let sorted = ReadOnlyArray::from_array(
    permutation.map(fn(index) { keys[index] })[:],
  )
  let order : Array[Int32] = []
  let positions = Array::make(keys.length(), 0)
  let mut first = 0
  while first < sorted.length() {
    let after = next_root(sorted, first)
    for offset in first..<after {
      positions[permutation[offset]] = order.length()
    }
    order.push(permutation[first])
    first = after
  }
  let indices = ReadOnlyArray::from_array(order[:])
  guard check_order(keys, indices, ReadOnlyArray::from_array(positions[:])) else {
    abort("invalid canonical ordering")
  }
  indices
}

///|
fn[Item] original_item(
  source : ReadOnlyArray[Item],
  index : Int32,
) -> Item where {
  proof_require: 0 <= index && index < source.length(),
  proof_ensure: result => same_item(result, source[index]),
} {
  source[index]
}

///|
fn reference_order(
  value : TypeRef,
) -> ReferenceOrder where {
  proof_ensure: result => same_item(result.value, value),
} {
  { value, }
}

///|
fn declaration_order(
  value : DeclarationExpr,
) -> (String, String, Int32) where {
  proof_ensure: result => {
    match result {
      (ns, name, version) =>
        same_item(ns, value.ns) &&
        same_item(name, value.name) &&
        version == value.schema_version
    }
  },
} {
  (value.ns, value.name, value.schema_version)
}

///|
fn distinct_roots(roots : ReadOnlyArray[TypeRef]) -> ReadOnlyArray[TypeRef] {
  let keys = roots.map(reference_order)
  canonical_indices(keys).map(fn(index) { original_item(roots, index) })
}

///|
/// Returns one original declaration per key, in namespace, name and numeric
/// version order. Preserves parameters and source members in declaration order.
/// The result shares only immutable declaration data with the resolved input.
pub fn ordered_declarations(
  schema : ResolvedSchema,
) -> ReadOnlyArray[DeclarationExpr] {
  let keys = schema.declarations.map(declaration_order)
  canonical_indices(keys).map(fn(index) {
    original_item(schema.declarations, index)
  })
}

///|
fn sorted_instances(schema : ResolvedSchema) -> ReadOnlyArray[Instance] {
  let keys = schema.instances.map(fn(instance) {
    reference_order(instance.type_ref)
  })
  canonical_indices(keys).map(fn(index) {
    original_item(schema.instances, index)
  })
}
