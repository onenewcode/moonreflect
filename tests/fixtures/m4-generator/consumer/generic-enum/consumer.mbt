///|
test "generated generic enum snapshots concrete instances" {
  let builder = @registry.RegistryBuilder::new()
  match @generated_generic.register(builder) { Ok(_) => (); Err(_) => abort("register") }
  let registry = match builder.freeze() { Ok(value) => value; Err(_) => abort("freeze") }
  let adapter = @generated_generic.adapter_N484854534848555648485449484854100484855484848549948485453484850101484854554848545348485410148485453484855504848545748485451n48485210048485449484855574848545048485453v1AB4848525748485410148485552E()
  let nothing = match @access.snapshot(adapter, @generated_generic.Maybe::new_Nothing(), registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("nothing") }
  assert_eq(nothing.case_id(), Ok(1))
  let just = match @access.snapshot(adapter, @generated_generic.Maybe::new_Just(5), registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("just") }
  assert_eq(just.case_id(), Ok(2))
  match just.get_index(0) { Ok(value) => assert_eq(value.as_int(), Ok(5)); Err(_) => abort("just item") }
}
