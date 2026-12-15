///|
/// `Arguments(index, path)` records a domain refusal during conversion, with
/// a zero-based argument position and an owned public path relative to it.
/// `Execute` records a failure returned by the business function. The path
/// is detached from the owner and may be modified by the receiving consumer.
pub(all) enum BusinessOrigin {
  Arguments(Int32, Array[@core.PathSegment])
  Execute
}

///|
/// `Returned(value)` contains the result snapshot, including Unit when
/// appropriate. `BusinessFailure(value, origin)` contains the authorized
/// projection of a typed domain error and where it arose. Both values are
/// recursively isolated from the receiver, arguments and mutable output state.
pub(all) enum CallOutcome {
  Returned(@core.Value)
  BusinessFailure(@core.Value, BusinessOrigin)
}

///|
/// A completed projection. `execution` says whether business code was entered.
/// `outcome` distinguishes success from a domain refusal. A refusal during
/// conversion has a `NotStarted` receipt, every other completion has `Entered`.
pub struct CallReport {
  execution : Execution
  outcome : CallOutcome
}

///|
/// Synchronous execution handle for one frozen registry. Aliases share its
/// reentry guard. Different handles may reference the same live receivers.
struct Invoker {
  registry : CallRegistry
  mut busy : Bool
}

///|
/// Create an idle handle. This retains the registry and its bound receivers.
/// The owner supplies any required synchronization between independent handles.
pub fn Invoker::new(registry : CallRegistry) -> Invoker {
  { registry, busy: false, }
}

///|
priv struct Invocation {
  metadata : @registry.Registry
  inputs : Array[@core.Value]
  cancel : CancelToken
  authorized : () -> Bool
  limits : @access.SnapshotLimits
  mut remaining : Int32
}

///|
fn Invocation::remaining_limits(self : Invocation) -> @access.SnapshotLimits {
  // A successful snapshot consumes at most the remaining budget. All other
  // limits are copied from a validated SnapshotLimits, so this cannot widen one.
  let remaining = @protocol.clamp_remaining(
    self.remaining,
    self.limits.max_nodes(),
  )
  @access.SnapshotLimits::new(
    self.limits.max_depth(),
    remaining,
    self.limits.max_children(),
    self.limits.max_text_bytes(),
  ).unwrap()
}

///|
fn[T] Invocation::project(
  self : Invocation,
  adapter : @access.Adapter[T],
  output : T,
  origin : BusinessOrigin?,
) -> Result[CallReport, CallError] {
  let (is_arg_rejection, index) = match origin {
    Some(Arguments(index, _)) => (true, Some(index))
    _ => (false, None)
  }
  let receipt = execution_from_receipt(
    @protocol.receipt_for_projection(is_arg_rejection),
  )
  match
    @access.snapshot(adapter, output, self.metadata, self.remaining_limits()) {
    Err(error) =>
      Err({
        category: reflect_code(error.code()),
        phase: if origin is None {
          Return
        } else {
          BusinessProjection
        },
        position: index,
        location: public_prefix(
          self.metadata,
          adapter.type_ref(),
          None,
          error.path(),
          max_depth=self.limits.max_depth(),
          limit_failure=error.code() == @core.LimitExceeded,
        ),
        receipt,
      })
    Ok(value) => {
      let outcome = match origin {
        None => Returned(value)
        Some(origin) => BusinessFailure(value, origin)
      }
      Ok({ execution: receipt, outcome, })
    }
  }
}

///|
fn[A, R, E] Callable::run(
  self : Callable[A, R, E],
  call : Invocation,
) -> Result[CallReport, CallError] {
  let args = match (self.codec.decode_all)(call) {
    Err(Framework(error)) => return Err(error)
    Err(Rejected(domain, index, path)) =>
      return call.project(self.business, domain, Some(Arguments(index, path)))
    Ok(args) => args
  }
  if !(call.authorized)() {
    return Err(pre_entry_error(CallableUnavailable, Resolve, None))
  }
  if call.cancel.is_cancelled() {
    return Err(pre_entry_error(Cancelled, Execute, None))
  }
  match (self.execute)(args) {
    Ok(result) => call.project(self.result, result, None)
    Err(domain) => call.project(self.business, domain, Some(Execute))
  }
}

