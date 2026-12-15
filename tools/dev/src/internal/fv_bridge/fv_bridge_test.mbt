///|
test "normalize_ws collapses runs and trims ends" {
  assert_eq(
    @fv_bridge.normalize_ws("  fn   foo(\n  x : Int\t)\n"),
    "fn foo( x : Int )",
  )
  assert_eq(@fv_bridge.normalize_ws("   "), "")
  assert_eq(@fv_bridge.normalize_ws("abc"), "abc")
}

///|
test "split_shell_args handles quotes and whitespace" {
  assert_eq(
    @fv_bridge.split_shell_args(
      "moonc build-package -pkg \"a b\" 'c d' -o out.core",
    ),
    ["moonc", "build-package", "-pkg", "a b", "c d", "-o", "out.core"],
  )
}

///|
test "extract_declaration finds unique top-level block" {
  let src = "///|\nfn foo() -> Int {\n  1\n}\n\n///|\nfn bar() -> Int {\n  2\n}\n"
  let (text, start, end) = @fv_bridge.extract_declaration(src, "fn bar(")
  assert_eq(text, "fn bar() -> Int {\n  2\n}")
  assert_eq(start, 7)
  assert_eq(end, 9)
}

///|
test "extract_typed_function finds normalized typed block" {
  let tree = "fn TypeKey::name(self : TypeKey) -> String {\n  self.name_value\n}\n"
  let found = @fv_bridge.extract_typed_function(tree, "fn TypeKey::name(")
  assert_eq(
    found, "fn TypeKey::name(self : TypeKey) -> String { self.name_value }",
  )
}

///|
test "apply_mutation replaces unique target and rejects ambiguous" {
  assert_eq(@fv_bridge.apply_mutation("let x = 1", "1", "2"), "let x = 2")
  let failed = try {
    ignore(@fv_bridge.apply_mutation("1 + 1", "1", "2"))
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
test "contains_word matches whole words only" {
  assert_true(@fv_bridge.contains_word("Axiom foo : Prop.", "Axiom"))
  assert_false(@fv_bridge.contains_word("MyAxiom foo : Prop.", "Axiom"))
  assert_false(@fv_bridge.contains_word("Axiom2 foo : Prop.", "Axiom"))
}
