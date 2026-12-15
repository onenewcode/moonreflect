///|
test "valid_fv_runtime_targets includes all verifiers and mutation checkers" {
  let targets = @fv_runtime.valid_fv_runtime_targets()
  for
    name in [
      "all", "collections", "identity", "identity-bridge", "registry", "registry-bridge",
      "value", "budget", "isolation", "collection-mutations", "identity-mutations",
      "registry-mutations", "bridge-mutations",
    ] {
    assert_true(targets.contains(name))
  }
}

///|
test "conversion_goals generates expected VC names for FixedArray and Array" {
  let freeze_spec : @fv_runtime.ConversionSpec = {
    name: "freeze_collection",
    source: "ArrayView",
    destination: "ReadOnlyArray",
    maker: "FixedArray",
    count: "values.length()",
    read: "index",
    start: "1",
    write: "i",
    argument: "i",
    initial: Some("0"),
  }
  let freeze_goals = @fv_runtime.conversion_goals(freeze_spec)
  assert_eq(freeze_goals.length(), 8)
  assert_eq(freeze_goals[0].0, "length")
  assert_eq(freeze_goals[1].0, "first_read")
  let copy_spec : @fv_runtime.ConversionSpec = {
    name: "copy_collection",
    source: "ReadOnlyArray",
    destination: "Array",
    maker: "Array",
    count: "values.length()",
    read: "index",
    start: "0",
    write: "i",
    argument: "i",
    initial: None,
  }
  let copy_goals = @fv_runtime.conversion_goals(copy_spec)
  assert_eq(copy_goals.length(), 8)
  assert_eq(copy_goals[copy_goals.length() - 1].0, "result_write")
}

///|
test "theorem inventories are non-empty and match Coq files" {
  assert_eq(@fv_runtime.identity_theorems().length(), 11)
  assert_eq(@fv_runtime.registry_theorems().length(), 24)
  assert_eq(@fv_runtime.value_theorems().length(), 19)
  assert_eq(@fv_runtime.budget_theorems().length(), 28)
  assert_eq(@fv_runtime.isolation_theorems().length(), 17)
}
