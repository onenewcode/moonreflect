///|
/// Immutable registry submission state. Open carries the full accepted
/// registration snapshot; Frozen cannot be reopened.
#derive(Eq)
pub(all) enum Transaction[State] {
  Open(State)
  Frozen
}

///|
/// The result of looking up a complete identity in the staged root index.
/// `NewRoot` needs declaration and budget checks. `Repeated` keeps the existing
/// entry without a charge. `Conflicting` rejects the whole pending batch.
pub(all) enum Submission {
  NewRoot
  Repeated
  Conflicting
}

///|
/// Compare an incoming descriptor with the entry already staged for its full
/// identity. Equality must cover the entire descriptor, including its ordered
/// projection. This operation does not insert or replace any entry.
pub fn[Descriptor : Eq] classify_submission(
  previous : Descriptor?,
  incoming : Descriptor,
) -> Submission where {
  proof_ensure: result => {
    match (previous, result) {
      (None, NewRoot) => true
      (Some(accepted), Repeated) => accepted == incoming
      (Some(accepted), Conflicting) => accepted != incoming
      _ => false
    }
  },
} {
  match previous {
    None => NewRoot
    Some(accepted) => if accepted == incoming { Repeated } else { Conflicting }
  }
}

///|
/// Replace an Open snapshot only when staging succeeds. A failed submission
/// supplies None and preserves the whole prior state; Frozen stays Frozen.
/// The equality bound serves the postcondition only. Execution never scans
/// the state to compare a registration with its replacement.
#warnings("-unused_trait_bound")
pub fn[State : Eq] Transaction::publish(
  prior : Transaction[State],
  staged : State?,
) -> Transaction[State] where {
  proof_ensure: result => {
    match (prior, staged, result) {
      (Frozen, _, Frozen) => true
      (Open(old_state), None, Open(next_state)) => next_state == old_state
      (Open(_), Some(staged_state), Open(next_state)) =>
        next_state == staged_state
      _ => false
    }
  },
} {
  match prior {
    Frozen => Frozen
    Open(_) =>
      match staged {
        None => prior
        Some(state) => Open(state)
      }
  }
}

///|
/// Seal an Open snapshot after successful graph closure. Failure leaves the
/// accepted state Open for repair and retry; Frozen remains Frozen.
/// Equality is required only for the proof of the unchanged Open snapshot.
#warnings("-unused_trait_bound")
pub fn[State : Eq] Transaction::seal(
  prior : Transaction[State],
  ready : Bool,
) -> Transaction[State] where {
  proof_ensure: result => {
    match (prior, result) {
      (Open(old_state), Open(next_state)) => !ready && next_state == old_state
      (Open(_), Frozen) => ready
      (Frozen, Frozen) => true
      (Frozen, Open(_)) => false
    }
  },
} {
  let frozen = match prior {
    Frozen => true
    Open(_) => false
  }
  if freeze_commit(frozen, ready) {
    Frozen
  } else {
    prior
  }
}
