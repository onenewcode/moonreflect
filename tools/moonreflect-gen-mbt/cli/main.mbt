///|
async fn main {
  let args = @env.args()
  let schemas : Array[String] = []
  let mut validate = false
  let mut emit_ir : String? = None
  let mut index = 1
  while index < args.length() {
    match args[index] {
      "--schema" => {
        index = index + 1
        if index >= args.length() {
          @stdio.stderr.text.write("missing --schema value\n")
          @env.exit(2)
        }
        schemas.push(args[index])
      }
      "--validate" => validate = true
      "--emit-ir" => {
        index = index + 1
        if index >= args.length() {
          @stdio.stderr.text.write("missing --emit-ir value\n")
          @env.exit(2)
        }
        emit_ir = Some(args[index])
      }
      _ => {
        @stdio.stderr.text.write("unknown argument \{args[index]}\n")
        @env.exit(2)
      }
    }
    index = index + 1
  }
  if schemas.is_empty() {
    @stdio.stderr.text.write("at least one --schema is required\n")
    @env.exit(2)
  }
  let parsed : Array[@lib.ParsedSchema] = []
  for path in schemas {
    let text = @fs.read_text(path) catch {
      _ => {
        @stdio.stderr.text.write("cannot read \{path}\n")
        @env.exit(2)
      }
    }
    match @lib.parse_schema(text) {
      Ok(value) => parsed.push(value)
      Err(err) => {
        @stdio.stderr.text.write(err.to_string() + "\n")
        @env.exit(2)
      }
    }
  }
  let set = match @lib.merge_schemas(parsed) {
    Ok(value) => value
    Err(err) => {
      @stdio.stderr.text.write(err.to_string() + "\n")
      @env.exit(2)
    }
  }
  let resolved = match @lib.resolve_schema(set) {
    Ok(value) => value
    Err(err) => {
      @stdio.stderr.text.write(err.to_string() + "\n")
      @env.exit(2)
    }
  }
  match emit_ir {
    Some(path) =>
      @fs.write_text(path, @lib.normalized_ir(resolved).stringify(indent=2) + "\n") catch {
        err => {
          @stdio.stderr.text.write("cannot write \{path}: \{err}\n")
          @env.exit(2)
        }
      }
    None => ()
  }
  if validate || emit_ir is None {
    @stdio.stdout.text.write(
      "schema: PASS declarations=\{resolved.declarations.length()} roots=\{resolved.roots.length()} instances=\{resolved.instances.length()}\n",
    )
  }
}
