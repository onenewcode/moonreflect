///|
async fn check_root_normalization(
  report : @evidence.Report,
  temporary : String,
) -> Unit {
  let input = temporary + "/roots.json"
  let target = temporary + "/normalized-roots"
  let unit = "{\"builtin\":\"Unit\"}"
  let option = "{\"builtin\":\"Option\",\"args\":[\{unit}]}"
  let declaration =
    #|{"format_version":1,"namespace":"demo","declarations":[],"roots":[
  let generate = ["--schema", input, "--out", target]
  @fs.write_text(input, declaration + "\{unit},\{option}]}")
  run_generator(report, "roots-baseline", generate, contains="generate: PASS")
  @fs.write_text(input, declaration + "\{option},\{unit}]}")
  run_generator(
    report,
    "roots-permuted",
    generate + ["--check"],
    contains="check: PASS",
  )
  @fs.write_text(input, declaration + "\{option},\{unit},\{option},\{unit}]}")
  run_generator(
    report,
    "roots-repeated",
    generate + ["--check"],
    contains="check: PASS",
  )
  let conflicting =
    #|{"format_version":1,"namespace":"demo","declarations":[
    #|  {"name":"Foo","schema_version":1,"parameters":[],"kind":"struct","fields":[]},
    #|  {"name":"Wrap","schema_version":1,"parameters":["T"],"kind":"struct","fields":[]},
    #|  {"name":"Wrap_1_N_demo_Foo","schema_version":1,"parameters":[],"kind":"struct","fields":[]}
    #|],"roots":[
    #|  {"named":{"namespace":"demo","name":"Wrap_1_N_demo_Foo","schema_version":1}},
    #|  {"named":{"namespace":"demo","name":"Wrap","schema_version":1},"args":[{"named":{"namespace":"demo","name":"Foo","schema_version":1}}]}
    #|]}
  @fs.write_text(input, conflicting)
  run_generator(
    report,
    "roots-collision-validate",
    ["--schema", input, "--validate"],
    contains="schema: PASS",
  )
  run_generator(report, "roots-collision-ir", [
    "--schema",
    input,
    "--emit-ir",
    temporary + "/collision-ir.json",
  ])
  let message = "DescriptorConflict at roots: adapter name collision adapter_N_demo_Wrap_1_N_demo_Foo_1"
  run_generator(
    report,
    "reject-roots-symbol-check",
    generate + ["--check"],
    expected=2,
    contains=message,
  )
  run_generator(
    report,
    "reject-roots-symbol-generate",
    generate,
    expected=2,
    contains=message,
  )
  @fs.write_text(input, declaration + "\{unit},\{option}]}")
  run_generator(
    report,
    "roots-output-preserved",
    generate + ["--check"],
    contains="check: PASS",
  )
}
