///|
/// Framework failure categories. `InvalidCallable` covers identity and signature
/// errors, `CallableConflict` a repeated key, `RegistryFrozen` a closed builder,
/// `UnknownType` missing metadata and `CallableUnavailable` absent or unauthorized
/// operations. `ArgumentCountMismatch` counts positions, `KindMismatch` rejects
/// an unexpected value shape and `TypeMismatch` rejects a schema or receiver.
/// `UnknownField`, `UnknownCase` and `IndexOutOfBounds` report invalid member
/// selection. `ProjectionUnavailable` hides an unexposed value, `UnsupportedType`
/// reports missing owner support and `InvalidAdapter` an inconsistent callback.
/// `LimitExceeded` covers inclusive resource limits. `CallInProgress` rejects
/// reentry and `Cancelled` records cancellation before business execution.
/// Equality compares categories and Debug renders their diagnostic names.
#derive(Eq, Debug)
pub(all) enum CallCode {
  InvalidCallable
  CallableConflict
  RegistryFrozen
  UnknownType
  CallableUnavailable
  ArgumentCountMismatch
  KindMismatch
  TypeMismatch
  UnknownField
  UnknownCase
  IndexOutOfBounds
  ProjectionUnavailable
  UnsupportedType
  InvalidAdapter
  LimitExceeded
  CallInProgress
  Cancelled
}

///|
/// `Registration` covers setup, `Resolve` lookup and starting an invocation,
/// `Arguments` positional conversion, `Receiver` instance binding and `Execute`
/// final pre-entry checks. `Return` projects success and `BusinessProjection`
/// projects a rejection from argument conversion or execution. Equality compares
/// phases and Debug gives their diagnostic names.
#derive(Eq, Debug)
pub(all) enum CallStage {
  Registration
  Resolve
  Arguments
  Receiver
  Execute
  Return
  BusinessProjection
}

///|
/// `NotStarted` means the business function was never entered. `Entered` means
/// it ran once and may already have changed external state, even on error.
/// Equality and Debug distinguish these two receipts.
#derive(Eq, Debug)
pub(all) enum Execution {
  NotStarted
  Entered
}

///|
/// A framework failure with a redacted value-relative path. The receipt covers
/// the business function only. Debug contains the same five diagnostic fields
/// as the accessors. Source arguments and receiver references are excluded.
#derive(Debug)
struct CallError {
  category : CallCode
  phase : CallStage
  position : Int32?
  location : Array[@core.PathSegment]
  receipt : Execution
}

///|
fn execution_from_receipt(receipt : @protocol.ReceiptState) -> Execution {
  match receipt {
    @protocol.NotStarted => NotStarted
    @protocol.Entered => Entered
  }
}

///|
fn registration_error(code : CallCode, index : Int32?) -> CallError {
  {
    category: code,
    phase: Registration,
    position: index,
    location: [],
    receipt: execution_from_receipt(@protocol.receipt_for_pre_entry_error()),
  }
}

///|
/// Return the matchable reason for this failure.
pub fn CallError::code(self : CallError) -> CallCode {
  self.category
}

///|
/// Return the phase in which this failure was observed.
pub fn CallError::stage(self : CallError) -> CallStage {
  self.phase
}

///|
/// Return the zero-based signature or argument position when applicable,
/// including a failure to project a rejection raised by that argument.
pub fn CallError::argument_index(self : CallError) -> Int32? {
  self.position
}

///|
/// Return a fresh array relative to the individual argument or output root.
/// Argument paths must also exist in the input. For a failed projection, keep
/// the longest prefix permitted by frozen metadata, including either public
/// Result branch and the first rejected descent on a depth limit failure.
/// Setup, resolution and receiver errors have an empty path.
pub fn CallError::path(self : CallError) -> Array[@core.PathSegment] {
  self.location.copy()
}

///|
/// Return the business entry receipt. After `Entered`, retrying can repeat
/// side effects. The library performs no automatic rollback or retry.
pub fn CallError::execution(self : CallError) -> Execution {
  self.receipt
}

///|
fn pre_entry_error(
  code : CallCode,
  stage : CallStage,
  position : Int32?,
) -> CallError {
  {
    category: code,
    phase: stage,
    position,
    location: [],
    receipt: execution_from_receipt(@protocol.receipt_for_pre_entry_error()),
  }
}

///|
fn reflect_code(code : @core.ErrorCode) -> CallCode {
  match code {
    @core.UnknownType => UnknownType
    @core.KindMismatch => KindMismatch
    @core.TypeMismatch => TypeMismatch
    @core.UnknownField => UnknownField
    @core.UnknownCase => UnknownCase
    @core.IndexOutOfBounds => IndexOutOfBounds
    @core.ProjectionUnavailable => ProjectionUnavailable
    @core.LimitExceeded => LimitExceeded
    @core.UnsupportedType => UnsupportedType
    _ => InvalidAdapter
  }
}
