///|
/// Copies regular files recursively; refuses symlinks and special entries. With templates enabled, strips the final .txt suffix in the destination.
pub async fn copy_tree(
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
/// Reads a JSON string field, returning the empty string for a missing or differently typed field.
pub fn get_string(value : @json.Json, key : String) -> String {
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
/// Reads a JSON array field or returns an empty array. The returned array shares the JSON representation and must be treated as read-only.
pub fn get_array(value : @json.Json, key : String) -> Array[@json.Json] {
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
/// Resolves an executable with the configured toolchain path and PATH; returns its absolute real path or None.
pub async fn executable_path(program : String) -> String? {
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
/// Selects an installed C compiler and its version arguments without starting it.
pub async fn compiler_version_command() -> Array[String] {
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
