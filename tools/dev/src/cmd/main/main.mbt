///|
fn main {
  let args = @env.args()
  @env.exit(
    if args.length() > 1 && args[1] == "gen" {
      dispatch_gen(args[1:].to_owned())
    } else {
      @verify.run(args)
    },
  )
}

///|
fn forward_string(value : @json.Json, name : String) -> String {
  match value {
    Object(fields) =>
      match fields.get(name) {
        Some(String(text)) => text
        _ => ""
      }
    _ => ""
  }
}

///|
fn forward_artifact(output : String) -> String? {
  let mut artifact : String? = None
  for line in output.split("\n") {
    let json = @json.parse(line.to_owned()) catch { _ => @json.null }
    if forward_string(json, "$message_type") == "artifact" &&
      forward_string(json, "package") == "onenewcode/moonreflect_gen/cmd/main" &&
      forward_string(json, "target_backend") == "native" {
      let path = forward_string(json, "path")
      if artifact is Some(_) || !@path.Path(path).is_absolute() {
        return None
      }
      artifact = Some(path)
    }
  }
  artifact
}

///|
async fn forward_root() -> String? {
  let cwd = @env.current_dir().unwrap_or(".")
  let executable = @fs.realpath(@env.args()[0]) catch { _ => cwd }
  for start in [cwd, @path.Path(executable).dirname().to_string()] {
    let mut directory = @path.Path(start).resolve()
    while true {
      if @fs.exists(directory.to_string() + "/moon.work") &&
        @fs.exists(directory.to_string() + "/runtime/moon.mod") &&
        @fs.exists(directory.to_string() + "/tools/gen/moon.mod") {
        return Some(directory.to_string())
      }
      let parent = directory.dirname()
      if directory == parent {
        break
      }
      directory = parent
    }
  }
  None
}

///|
// Compatibility entry for dev 0.1.0, retained through at least the 0.2.0
// notification period. The executable comes only from this source build.
// Inherited streams and unchanged invocation cwd preserve the gen protocol.
async fn dispatch_gen(args : Array[String]) -> Int32 {
  let root = match forward_root() {
    Some(root) => root
    None => {
      @stdio.stderr.text.write("cannot locate generator source for dev gen\n")
      return 2
    }
  }
  try {
    let moon = @host.executable_path("moon").unwrap_or("moon")
    let built = @process.run(
      moon,
      [
        "-C",
        root + "/tools/gen",
        "build",
        "src/cmd/main",
        "--target",
        "native",
        "--release",
        "--deny-warn",
        "--output-json",
      ],
      stdout=Collect,
      stderr=Collect,
      accepted_exit_code=fn(_) { true },
    )
    if built.exit_code != 0 {
      @stdio.stderr.text.write("cannot build generator for dev gen\n")
      return 2
    }
    let binary = match
      forward_artifact(@utf8.decode_lossy(built.stdout_binary()[:])) {
      Some(path) => path
      None => {
        @stdio.stderr.text.write(
          "generator build did not report one native artifact\n",
        )
        return 2
      }
    }
    if !@fs.can_execute(binary) {
      @stdio.stderr.text.write("generator build artifact is not executable\n")
      return 2
    }
    let result = @process.run(binary, args[1:], accepted_exit_code=fn(_) {
      true
    })
    result.exit_code
  } catch {
    _ => {
      @stdio.stderr.text.write("cannot execute generator for dev gen\n")
      2
    }
  }
}
