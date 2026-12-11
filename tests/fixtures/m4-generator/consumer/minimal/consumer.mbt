///|
test "generated struct and generic adapters are public consumer behavior" {
  let user = @generated_minimal.User::new(7, "Ada", "hidden-sentinel")
  let builder = @registry.RegistryBuilder::new()
  match @generated_minimal.register(builder) { Ok(_) => (); Err(_) => abort("register") }
  let registry = match builder.freeze() { Ok(value) => value; Err(_) => abort("freeze") }
  let adapter = @generated_minimal.adapter_N484854534848555648485449484854100484855484848549948485453484850101484854100484854102484854524848545348485499n48485353484855514848545348485550v1()
  let snapshot = match @access.snapshot(adapter, user, registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("snapshot") }
  match snapshot.get_field(1) { Ok(value) => assert_eq(value.as_int(), Ok(7)); Err(_) => abort("field") }
  match snapshot.get_field(2) { Ok(value) => assert_eq(value.as_string(), Ok("Ada")); Err(_) => abort("field") }
  let boxed = @generated_minimal.Box::new(9)
  let box_adapter = @generated_minimal.adapter_N484854534848555648485449484854100484855484848549948485453484850101484854100484854102484854524848545348485499n4848525048485410248485556v1AB4848525748485410148485552E()
  let box_snapshot = match @access.snapshot(box_adapter, boxed, registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("box") }
  match box_snapshot.get_field(1) { Ok(value) => assert_eq(value.as_int(), Ok(9)); Err(_) => abort("box field") }
}
