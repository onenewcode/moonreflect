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
      _ =>
        fail(
          "cannot preserve unowned output entry that is not a regular file or directory",
        )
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
async fn executable_path(program : String) -> String? {
  let directories : Array[String] = []
  if program == "moon" || program == "moonc" || program == "moonrun" {
    match @env.get_env_var("MOONREFLECT_TOOLCHAIN_BIN") {
      Some(directory) if directory != "" => directories.push(directory)
      _ => ()
    }
  }
  for
    directory in @env.get_env_var("PATH")
    .unwrap_or("")
    .split(@path.delimiter.to_string()) {
    directories.push(directory.to_owned())
  }
  let extensions = [""]
  if @async.platform is Windows {
    extensions.append(
      @env.get_env_var("PATHEXT")
      .unwrap_or(".COM;.EXE;.BAT;.CMD")
      .split(";")
      .map(fn(extension) { extension.to_owned() })
      .collect(),
    )
  }
  if program.contains("/") || program.contains("\\") {
    directories.clear()
    directories.push("")
  }
  for directory in directories {
    for extension in extensions {
      let candidate = (@path.Path(directory) / @path.Path(program + extension)).to_string()
      let executable = @fs.can_execute(candidate) catch { _ => false }
      if executable {
        return Some(@fs.realpath(candidate))
      }
    }
  }
  None
}

///|
async fn compiler_version_command() -> Array[String] {
  let configured = @env.get_env_var("CC").unwrap_or("")
  let candidates = if configured == "" {
    ["cc", "clang", "gcc", "cl"]
  } else {
    [configured]
  }
  for candidate in candidates {
    match executable_path(candidate) {
      Some(path) => {
        let name = @path.Path(path).basename().to_owned()
        return [
          path,
          if name == "cl.exe" || name == "cl" {
            "/?"
          } else {
            "--version"
          },
        ]
      }
      None => ()
    }
  }
  ["cc", "--version"]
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
