///|
fn key(name : String) -> @calls.CallableKey {
  @calls.CallableKey::new("example.orders", name, 1).unwrap()
}

///|
fn scalar(tag : @core.BuiltinTag) -> @core.TypeRef {
  @core.TypeRef::builtin(tag, []).unwrap()
}

///|
fn named(name : String, args : Array[@core.TypeRef]) -> @core.TypeRef {
  @core.TypeRef::named(
    @core.TypeKey::new("example.orders", name, 1).unwrap(),
    args,
  ).unwrap()
}

///|
fn metadata(
  descs : Array[@core.TypeDesc],
  roots : Array[@core.TypeRef],
) -> @registry.Registry {
  let builder = @registry.RegistryBuilder::new()
  builder.add_batch_with_roots(descs, roots).unwrap()
  builder.freeze().unwrap()
}

///|
fn signature(
  name : String,
  params : Array[@core.TypeRef],
  result : @core.TypeRef,
  receiver~ : @core.TypeRef? = None,
) -> @calls.CallableDesc {
  let ordered = Array::makei(params.length(), i => {
    @calls.Parameter::new(256 - i, "arg_\{i}", params[i]).unwrap()
  })
  @calls.CallableDesc::new(key(name), ordered, result, scalar(String), receiver).unwrap()
}

///|
fn int_adapter() -> @access.Adapter[Int32] {
  @access.Adapter::new(scalar(Int), fn(number, session) { session.int(number) })
}

///|
fn text_adapter() -> @access.Adapter[String] {
  @access.Adapter::new(scalar(String), fn(text, session) {
    session.string(text)
  })
}

///|
fn make_invoker(
  entry : @calls.CallableEntry,
  desc : @calls.CallableDesc,
  registry : @registry.Registry,
) -> (@calls.Invoker, @calls.InvokeGrant) {
  let builder = @calls.CallRegistryBuilder::new()
  builder.add_batch([entry]).unwrap()
  let (calls, authority) = builder.freeze(registry).unwrap()
  (@calls.Invoker::new(calls), authority.grant([desc.key()]))
}

///|
fn run(
  invoker : @calls.Invoker,
  desc : @calls.CallableDesc,
  grant : @calls.InvokeGrant,
  args : Array[@core.Value],
  limits~ : @calls.CallLimits = @calls.CallLimits::default(),
  cancel~ : @calls.CancelToken = @calls.CancelToken::new(),
) -> Result[@calls.CallReport, @calls.CallError] {
  invoker.invoke(desc.key(), grant, args, limits, cancel)
}

///|
fn budget(
  nodes : Int32,
  depth~ : Int32 = 64,
  children~ : Int32 = 10000,
  bytes~ : Int32 = 1048576,
  arguments~ : Int32 = 256,
) -> @calls.CallLimits {
  let snapshot = @access.SnapshotLimits::new(depth, nodes, children, bytes).unwrap()
  @calls.CallLimits::new(arguments, snapshot).unwrap()
}

///|
fn[T] failure(
  result : Result[T, @calls.CallError],
  code : @calls.CallCode,
  stage : @calls.CallStage,
  execution~ : @calls.Execution = NotStarted,
  index~ : Int32? = None,
  path~ : Array[@core.PathSegment] = [],
) -> Unit raise {
  guard result is Err(error) else { fail("unexpected success") }
  assert_eq(error.code(), code)
  assert_eq(error.stage(), stage)
  assert_eq(error.execution(), execution)
  assert_eq(error.argument_index(), index)
  error.path().push(@core.Field(99999))
  assert_eq(error.path(), path)
  let diagnostic = @debug.to_string(error)
  assert_false(diagnostic.contains("PRIVATE_STOCK_SENTINEL"))
  assert_false(diagnostic.contains("99999"))
}

///|
fn returned(report : @calls.CallReport) -> @core.Value raise {
  assert_eq(report.execution, @calls.Entered)
  guard report.outcome is Returned(value) else {
    fail("expected returned snapshot")
  }
  value
}
