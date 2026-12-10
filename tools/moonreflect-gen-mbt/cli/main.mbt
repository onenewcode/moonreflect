///|
async fn main {
  let args = @env.args()
  let schemas : Array[String] = []
  let mut validate = false
  let mut emit_ir : String? = None
  let mut out_dir : String? = None
  let mut check = false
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
      "--check" => check = true
      "--out" => {
        index = index + 1
        if index >= args.length() {
          @stdio.stderr.text.write("missing --out value\n")
          @env.exit(2)
        }
        out_dir = Some(args[index])
      }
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
      @fs.write_text(
        path,
        @lib.normalized_ir(resolved).stringify(indent=2) + "\n",
      ) catch {
        err => {
          @stdio.stderr.text.write("cannot write \{path}: \{err}\n")
          @env.exit(2)
        }
      }
    None => ()
  }
  match out_dir {
    Some(path) =>
      if check {
        let drift = match @lib.check_output(path, resolved) {
          Ok(value) => value
          Err(err) => {
            @stdio.stderr.text.write("cannot check output: \{err.to_string()}\n")
            @env.exit(2)
          }
        }
        if !drift.is_empty() {
          @stdio.stderr.text.write("drift: " + drift.join(", ") + "\n")
          @env.exit(1)
        }
        @stdio.stdout.text.write("check: PASS\n")
      } else {
        let written = @lib.write_output(path, resolved)
        match written {
          Ok(_) =>
            @stdio.stdout.text.write("generate: PASS\n")
          Err(err) => {
            @stdio.stderr.text.write("cannot write output: \{err.to_string()}\n")
            @env.exit(2)
          }
        }
      }
    None => ()
  }
  if validate || (emit_ir is None && out_dir is None) {
    @stdio.stdout.text.write(
      "schema: PASS declarations=\{resolved.declarations.length()} roots=\{resolved.roots.length()} instances=\{resolved.instances.length()}\n",
    )
  }
}
