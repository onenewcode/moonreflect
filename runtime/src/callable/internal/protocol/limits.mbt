///|
/// Inclusive maximum positional arguments permitted for one callable.
pub const MAX_ARGUMENTS : Int32 = 256

///|
/// Inclusive maximum logical nodes permitted in one invocation budget.
pub const MAX_NODES : Int32 = 100000

///|
/// Inclusive maximum registered entries in a callable registry.
pub const MAX_ENTRIES : Int32 = 10000

///|
/// Inclusive maximum direct signature type references in a callable registry.
pub const MAX_REFERENCES : Int32 = 100000

///|
/// Validate that an argument count limit is within the inclusive `0..=256` cap.
pub fn valid_max_arguments(
  max_arguments : Int32,
) -> Bool where {
  proof_ensure: result => result == (0 <= max_arguments && max_arguments <= 256),
} {
  0 <= max_arguments && max_arguments <= MAX_ARGUMENTS
}

///|
/// Validate that registry entry and reference limits are within inclusive caps.
pub fn valid_registry_limits(
  max_entries : Int32,
  max_references : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      0 <= max_entries &&
      max_entries <= 10000 &&
      0 <= max_references &&
      max_references <= 100000
    )
  },
} {
  0 <= max_entries &&
  max_entries <= MAX_ENTRIES &&
  0 <= max_references &&
  max_references <= MAX_REFERENCES
}

///|
/// Check whether a non-negative input argument count fits the validated cap.
pub fn fits_argument_limit(
  arg_count : Int32,
  max_arguments : Int32,
) -> Bool where {
  proof_require: 0 <= arg_count && 0 <= max_arguments && max_arguments <= 256,
  proof_ensure: result => result == (arg_count <= max_arguments),
} {
  arg_count <= max_arguments
}
