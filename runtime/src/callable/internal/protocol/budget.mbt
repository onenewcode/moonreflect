///|
/// Deduct a consumed node count from the remaining invocation budget without
/// overflow or underflow. Negative charges leave the budget unchanged; charges
/// exceeding the remaining budget clamp to zero.
pub fn deduct_remaining(
  remaining : Int32,
  consumed : Int32,
  cap : Int32,
) -> Int32 where {
  proof_require: 0 <= remaining && remaining <= cap && cap <= 100000,
  proof_ensure: result => {
    0 <= result &&
    result <= remaining &&
    result <= cap &&
    (if consumed < 0 {
      result == remaining
    } else if consumed > remaining {
      result == 0
    } else {
      result == remaining - consumed
    })
  },
} {
  if consumed < 0 {
    remaining
  } else if consumed > remaining {
    0
  } else {
    remaining - consumed
  }
}

///|
/// Clamp a remaining node budget into `0..=cap` for a validated snapshot cap.
pub fn clamp_remaining(
  remaining : Int32,
  cap : Int32,
) -> Int32 where {
  proof_require: 0 <= cap && cap <= 100000,
  proof_ensure: result => {
    0 <= result &&
    result <= cap &&
    (if remaining < 0 {
      result == 0
    } else if remaining > cap {
      result == cap
    } else {
      result == remaining
    })
  },
} {
  if remaining < 0 {
    0
  } else if remaining > cap {
    cap
  } else {
    remaining
  }
}
