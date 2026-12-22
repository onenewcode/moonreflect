///|
/// Return the UTF-8 encoded byte width (`1..4`) of a Unicode scalar value code
/// point.
pub fn utf8_char_width(
  code : Int32,
) -> Int32 where {
  proof_ensure: result => {
    1 <= result &&
    result <= 4 &&
    (if code <= 0x7f {
      result == 1
    } else if code <= 0x7ff {
      result == 2
    } else if code <= 0xffff {
      result == 3
    } else {
      result == 4
    })
  },
} {
  if code <= 0x7f {
    1
  } else if code <= 0x7ff {
    2
  } else if code <= 0xffff {
    3
  } else {
    4
  }
}

///|
/// Accumulate the UTF-8 byte width of `code` onto `current` under a bounded
/// non-negative limit `0 <= current <= max_bytes <= 1048576`.
/// Returns `-1` when adding the character would exceed `max_bytes`; otherwise
/// returns `current + utf8_char_width(code)` without `Int32` overflow.
pub fn accumulate_utf8_bytes(
  current : Int32,
  code : Int32,
  max_bytes : Int32,
) -> Int32 where {
  proof_require: 0 <= current && current <= max_bytes && max_bytes <= 1048576,
  proof_ensure: result => {
    if code <= 0x7f {
      if current > max_bytes - 1 {
        result == -1
      } else {
        result == current + 1 &&
        0 < result &&
        current < result &&
        result <= max_bytes
      }
    } else if code <= 0x7ff {
      if current > max_bytes - 2 {
        result == -1
      } else {
        result == current + 2 &&
        0 < result &&
        current < result &&
        result <= max_bytes
      }
    } else if code <= 0xffff {
      if current > max_bytes - 3 {
        result == -1
      } else {
        result == current + 3 &&
        0 < result &&
        current < result &&
        result <= max_bytes
      }
    } else if current > max_bytes - 4 {
      result == -1
    } else {
      result == current + 4 &&
      0 < result &&
      current < result &&
      result <= max_bytes
    }
  },
} {
  let width = utf8_char_width(code)
  if current > max_bytes - width {
    -1
  } else {
    current + width
  }
}
