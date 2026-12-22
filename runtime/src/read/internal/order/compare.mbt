///|
/// Canonical three-way comparison of two `Int32` values returning `-1`, `0`, or
/// `1`.
pub fn compare_int32(
  a : Int32,
  b : Int32,
) -> Int32 where {
  proof_ensure: result => {
    (result == -1 || result == 0 || result == 1) &&
    (result == 0) == (a == b) &&
    (result == -1) == (a < b) &&
    (result == 1) == (a > b)
  },
} {
  if a < b {
    -1
  } else if a > b {
    1
  } else {
    0
  }
}

///|
/// Reflexivity of `compare_int32`: comparing any value with itself yields `0`.
pub fn compare_int32_reflexive(
  a : Int32,
) -> Bool where {
  proof_ensure: result => result,
} {
  compare_int32(a, a) == 0
}

///|
/// Antisymmetry of `compare_int32`: swapping operands negates the comparison
/// sign.
pub fn compare_int32_antisymmetric(
  a : Int32,
  b : Int32,
) -> Bool where {
  proof_ensure: result => result,
} {
  compare_int32(a, b) == -compare_int32(b, a)
}

///|
/// Lexicographic combinator: return `primary` when non-zero, otherwise
/// `secondary`. Preserves the `{-1, 0, 1}` sign domain.
pub fn compare_step(
  primary : Int32,
  secondary : Int32,
) -> Int32 where {
  proof_require: (primary == -1 || primary == 0 || primary == 1) &&
  (secondary == -1 || secondary == 0 || secondary == 1),
  proof_ensure: result => {
    (result == -1 || result == 0 || result == 1) &&
    (if primary != 0 { result == primary } else { result == secondary })
  },
} {
  if primary != 0 {
    primary
  } else {
    secondary
  }
}

///|
/// Reflexivity of `compare_step`: combining two zero comparisons yields `0`.
pub fn compare_step_reflexive() -> Bool where {
  proof_ensure: result => result,
} {
  compare_step(0, 0) == 0
}

///|
/// Antisymmetry of `compare_step`: negating both inputs negates the combined
/// lexicographic order.
pub fn compare_step_antisymmetric(
  primary : Int32,
  secondary : Int32,
) -> Bool where {
  proof_require: (primary == -1 || primary == 0 || primary == 1) &&
  (secondary == -1 || secondary == 0 || secondary == 1),
  proof_ensure: result => result,
} {
  compare_step(primary, secondary) == -compare_step(-primary, -secondary)
}

///|
/// Compare builtin-tag presence for `compare_ref`: builtins always sort before
/// user-defined types; when both are builtin or both are user-defined, defer to
/// `builtin_order` or `user_order` respectively.
pub fn compare_builtin_presence(
  a_is_builtin : Bool,
  b_is_builtin : Bool,
  builtin_order : Int32,
  user_order : Int32,
) -> Int32 where {
  proof_require: (
    builtin_order == -1 || builtin_order == 0 || builtin_order == 1
  ) &&
  (user_order == -1 || user_order == 0 || user_order == 1),
  proof_ensure: result => {
    (result == -1 || result == 0 || result == 1) &&
    (if a_is_builtin && b_is_builtin {
      result == builtin_order
    } else if a_is_builtin && !b_is_builtin {
      result == -1
    } else if !a_is_builtin && b_is_builtin {
      result == 1
    } else {
      result == user_order
    })
  },
} {
  if a_is_builtin {
    if b_is_builtin {
      builtin_order
    } else {
      -1
    }
  } else if b_is_builtin {
    1
  } else {
    user_order
  }
}

///|
/// Antisymmetry of `compare_builtin_presence`: swapping operands and negating
/// the inner orders negates the result.
pub fn compare_builtin_presence_antisymmetric(
  a_is_builtin : Bool,
  b_is_builtin : Bool,
  builtin_order : Int32,
  user_order : Int32,
) -> Bool where {
  proof_require: (
    builtin_order == -1 || builtin_order == 0 || builtin_order == 1
  ) &&
  (user_order == -1 || user_order == 0 || user_order == 1),
  proof_ensure: result => result,
} {
  compare_builtin_presence(
    a_is_builtin, b_is_builtin, builtin_order, user_order,
  ) ==
  -compare_builtin_presence(
    b_is_builtin,
    a_is_builtin,
    -builtin_order,
    -user_order,
  )
}
