///|
priv enum Visit[Key] {
  Reference(Int32, Int32, Key)
  Drained(Int32)
}

///|
priv enum Admission {
  Reuse(Int32)
  Append(Int32)
  Exhausted
}

///|
fn instance_action(
  count : Int32,
  existing : Int32?,
) -> Admission where {
  proof_require: 0 <= count && count <= 10000,
  proof_ensure: result => {
    match result {
      Reuse(slot) =>
        match existing {
          Some(prior) => prior == slot
          None => false
        }
      Append(slot) =>
        (match existing {
          None => true
          Some(_) => false
        }) &&
        slot == count &&
        count < 10000 &&
        0 <= 10000 - (count + 1) &&
        10000 - (count + 1) < 10000 - count
      Exhausted =>
        (match existing {
          None => true
          Some(_) => false
        }) &&
        count == 10000
    }
  },
} {
  match existing {
    Some(slot) => Reuse(slot)
    None =>
      if @measure.admit_instance(count, 10000) < 0 {
        Exhausted
      } else {
        Append(count)
      }
  }
}

///|
fn[Key : Eq] check_visit(
  keys : ReadOnlyArray[Key],
  visit : Visit[Key],
) -> Bool where {
  proof_ensure: result => result == visit_resolved(keys, visit),
} {
  match visit {
    Drained(owner) => -1 <= owner && owner < keys.length()
    Reference(owner, target, key) =>
      -1 <= owner &&
      owner < keys.length() &&
      0 <= target &&
      target < keys.length() &&
      keys[target] == key
  }
}

///|
fn[Key : Eq] check_references(
  keys : ReadOnlyArray[Key],
  trace : ReadOnlyArray[Visit[Key]],
) -> Bool where {
  proof_ensure: result => result == visits_resolved(keys, trace, trace.length()),
} {
  for offset = 0; offset < trace.length(); offset = offset + 1 {
    if !check_visit(keys, trace[offset]) {
      break false
    }
  } nobreak {
    true
  } where {
    proof_invariant: 0 <= offset && offset <= trace.length(),
    proof_invariant: visits_resolved(keys, trace, offset),
    proof_yield: result => {
      result == visits_resolved(keys, trace, trace.length())
    },
  }
}

///|
fn[Key : Eq] closed_worklist(
  keys : ReadOnlyArray[Key],
  trace : ReadOnlyArray[Visit[Key]],
) -> Bool where {
  proof_ensure: result => result → instance_closure(keys, trace),
} {
  if keys.length() > 10000 || !check_references(keys, trace) {
    false
  } else {
    for offset = 0, owner = -1, seen = 0; offset < trace.length(); {
      if owner >= seen {
        break false
      }
      match trace[offset] {
        Drained(slot) => {
          if slot != owner {
            break false
          }
          continue offset + 1, owner + 1, seen
        }
        Reference(source, target, _) => {
          if source != owner ||
            target < 0 ||
            target > seen ||
            target >= keys.length() {
            break false
          }
          let next = if target == seen {
            proof_assert ∀ selected : ReadOnlyArray[Bool],
              selected.length() == keys.length() &&
              closed_selection(trace, selected) →
              owner == -1 || selected[owner]
            proof_assert ∀ selected : ReadOnlyArray[Bool],
              selected.length() == keys.length() &&
              closed_selection(trace, selected) →
              selected[seen]
            seen + 1
          } else {
            seen
          }
          continue offset + 1, owner, next
        }
      }
    } nobreak {
      owner == seen && seen == keys.length()
    } where {
      proof_invariant: 0 <= offset && offset <= trace.length(),
      proof_invariant: -1 <= owner && owner <= seen,
      proof_invariant: 0 <= seen && seen <= keys.length(),
      proof_invariant: generated_prefix(trace, keys.length(), seen),
      proof_invariant: drained_prefix(trace, offset, owner),
      proof_yield: result => result → instance_closure(keys, trace),
    }
  }
}
