///|
/// Pure mirror of builtin type tags used for canonical registry ordering.
#derive(Eq, Debug)
pub(all) enum BuiltinTagKind {
  Unit
  Bool
  Int
  Int64
  Double
  String
  Array
  Option
  Result
}

///|
/// Canonical rank of a builtin tag in `0..8`.
pub fn tag_rank(
  tag : BuiltinTagKind,
) -> Int32 where {
  proof_ensure: result => {
    0 <= result &&
    result <= 8 &&
    (match tag {
      Unit => result == 0
      Bool => result == 1
      Int => result == 2
      Int64 => result == 3
      Double => result == 4
      String => result == 5
      Array => result == 6
      Option => result == 7
      Result => result == 8
    })
  },
} {
  match tag {
    Unit => 0
    Bool => 1
    Int => 2
    Int64 => 3
    Double => 4
    String => 5
    Array => 6
    Option => 7
    Result => 8
  }
}

///|
/// Injectivity of `tag_rank`: two builtin tags have equal rank iff they are
/// the same tag.
pub fn tag_rank_injective(
  a : BuiltinTagKind,
  b : BuiltinTagKind,
) -> Bool where {
  proof_ensure: result => result,
} {
  let same_tag = match (a, b) {
    (Unit, Unit)
    | (Bool, Bool)
    | (Int, Int)
    | (Int64, Int64)
    | (Double, Double)
    | (String, String)
    | (Array, Array)
    | (Option, Option)
    | (Result, Result) => true
    _ => false
  }
  let same_rank = tag_rank(a) == tag_rank(b)
  if same_rank {
    same_tag
  } else {
    !same_tag
  }
}
