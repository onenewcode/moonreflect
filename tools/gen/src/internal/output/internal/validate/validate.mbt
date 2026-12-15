///|
/// Returns true iff `code` is an allowed ASCII code point for a manifest-owned
/// filename: `A-Z`, `a-z`, `0-9`, `_`, `.`, or `-`.
/// Formally rejects path separators `/` (47) and `\` (92).
pub fn is_allowed_owned_code_unit(
  code : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      (65 <= code && code <= 90) ||
      (97 <= code && code <= 122) ||
      (48 <= code && code <= 57) ||
      code == 95 ||
      code == 46 ||
      code == 45
    ) &&
    (!result || (code != 47 && code != 92))
  },
} {
  (65 <= code && code <= 90) ||
  (97 <= code && code <= 122) ||
  (48 <= code && code <= 57) ||
  code == 95 ||
  code == 46 ||
  code == 45
}

///|
/// Validates the header preconditions of a manifest-owned filename:
/// rejects empty strings (`len <= 0`), `.`, `..`, and the manifest filename.
pub fn valid_owned_name_header(
  len : Int32,
  is_dot : Bool,
  is_dotdot : Bool,
  is_manifest : Bool,
) -> Bool where {
  proof_ensure: result => {
    result == (len > 0 && !is_dot && !is_dotdot && !is_manifest) &&
    (!result || len > 0) &&
    (!result || !is_dot) &&
    (!result || !is_dotdot) &&
    (!result || !is_manifest)
  },
} {
  len > 0 && !is_dot && !is_dotdot && !is_manifest
}

///|
/// Monotonic per-character transition for owned-name validation.
/// Preserves rejection once false and rejects `/` (47) and `\` (92).
pub fn step_owned_name(
  valid_so_far : Bool,
  code : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      valid_so_far &&
      (
        (65 <= code && code <= 90) ||
        (97 <= code && code <= 122) ||
        (48 <= code && code <= 57) ||
        code == 95 ||
        code == 46 ||
        code == 45
      )
    ) &&
    (!result || (valid_so_far && code != 47 && code != 92))
  },
} {
  valid_so_far && is_allowed_owned_code_unit(code)
}

///|
/// Returns true iff `code` is a lowercase ASCII hexadecimal digit (`0-9`, `a-f`).
/// Formally rejects uppercase ASCII hex digits (`A-F`).
pub fn is_lower_hex_code_unit(
  code : Int32,
) -> Bool where {
  proof_ensure: result => {
    result == ((48 <= code && code <= 57) || (97 <= code && code <= 102)) &&
    (!(65 <= code && code <= 70) || !result)
  },
} {
  (48 <= code && code <= 57) || (97 <= code && code <= 102)
}

///|
/// Returns true iff `len` is the exact SHA-256 hex digest length (64).
pub fn valid_hex_digest_length(
  len : Int32,
) -> Bool where {
  proof_ensure: result => result == (len == 64),
} {
  len == 64
}

///|
/// Monotonic per-character transition for lowercase hex digest validation.
pub fn step_hex_digest(
  valid_so_far : Bool,
  code : Int32,
) -> Bool where {
  proof_ensure: result => {
    result ==
    (
      valid_so_far &&
      ((48 <= code && code <= 57) || (97 <= code && code <= 102))
    ) &&
    (!result || valid_so_far)
  },
} {
  valid_so_far && is_lower_hex_code_unit(code)
}

///|
/// Final decision for lowercase hex digest validation: accepts iff `len == 64`
/// and every character passed `is_lower_hex_code_unit`.
pub fn finish_hex_digest(
  len : Int32,
  all_hex : Bool,
) -> Bool where {
  proof_ensure: result => result == (len == 64 && all_hex),
} {
  valid_hex_digest_length(len) && all_hex
}
