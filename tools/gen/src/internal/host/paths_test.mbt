///|
test "diagnostic paths retain relative provenance with native separators" {
  let cwd = @path.Path(@env.current_dir().unwrap_or(".")).resolve()
  assert_eq(
    @host.diagnostic_source((cwd / @path.Path("first/schema.json")).to_string()),
    "first/schema.json",
  )
  assert_eq(
    @host.diagnostic_source(
      (cwd / @path.Path("second/schema.json")).to_string(),
    ),
    "second/schema.json",
  )
  assert_eq(
    @host.diagnostic_source(
      (cwd / @path.Path("first/../second/schema.json")).to_string(),
    ),
    "second/schema.json",
  )
  assert_eq(@host.diagnostic_source(cwd.to_string()), ".")
}

///|
test "output normalization removes nonroot trailing native separators" {
  let root = @path.Path(@env.current_dir().unwrap_or(".")).resolve().to_string()
  for path in ["generated", root + "/generated", root + "/first/../generated"] {
    let expected = @host.normalize_output_path(path)
    assert_eq(@host.normalize_output_path(path + "/"), expected)
    assert_eq(
      @host.normalize_output_path(path + @path.sep.to_string()),
      expected,
    )
    assert_eq(
      @host.normalize_output_path(path + @path.sep.to_string().repeat(2)),
      expected,
    )
  }
  let mut path = @path.Path(root)
  while path != path.dirname() {
    path = path.dirname()
  }
  assert_eq(@host.normalize_output_path(path.to_string()), path.to_string())
}
