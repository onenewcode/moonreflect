///|
test "generated recursive adapter snapshots nested values and enforces depth" {
  let builder = @registry.RegistryBuilder::new()
  match @generated_recursive.register(builder) { Ok(_) => (); Err(_) => abort("register") }
  let registry = match builder.freeze() { Ok(value) => value; Err(_) => abort("freeze") }
  let adapter = @generated_recursive.adapter_N484854534848555648485449484854100484855484848549948485453484850101484855504848545348485451484855534848555048485551484854574848555448485453n4848521014848541024848545248485453v1()
  let node = @generated_recursive.Node::new(1, Some(@generated_recursive.Node::new(2, None)))
  let snapshot = match @access.snapshot(adapter, node, registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("snapshot") }
  match snapshot.get_field(1) { Ok(value) => assert_eq(value.as_int(), Ok(1)); Err(_) => abort("field") }
  let mut deep = @generated_recursive.Node::new(0, None)
  for i in 0..<70 { deep = @generated_recursive.Node::new(i, Some(deep)) }
  match @access.snapshot(adapter, deep, registry, @access.SnapshotLimits::default()) {
    Err(error) => assert_eq(error.code(), @core.ErrorCode::LimitExceeded)
    Ok(_) => abort("depth budget")
  }
}
