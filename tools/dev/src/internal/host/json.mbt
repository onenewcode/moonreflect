///|
/// Reads a JSON object field, returning null for absent keys or non-object input. Returned containers retain their existing aliases and are read-only to callers.
pub fn get_value(value : @json.Json, key : String) -> @json.Json {
  match value {
    Object(map) => map.get(key).unwrap_or(@json.null)
    _ => @json.null
  }
}

///|
/// Reads a nonnegative Int32 JSON field with integer spelling. Rejects fractions, exponent spelling, negative values, overflow, and non-number input with None.
pub fn get_int(value : @json.Json, key : String) -> Int32? {
  match get_value(value, key) {
    Number(number, repr~) => {
      // Integer spelling is significant for evidence: 0.0 is not an exit code.
      let text = repr.unwrap_or(number.to_string())
      parse_decimal(text[:])
    }
    _ => None
  }
}

///|
/// Checks that a string has exactly size lowercase hexadecimal characters; accepts only digits and a through f.
pub fn hex_digest(value : String, size : Int32) -> Bool {
  if value.length() != size {
    return false
  }
  for ch in value {
    if !(ch >= '0' && ch <= '9') && !(ch >= 'a' && ch <= 'f') {
      return false
    }
  }
  true
}

///|
/// Checks that a nonempty string contains only ASCII decimal digits, without parsing or imposing an integer bound.
pub fn decimal_text(value : String) -> Bool {
  if value == "" {
    return false
  }
  for ch in value {
    if ch < '0' || ch > '9' {
      return false
    }
  }
  true
}

///|
/// Accepts nonempty forward-slash paths with no absolute root, empty, dot, or parent segments.
pub fn safe_relative(path : String) -> Bool {
  if path == "" || path.has_prefix("/") || path.contains("\\") {
    return false
  }
  for part in path.split("/") {
    if part == "" || part == "." || part == ".." {
      return false
    }
  }
  true
}
