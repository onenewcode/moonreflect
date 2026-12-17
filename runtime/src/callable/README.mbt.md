# onenewcode/moonreflect/callable

Explicit synchronous registration and authorized invocation of typed functions
and bound methods.

## Key Concepts

- **Typed Signatures & Codecs (`CallableKey`, `CallableDesc`, `Parameter`,
  `ArgsCodec`)**: Declares nominal `(namespace, name, version)` keys, distinct
  ordered parameters, and typed positional decoders that validate `Value` inputs
  against frozen metadata.
- **Explicit Binding & Authority (`Callable`, `Method`, `ReceiverGrant`,
  `CallRegistryBuilder`, `CallRegistry`, `CallAuthority`, `InvokeGrant`)**:
  Functions and receiver-bound methods are registered in atomic batches and
  frozen against a `Registry`. Only keys authorized by a matching `InvokeGrant`
  can be described or invoked.
- **Execution Receipts & Budgets (`Invoker`, `CallReport`, `CallOutcome`,
  `Execution`, `CallLimits`, `CancelToken`)**: Distinguishes `NotStarted` from
  `Entered` even on projection failures, supports pre-entry cancellation,
  rejects reentrant invocation on the same handle, and enforces shared argument
  and snapshot budgets.

## Quick Start

```mbt check
///|
test "callable register, freeze, grant, and invoke" {
  let unit_type = @core.TypeRef::builtin(@core.Unit, []).unwrap()
  let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
  let registry = @registry.RegistryBuilder::new().freeze().unwrap()
  let key = @callable.CallableKey::new("example.rpc", "answer", 1).unwrap()
  let desc = @callable.CallableDesc::new(key, [], int_type, unit_type, None).unwrap()
  let ok_adapter = @access.Adapter::new(int_type, fn(v : Int32, s) { s.int(v) })
  let err_adapter = @access.Adapter::new(unit_type, fn(_ : Unit, s) { s.unit() })
  let func = @callable.Callable::new(
    desc,
    @callable.ArgsCodec::new(),
    fn(_ : Unit) -> Result[Int32, Unit] { Ok(42) },
    ok_adapter,
    err_adapter,
  ).unwrap()
  let builder = @callable.CallRegistryBuilder::new()
  builder.add_batch([func.erase()]).unwrap()
  let (calls, authority) = builder.freeze(registry).unwrap()
  let grant = authority.grant([key])
  let invoker = @callable.Invoker::new(calls)
  let report = invoker
    .invoke(
      key,
      grant,
      [],
      @callable.CallLimits::default(),
      @callable.CancelToken::new(),
    )
    .unwrap()
  assert_eq(report.execution, @callable.Entered)
  match report.outcome {
    @callable.Returned(val) => assert_eq(val.as_int(), Ok(42))
    @callable.BusinessFailure(_, _) => abort("expected Returned")
  }
}
```
