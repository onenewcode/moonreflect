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
/// Lists every actual source package in a member so a newly added internal
/// package cannot silently escape the required checks. Symlinked source entries
/// are rejected rather than followed outside the selected member.
async fn member_packages(root : String, module_name : String) -> Array[String] {
  if !["runtime", "tests", "tools/gen", "tools/dev"].contains(module_name) {
    fail("not a registered workspace member")
  }
  let packages : Array[String] = []
  collect_packages(root + "/" + module_name, "src", packages)
  packages.sort_by(fn(left, right) { left.lexical_compare(right) })
  if packages.is_empty() {
    fail("member has no source packages: " + module_name)
  }
  packages
}

///|
async fn collect_packages(
  member_root : String,
  relative : String,
  packages : Array[String],
) -> Unit {
  let directory = member_root + "/" + relative
  if @fs.kind(directory, follow_symlink=false) != Directory {
    fail("source package root must be a directory")
  }
  if @fs.exists(directory + "/moon.pkg") {
    if @fs.kind(directory + "/moon.pkg", follow_symlink=false) != Regular {
      fail("package manifest must be a regular file")
    }
    packages.push(relative)
  }
  for name in @fs.readdir(directory, include_hidden=true) {
    if name.has_prefix(".") || name == "_build" {
      continue
    }
    match @fs.kind(directory + "/" + name, follow_symlink=false) {
      Directory =>
        collect_packages(member_root, relative + "/" + name, packages)
      Regular => ()
      _ => fail("source package entry must be a regular file or directory")
    }
  }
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
    "name = \"onenewcode/moonreflect\"\nversion = \"0.1.1\"\n",
  )
  let source = runtime_source(root)
  for pkg_name in packages {
    @host.copy_tree(source + "/" + pkg_name, target + "/" + pkg_name)
  }
}

///|
async fn repository_root(cwd : String) -> String {
  let mut path = @path.Path(cwd).resolve()
  while !(@fs.exists(path.to_string() + "/moon.work") &&
        @fs.exists(path.to_string() + "/runtime/moon.mod")) {
    let parent = path.dirname()
    if parent == path {
      return cwd
    }
    path = parent
  }
  path.to_string()
}
