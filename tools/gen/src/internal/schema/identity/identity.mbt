///|
/// Closed resolver key. `form` selects a builtin `tag` or a named `ns`, `name`
/// and `schema_version`. Equality and hashing include all fields and the ordered
/// read-only `args` recursively. The key conveys no authorization to cast.
#derive(Eq, Hash)
pub struct TypeRef {
  form : String
  tag : String
  ns : String
  name : String
  schema_version : Int32
  args : ReadOnlyArray[TypeRef]
}

///|
/// Closes a validated builtin tag over its ordered arguments. Copies the argument
/// array and shares immutable children. Validation and arity checks belong to the parser.
pub fn builtin(tag : String, args : Array[TypeRef]) -> TypeRef {
  {
    form: "builtin",
    tag,
    ns: "",
    name: "",
    schema_version: 0,
    args: ReadOnlyArray::from_array(args[:]),
  }
}

///|
/// Closes a resolved declaration's namespace, name and version over its ordered
/// arguments. Copies the argument array and shares immutable children. The resolver
/// checks that the declaration exists and that its arity matches before calling.
pub fn named(
  ns : String,
  name : String,
  schema_version : Int32,
  args : Array[TypeRef],
) -> TypeRef {
  {
    form: "named",
    tag: "",
    ns,
    name,
    schema_version,
    args: ReadOnlyArray::from_array(args[:]),
  }
}

///|
priv enum DepthFuel {
  Stop
  Next(DepthFuel)
}

///|
fn depth_fuel(
  count : Int32,
) -> DepthFuel where {
  proof_require: 0 <= count && count <= 64,
  proof_decrease: count,
  proof_ensure: result => exact_limit(result, count),
} {
  if count <= 0 {
    Stop
  } else {
    Next(depth_fuel(count - 1))
  }
}

///|
/// Returns whether every path from this identity to a leaf has at most 64
/// argument edges. A leaf has depth zero. Traverses arguments in order without
/// mutation and stops at the first excess.
pub fn is_within_depth_limit(
  value : TypeRef,
) -> Bool where {
  proof_ensure: result => {
    ∃ budget : DepthFuel,
      exact_limit(budget, 64) && result == within_depth(value, budget)
  },
} {
  fits_depth(value, depth_fuel(64))
}

///|
fn fits_depth(
  value : TypeRef,
  fuel : DepthFuel,
) -> Bool where {
  proof_decrease: fuel,
  proof_ensure: result => result == within_depth(value, fuel),
} {
  match fuel {
    Stop => value.args.length() == 0
    Next(rest) =>
      for index = 0; index < value.args.length(); index = index + 1 {
        if !fits_depth(value.args[index], rest) {
          break false
        }
      } nobreak {
        true
      } where {
        proof_invariant: 0 <= index && index <= value.args.length(),
        proof_invariant: ∀ seen : Int32,
          seen < 0 || seen >= index || within_depth(value.args[seen], rest),
        proof_yield: result => result == within_depth(value, fuel),
      }
  }
}
