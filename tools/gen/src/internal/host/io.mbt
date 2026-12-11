///|
/// Describes the filesystem entry itself. Symlinks and special entries remain
/// distinct from regular files and directories and are never followed by kind.
pub enum EntryKind {
  Regular
  Directory
  Other
}

///|
/// Returns an entry's kind without following symlinks; missing entries raise.
pub async fn kind(path : String) -> EntryKind {
  match @fs.kind(path, follow_symlink=false) {
    Regular => Regular
    Directory => Directory
    _ => Other
  }
}

///|
/// Reads the complete UTF-8 file. Raises for filesystem or decoding failures.
pub async fn read_text(path : String) -> String {
  @fs.read_text(path)
}

///|
/// Reads exact file bytes into a new buffer; failures raise.
pub async fn read_binary(path : String) -> Bytes {
  @fs.read_binary(path)
}

///|
/// Replaces a file's text with UTF-8 contents; failures raise.
pub async fn write_text(path : String, text : String) -> Unit {
  @fs.write_text(path, text)
}

///|
/// Creates a directory. Optional flags mirror the host's recursive and existing
/// directory semantics. No business ownership is inferred from this operation.
pub async fn mkdir(
  path : String,
  recursive~ : Bool = false,
  allow_existing~ : Bool = false,
) -> Unit {
  @fs.mkdir(path, recursive~, allow_existing~)
}

///|
/// Removes an entry; recursive traversal and missing entries require explicit
/// flags. Filesystem failures raise to the caller's transaction handler.
pub async fn remove(
  path : String,
  recursive~ : Bool = false,
  allow_missing~ : Bool = false,
) -> Unit {
  @fs.remove(path, recursive~, allow_missing~)
}

///|
/// Renames an entry. Existing targets are replaced only when replace is true.
pub async fn rename(
  source : String,
  target : String,
  replace~ : Bool = false,
) -> Unit {
  @fs.rename(source, target, replace~)
}

///|
/// Allocates a fresh temporary directory with the caller's prefix.
pub async fn tmpdir(prefix~ : String) -> String {
  @fs.tmpdir(prefix~)
}

///|
/// Copies a directory recursively using fresh file buffers. Symlinks and special
/// entries raise before they can be followed; no schema or ownership logic runs.
pub async fn copy_tree(source : String, target : String) -> Unit {
  @fs.mkdir(target, recursive=true, allow_existing=true)
  for name in @fs.readdir(source, include_hidden=true) {
    let from = source + "/" + name
    let to = target + "/" + name
    match @fs.kind(from, follow_symlink=false) {
      Directory => copy_tree(from, to)
      Regular => @fs.write_binary(to, @fs.read_binary(from))
      _ =>
        fail(
          "cannot preserve unowned output entry that is not a regular file or directory",
        )
    }
  }
}

///|
/// Reads an optional process environment variable without modifying it.
pub fn get_env_var(name : String) -> String? {
  @env.get_env_var(name)
}

///|
/// Returns host time in milliseconds, used only to name temporary siblings.
pub fn now() -> UInt64 {
  @env.now()
}

///|
/// Returns the final lexical path component without accessing the filesystem.
pub fn basename(path : String) -> String {
  @path.Path(path).basename().to_owned()
}

///|
/// Returns the lexical parent directory without accessing the filesystem.
pub fn dirname(path : String) -> String {
  @path.Path(path).dirname().to_string()
}

///|
/// Normalizes lexical components and optional trailing native separators. Roots
/// retain their separator; the filesystem and symlink targets are not consulted.
pub fn normalize_output_path(path : String) -> String {
  let normalized = @path.Path(path).normalize()
  if normalized == normalized.dirname() {
    normalized.to_string()
  } else {
    normalized.to_string().trim_end(chars=@path.sep.to_string()).to_owned()
  }
}

///|
/// Finds an executable using the configured toolchain directory, then PATH and
/// native PATHEXT. Returns its canonical absolute path, or None if unavailable.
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
      .map(fn(s) { s.to_owned() })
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
/// Formatter process result. stdout and stderr are deliberately collected so
/// formatter diagnostics cannot expose staging paths through the user CLI.
pub struct CommandResult {
  exit_code : Int32
}

///|
/// Runs explicit arguments in cwd, collecting both output streams. All exit
/// statuses are returned; launch errors raise. No shell interpretation occurs.
pub async fn command(
  program : String,
  args : Array[String],
  cwd : String,
) -> CommandResult {
  let result = @process.run(
    program,
    args[:],
    cwd~,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=fn(_) { true },
  )
  { exit_code: result.exit_code, }
}
