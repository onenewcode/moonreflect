///|
test "generated enum exposes public cases and rejects hidden projection" {
  let builder = @registry.RegistryBuilder::new()
  match @generated_enum.register(builder) { Ok(_) => (); Err(_) => abort("register") }
  let registry = match builder.freeze() { Ok(value) => value; Err(_) => abort("freeze") }
  let adapter = @generated_enum.adapter_N4848545348485556484854494848541004848554848485499484854534848501014848545348485554484854534848541014848555248485551n48485253484855544848545348485410148485552v1()
  let ready = match @access.snapshot(adapter, @generated_enum.Event::new_Ready(), registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("ready") }
  assert_eq(ready.case_id(), Ok(1))
  let count = match @access.snapshot(adapter, @generated_enum.Event::new_Count(4), registry, @access.SnapshotLimits::default()) { Ok(value) => value; Err(_) => abort("count") }
  assert_eq(count.case_id(), Ok(2))
  match count.get_index(0) { Ok(value) => assert_eq(value.as_int(), Ok(4)); Err(_) => abort("count item") }
  let hidden = @access.snapshot(adapter, @generated_enum.Event::new_Hidden("secret-sentinel"), registry, @access.SnapshotLimits::default())
  match hidden { Err(error) => assert_eq(error.code(), @core.ErrorCode::ProjectionUnavailable); Ok(_) => abort("hidden") }
}
