///|
/// Failure reported by an owner's pure argument decoder. `Adapt(error)` reports
/// a structural or unsupported conversion. `Reject(error, path)` preserves the
/// typed domain failure for projection and its path relative to this argument.
/// The framework copies only the public prefix valid for the actual input.
pub(all) enum DecodeFailure[E] {
  Adapt(@core.ReflectError)
  Reject(E, Array[@core.PathSegment])
}

///|
priv enum ArgumentFailure[E] {
  Framework(CallError)
  Rejected(E, Int32, Array[@core.PathSegment])
}

///|
/// Ordered owner decoder producing a known argument type `A` or domain error
/// `E`. Each extension retains its pure typed callbacks and immutable type
/// references. Derived codecs can be reused across independent invocations.
struct ArgsCodec[A, E] {
  types : Array[@core.TypeRef]
  decode_all : (Invocation) -> Result[A, ArgumentFailure[E]]
}

///|
/// Start the empty codec. It consumes no values and supplies Unit to the
/// business function or the first combining callback.
pub fn[E] ArgsCodec::new() -> ArgsCodec[Unit, E] {
  { types: [], decode_all: fn(_) { Ok(()) }, }
}

///|
/// Append one required position. The 257th fails `LimitExceeded` at
/// Registration before copying the signature. Earlier codecs stay usable.
/// For each invocation the framework first checks the entire argument with
/// `access.snapshot` under the shared remaining budget, then calls `decode`
/// once. `combine` receives the earlier result and the new typed argument.
/// Conversion must be pure, allocate independent mutable results, use only
/// authorized constructors and avoid retaining input or mutable global state.
/// The owner must bound any additional private work. Failure stops all later
/// conversions. A successful conversion observes cancellation before continuing.
pub fn[A, E, U, B] ArgsCodec::append(
  self : ArgsCodec[A, E],
  type_ref : @core.TypeRef,
  decode : (@core.Value) -> Result[U, DecodeFailure[E]],
  combine : (A, U) -> B,
) -> Result[ArgsCodec[B, E], CallError] {
  let index = self.types.length()
  if index >= MAX_ARGUMENTS {
    return Err(registration_error(LimitExceeded, Some(index)))
  }
  let types = self.types.copy()
  types.push(type_ref)
  let reader = @access.Adapter::new(type_ref, fn(value : @core.Value, _) {
    Ok(value)
  })
  Ok({
    types,
    decode_all: fn(call) {
      let previous = match (self.decode_all)(call) {
        Ok(previous) => previous
        Err(error) => return Err(error)
      }
      if call.cancel.is_cancelled() {
        return Err(
          Framework(pre_entry_error(Cancelled, Arguments, Some(index))),
        )
      }
      let value = call.inputs[index]
      match
        @access.snapshot(reader, value, call.metadata, call.remaining_limits()) {
        Err(error) =>
          return Err(Framework(call.argument_error(index, type_ref, error)))
        Ok(_) =>
          call.remaining = @protocol.deduct_remaining(
            call.remaining,
            value.node_count(),
            call.limits.max_nodes(),
          )
      }
      if call.cancel.is_cancelled() {
        return Err(
          Framework(pre_entry_error(Cancelled, Arguments, Some(index))),
        )
      }
      match decode(value) {
        Err(Adapt(error)) =>
          Err(Framework(call.argument_error(index, type_ref, error)))
        Err(Reject(domain, path)) => {
          let visible = public_prefix(
            call.metadata,
            type_ref,
            Some(value),
            path,
          )
          Err(Rejected(domain, index, visible))
        }
        Ok(argument) => {
          if call.cancel.is_cancelled() {
            return Err(
              Framework(pre_entry_error(Cancelled, Arguments, Some(index))),
            )
          }
          Ok(combine(previous, argument))
        }
      }
    },
  })
}

///|
fn Invocation::argument_error(
  self : Invocation,
  index : Int32,
  expected : @core.TypeRef,
  error : @core.ReflectError,
) -> CallError {
  {
    category: reflect_code(error.code()),
    phase: Arguments,
    position: Some(index),
    location: public_prefix(
      self.metadata,
      expected,
      Some(self.inputs[index]),
      error.path(),
    ),
    receipt: execution_from_receipt(@protocol.receipt_for_pre_entry_error()),
  }
}