///|
/// Run an explicitly authorized operation at most once. Check the input count
/// limit, permission and existence, busy state, cancellation, then arity, in
/// that order. Copy the argument array, validate and decode each immutable
/// value in order and recheck authorization and cancellation before entry.
/// A pre-entry failure returns `NotStarted`. A business refusal is projected
/// into a report. Failures projecting results or business errors keep their
/// stage and execution receipt. All projections share the remaining node
/// budget after input occurrences are charged. Paths start at the individual
/// argument or projected output. The first failure ends the operation.
///
/// A recursive invocation on this handle fails `CallInProgress` at Resolve.
/// Normal returns and matchable failures release the handle for reuse. Keep
/// policy and source data stable during each conversion. After entry, cancellation
/// cannot suppress a result or undo effects. Callbacks must return normally.
/// There is no timeout, preemption, automatic retry or transactional rollback.
///
/// ```mbt check
/// test {
///   let key = @callable.CallableKey::new("example", "ping", 1).unwrap()
///   let unit = @core.TypeRef::builtin(@core.Unit, []).unwrap()
///   let desc = @callable.CallableDesc::new(key, [], unit, unit, None).unwrap()
///   let encode = @access.Adapter::new(unit, fn(_ : Unit, session) {
///     session.unit()
///   })
///   let operation = @callable.Callable::new(
///     desc,
///     @callable.ArgsCodec::new(),
///     fn(_) { Ok(()) },
///     encode,
///     encode,
///   ).unwrap()
///   let builder = @callable.CallRegistryBuilder::new()
///   builder.add_batch([operation.erase()]).unwrap()
///   let metadata = @registry.RegistryBuilder::new().freeze().unwrap()
///   let (registry, authority) = builder.freeze(metadata).unwrap()
///   let report = @callable.Invoker::new(registry)
///     .invoke(
///       key,
///       authority.grant([key]),
///       [],
///       @callable.CallLimits::default(),
///       @callable.CancelToken::new(),
///     )
///     .unwrap()
///   assert_eq(report.execution, @callable.Entered)
///   guard report.outcome is Returned(value) else { fail("expected Unit") }
///   assert_true(value.as_unit() is Ok(_))
/// }
/// ```
pub fn Invoker::invoke(
  self : Invoker,
  key : CallableKey,
  grant : InvokeGrant,
  args : Array[@core.Value],
  limits : CallLimits,
  cancel : CancelToken,
) -> Result[CallReport, CallError] {
  if !@protocol.fits_argument_limit(args.length(), limits.count) {
    return Err(pre_entry_error(LimitExceeded, Resolve, None))
  }
  let entry = match self.registry.resolve(key, grant) {
    Err(error) => return Err(error)
    Ok(entry) => entry
  }
  let guard_transition = @protocol.try_acquire(self.busy)
  if guard_transition.decision is @protocol.RejectCallInProgress {
    return Err(pre_entry_error(CallInProgress, Resolve, None))
  }
  if cancel.is_cancelled() {
    return Err(pre_entry_error(Cancelled, Resolve, None))
  }
  if args.length() != entry.desc.ordered.length() {
    return Err(pre_entry_error(ArgumentCountMismatch, Arguments, None))
  }
  self.busy = guard_transition.next_busy
  let result = (entry.dispatch)({
    metadata: self.registry.metadata,
    inputs: args.copy(),
    cancel,
    authorized: fn() { self.registry.authorized(key, grant) },
    limits: limits.limits,
    remaining: limits.limits.max_nodes(),
  })
  self.busy = @protocol.release(self.busy)
  result
}
