///|
async fn copy_tree(
  source : String,
  target : String,
  templates~ : Bool = false,
) -> Unit {
  @fs.mkdir(target, recursive=true, allow_existing=true)
  for name in @fs.readdir(source, include_hidden=true) {
    let from = source + "/" + name
    let mut to = target + "/" + name
    match @fs.kind(from, follow_symlink=false) {
      Directory => copy_tree(from, to, templates~)
      Regular => {
        if templates && name.has_suffix(".txt") {
          to = target + "/" + name[:name.length() - 4].to_owned()
        }
        @fs.write_binary(to, @fs.read_binary(from))
      }
      _ => fail("test assets must be regular files and directories")
    }
  }
}

///|
fn get_string(value : @json.Json, key : String) -> String {
  match value {
    Object(map) =>
      match map.get(key) {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
fn get_array(value : @json.Json, key : String) -> Array[@json.Json] {
  match value {
    Object(map) =>
      match map.get(key) {
        Some(Array(a)) => a
        _ => []
      }
    _ => []
  }
}

///|
async fn runtime_root(root : String) -> String {
  if @fs.exists(root + "/runtime/moon.mod") {
    root + "/runtime"
  } else {
    root
  }
}

///|
async fn runtime_source(root : String) -> String {
  if @fs.exists(root + "/runtime/moon.mod") {
    root + "/runtime/src"
  } else {
    root
  }
}

///|
async fn fixture_root(root : String) -> String {
  if @fs.exists(root + "/tests/fixtures") {
    root + "/tests/fixtures"
  } else {
    root + "/spec/fixtures"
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
    "name = \"moonreflect/moonreflect\"\nversion = \"0.1.0\"\n",
  )
  let source = runtime_source(root)
  for pkg_name in packages {
    copy_tree(source + "/" + pkg_name, target + "/" + pkg_name)
  }
}
