///|
fn runtime_root(root : String) -> String {
  root + "/runtime"
}

///|
fn runtime_source(root : String) -> String {
  root + "/runtime/src"
}

///|
fn fixture_root(root : String) -> String {
  root + "/tests/fixtures"
}

///|
async fn isolated_runtime(
  root : String,
  target : String,
  packages : Array[String],
) -> Unit {
  @fs.mkdir(target, recursive=true, allow_existing=true)
  @fs.write_text(
    target + "/moon.mod",
    "name = \"moonreflect/moonreflect\"\nversion = \"0.1.0\"\n",
  )
  let source = runtime_source(root)
  for pkg_name in packages {
    @host.copy_tree(source + "/" + pkg_name, target + "/" + pkg_name)
  }
}

///|
async fn repository_root(cwd : String) -> String {
  let mut path = @path.Path(cwd).resolve()
  while !@fs.exists(path.to_string() + "/spec/contract.md") {
    let parent = path.dirname()
    if parent == path {
      return cwd
    }
    path = parent
  }
  path.to_string()
}
