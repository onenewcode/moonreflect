///|
test "valid_fv_gen_targets includes all six targets" {
  let targets = @fv_gen.valid_fv_gen_targets()
  assert_eq(targets.length(), 6)
  assert_true(targets.contains("all"))
  assert_true(targets.contains("effects"))
  assert_true(targets.contains("traversal"))
  assert_true(targets.contains("serialization"))
  assert_true(targets.contains("mutations"))
  assert_true(targets.contains("replay"))
}

///|
test "gen_roots and gen_packages inventory" {
  assert_eq(@fv_gen.gen_packages().length(), 6)
  assert_eq(@fv_gen.gen_roots().length(), 15)
  assert_eq(@fv_gen.gen_core_pins().length(), 3)
  assert_eq(@fv_gen.gen_coq_theorems().length(), 4)
}

///|
test "tokenize_tast handles interpolation, comments, and type stripping" {
  let toks = @fv_gen.tokenize_tast(
    "let x : Array[Int] = \"a\\{foo(1)}b\" // comment\n@onenewcode/moonreflect_gen/internal/schema.bar(x)",
  )
  assert_eq(toks, [
    "let", "x", ":", "Array", "=", "\"a\"", "«", "foo", "(", "1", ")", "»", "\"b\"",
    "schema.bar", "(", "x", ")",
  ])
  let raw = @fv_gen.tokenize_tast("Array[Int]", strip_types=false)
  assert_eq(raw, ["Array", "[", "Int", "]"])
}

///|
test "arguments_at parses nested call arguments" {
  let body = @fv_gen.tokenize_tast("foo(a, bar(b, c), d)")
  let args = @fv_gen.arguments_at(body, 0)
  assert_eq(args.length(), 3)
  assert_eq(args[0], ["a"])
  assert_eq(args[1], ["bar", "(", "b", ",", "c", ")"])
  assert_eq(args[2], ["d"])
}

///|
test "visibility_condition translates flags, negation, and cursor guard" {
  assert_eq(
    @fv_gen.visibility_condition(["field.reflect"], false),
    "field_visible",
  )
  assert_eq(
    @fv_gen.visibility_condition(["!", "case_item.reflect"], false),
    "(not case_visible)",
  )
  assert_eq(
    @fv_gen.visibility_condition(
      ["field.reflect", "&&", "(", "cursor", ">", "1", ")"],
      true,
    ),
    "(and field_visible (> public_cursor 1))",
  )
}

///|
test "smt_string escapes control chars, quotes, and backslashes" {
  assert_eq(@fv_gen.smt_string("hi\n\"a\"\\"), "\"hi\\u{a}\"\"a\"\"\\u{5c}\"")
}

///|
test "integer_term translates variables, literals, and +/-" {
  assert_eq(@fv_gen.integer_term(["after"], ["first", "after"]), "after")
  assert_eq(
    @fv_gen.integer_term(["after", "-", "1"], ["first", "after"]),
    "(- after 1)",
  )
  assert_eq(@fv_gen.integer_term(["index", "+", "0"], ["index"]), "(+ index 0)")
}

///|
test "raw_inputs detects field accesses and struct destructuring" {
  let body = @fv_gen.tokenize_tast("let { source, .. } = decl\nschema.roots")
  assert_eq(@fv_gen.raw_inputs(body), ["schema.roots"])
  let destruct = ["{", "source", ":", "s", "}"]
  assert_eq(@fv_gen.raw_inputs(destruct), ["source"])
}

///|
test "gen_mutation_specs has 19 unique labels" {
  let specs = @fv_gen.gen_mutation_specs()
  assert_eq(specs.length(), 19)
  let seen : Map[String, Unit] = Map([])
  for s in specs {
    assert_false(seen.contains(s.label))
    seen.set(s.label, ())
  }
}

///|
test "split_queries splits both HORN and push/pop SMT files" {
  let horn = "(set-logic HORN)\n(declare-rel r0 ())\n(query r0)\n"
  let ids : Map[String, String] = Map([("schema.resolve_schema", "r0")])
  let h_parts = @fv_gen.split_queries(
    horn,
    "effects",
    ["schema.resolve_schema"],
    ids,
  )
  assert_eq(h_parts.length(), 1)
  assert_eq(h_parts[0].0, "schema.resolve_schema")
  let qflia = "(set-logic QF_LIA)\n(push)\n(assert false)\n(check-sat)\n(pop)\n"
  let q_parts = @fv_gen.split_queries(qflia, "control", ["site0"], Map([]))
  assert_eq(q_parts.length(), 1)
  assert_eq(q_parts[0].0, "site0")
}
