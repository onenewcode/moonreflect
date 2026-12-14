///|
/// A synchronous function with a statically paired argument decoder, business
/// implementation and two output adapters. Captures survive registration.
/// The owner must expose only approved types and stable, bounded conversions.
struct Callable[A, R, E] {
  desc : CallableDesc
  codec : ArgsCodec[A, E]
  execute : (A) -> Result[R, E]
  result : @access.Adapter[R]
  business : @access.Adapter[E]
}

///|
fn[A, R, E] check_signature(
  desc : CallableDesc,
  codec : ArgsCodec[A, E],
  result : @access.Adapter[R],
  business : @access.Adapter[E],
) -> Result[Unit, CallError] {
  if desc.ordered.length() != codec.types.length() {
    return Err(registration_error(InvalidCallable, None))
  }
  for index, parameter in desc.ordered {
    if parameter.declared != codec.types[index] {
      return Err(registration_error(InvalidCallable, Some(index)))
    }
  }
  if result.type_ref() != desc.result || business.type_ref() != desc.business {
    return Err(registration_error(InvalidCallable, None))
  }
  Ok(())
}

///|
/// Bind a free function to its explicit synchronous signature. A declared
/// receiver, wrong arity, mismatched positional types or inconsistent result
/// or business adapters give `InvalidCallable` at Registration, with the first
/// differing position when applicable. No callback runs during registration.
/// Output adapters must use controlled snapshot sessions and keep sources
/// stable during projection. `Err(E)` is a typed business rejection.
pub fn[A, R, E] Callable::new(
  desc : CallableDesc,
  codec : ArgsCodec[A, E],
  execute : (A) -> Result[R, E],
  result : @access.Adapter[R],
  business : @access.Adapter[E],
) -> Result[Callable[A, R, E], CallError] {
  if desc.receiver is Some(_) {
    return Err(registration_error(InvalidCallable, None))
  }
  match check_signature(desc, codec, result, business) {
    Err(error) => Err(error)
    Ok(_) => Ok({ desc, codec, execute, result, business, })
  }
}

///|
/// An owner-approved instance operation before it is bound to the specific
/// `ReceiverGrant[S]` issued by the same factory call.
struct Method[S, A, R, E] {
  seal : Ref[Bool]
  desc : CallableDesc
  codec : ArgsCodec[A, E]
  execute : (S, A) -> Result[R, E]
  result : @access.Adapter[R]
  business : @access.Adapter[E]
}

///|
/// Opaque owner permission retaining one live `S`. The owner controls its
/// lifetime, aliasing and disposal. Binding permission carries no invocation
/// rights. An issued capability may be reused with its originating method.
struct ReceiverGrant[S] {
  seal : Ref[Bool]
  receiver : S
}

///|
/// Approve `receiver` and its operation, returning a method and its private
/// binding capability. `receiver_type` must exactly match the optional public
/// declaration or `TypeMismatch` occurs at Receiver with an empty path. Pass
/// `None` in both places to hide the identity. The same registration checks
/// and callback obligations apply as for `Callable::new`. Each success creates
/// a distinct credential even for the same receiver, key and signature.
pub fn[S, A, R, E] Method::new(
  desc : CallableDesc,
  codec : ArgsCodec[A, E],
  receiver : S,
  receiver_type : @core.TypeRef?,
  execute : (S, A) -> Result[R, E],
  result : @access.Adapter[R],
  business : @access.Adapter[E],
) -> Result[(Method[S, A, R, E], ReceiverGrant[S]), CallError] {
  if desc.receiver != receiver_type {
    return Err(pre_entry_error(TypeMismatch, Receiver, None))
  }
  match check_signature(desc, codec, result, business) {
    Err(error) => Err(error)
    Ok(_) => {
      let seal = Ref(false)
      Ok(
        ({ seal, desc, codec, execute, result, business, }, { seal, receiver, }),
      )
    }
  }
}

///|
/// Bind only this method's original typed grant. Another factory's credential
/// fails `TypeMismatch` at Receiver before execution with no index or path.
/// Success retains the live receiver in a closure. Neither registration nor
/// subsequent invocation takes a copy of the receiver. Its effects persist
/// across calls, business rejection and failures to project an output.
pub fn[S, A, R, E] Method::bind(
  self : Method[S, A, R, E],
  grant : ReceiverGrant[S],
) -> Result[Callable[A, R, E], CallError] {
  if !physical_equal(self.seal, grant.seal) {
    return Err(pre_entry_error(TypeMismatch, Receiver, None))
  }
  Ok({
    desc: self.desc,
    codec: self.codec,
    execute: args => (self.execute)(grant.receiver, args),
    result: self.result,
    business: self.business,
  })
}

///|
/// One heterogeneous registration entry. Its private closure preserves the
/// typed decoder, function, output adapters and any explicitly bound receiver.
/// Consumers can add it to a builder without gaining access to those captures.
struct CallableEntry {
  desc : CallableDesc
  dispatch : (Invocation) -> Result[CallReport, CallError]
}

///|
/// Package the fully typed operation into a registration entry. This retains
/// callbacks without executing them. No schema identity is used as a cast.
pub fn[A, R, E] Callable::erase(self : Callable[A, R, E]) -> CallableEntry {
  { desc: self.desc, dispatch: call => self.run(call), }
}
