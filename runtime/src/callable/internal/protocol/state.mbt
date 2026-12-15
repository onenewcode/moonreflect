///|
/// Proved mirror of the monotone business-execution receipt.
pub(all) enum ReceiptState {
  NotStarted
  Entered
}

///|
/// Advance the execution receipt on business-function entry. Once `Entered`,
/// the receipt never reverts to `NotStarted`.
pub fn enter_business(
  current : ReceiptState,
) -> ReceiptState where {
  proof_ensure: result => is_entered(result),
} {
  match current {
    NotStarted => Entered
    Entered => Entered
  }
}

///|
/// Check the monotonicity relation `NotStarted -> Entered` (never `Entered -> NotStarted`).
pub fn receipt_is_monotone(
  before : ReceiptState,
  after : ReceiptState,
) -> Bool where {
  proof_ensure: result => {
    result == (is_not_started(before) || is_entered(after))
  },
} {
  match (before, after) {
    (NotStarted, _) => true
    (Entered, Entered) => true
    (Entered, NotStarted) => false
  }
}

///|
/// Pre-entry errors always report `NotStarted`.
pub fn receipt_for_pre_entry_error() -> ReceiptState where {
  proof_ensure: result => is_not_started(result),
} {
  NotStarted
}

///|
/// Post-entry errors always report `Entered`.
pub fn receipt_for_post_entry_error() -> ReceiptState where {
  proof_ensure: result => is_entered(result),
} {
  Entered
}

///|
/// Projection receipt: argument rejections occur before business entry
/// (`NotStarted`), while return and post-entry business rejections occur after
/// entry (`Entered`).
pub fn receipt_for_projection(
  is_argument_rejection : Bool,
) -> ReceiptState where {
  proof_ensure: result => {
    if is_argument_rejection {
      is_not_started(result)
    } else {
      is_entered(result)
    }
  },
} {
  if is_argument_rejection {
    NotStarted
  } else {
    Entered
  }
}

///|
/// Decision returned by the reentrancy busy-flag guard.
pub(all) enum GuardDecision {
  Acquired
  RejectCallInProgress
}

///|
/// Next busy-flag state and guard decision for an invocation entry attempt.
pub(all) struct GuardTransition {
  next_busy : Bool
  decision : GuardDecision
}

///|
/// Attempt to acquire the reentrancy guard. An idle handle transitions to busy
/// and is acquired; an already-busy handle remains busy and rejects with
/// `RejectCallInProgress`.
pub fn try_acquire(
  busy : Bool,
) -> GuardTransition where {
  proof_ensure: result => {
    if busy {
      result.next_busy == true && is_call_in_progress(result.decision)
    } else {
      result.next_busy == true && is_acquired(result.decision)
    }
  },
} {
  if busy {
    { next_busy: true, decision: RejectCallInProgress, }
  } else {
    { next_busy: true, decision: Acquired, }
  }
}

///|
/// Release an acquired reentrancy guard back to idle.
pub fn release(
  busy : Bool,
) -> Bool where {
  proof_require: busy == true,
  proof_ensure: result => result == false,
} {
  let _ = busy
  false
}
