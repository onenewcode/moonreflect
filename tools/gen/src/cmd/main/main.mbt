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
  let modes = (if validate { 1 } else { 0 }) +
    (if emit_ir is Some(_) { 1 } else { 0 }) +
    (if out_dir is Some(_) { 1 } else { 0 })
  if modes != 1 || (check && out_dir is None) {
    @stdio.stderr.text.write(
      "choose exactly one of --validate, --emit-ir or --out; --check requires --out\n",
    )
    @env.exit(2)
  }
  let resolved = match load_schemas(schemas) {
    Ok(value) => value
    Err(err) => {
      @stdio.stderr.text.write(err.to_string() + "\n")
      @env.exit(2)
    }
  }
  match emit_ir {
    Some(path) =>
      match @output.write_ir(path, resolved) {
        Ok(_) => ()
        Err(err) => {
          @stdio.stderr.text.write(err.to_string() + "\n")
          @env.exit(2)
        }
      }
    None => ()
  }
  match out_dir {
    Some(path) =>
      if check {
        let drift = match @output.check_output(path, resolved) {
          Ok(value) => value
          Err(err) => {
            @stdio.stderr.text.write(
              "cannot check output: \{err.to_string()}\n",
            )
            @env.exit(2)
          }
        }
        if !drift.is_empty() {
          @stdio.stderr.text.write("drift: " + drift.join(", ") + "\n")
          @env.exit(1)
        }
        @stdio.stdout.text.write("check: PASS\n")
      } else {
        let written = @output.write_output(path, resolved)
        match written {
          Ok(_) => @stdio.stdout.text.write("generate: PASS\n")
          Err(err) => {
            @stdio.stderr.text.write(
              "cannot write output: \{err.to_string()}\n",
            )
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

///|
async fn load_schemas(
  paths : Array[String],
) -> Result[@schema.ResolvedSchema, @schema.SchemaError] {
  let parsed : Array[@schema.ParsedSchema] = []
  let mut total = 0
  for path in paths {
    let input = match @host.read_input(path, @schema.MAX_INPUT_BYTES - total) {
      Ok(v) => v
      Err(e) => {
        let (code, message, source) = match e {
          Stat(s) => ("InvalidSchema", "cannot stat schema input", s)
          Open(s) => ("InvalidSchema", "cannot open schema input", s)
          Read(s) => ("InvalidSchema", "cannot read schema input", s)
          Utf8(s) => ("InvalidSchema", "schema input is not UTF-8", s)
          Limit(s) => ("LimitExceeded", "schema input exceeds 8 MiB", s)
        }
        return Err(@schema.error(code, "", message).with_source(source))
      }
    }
    total = total + input.bytes
    match @schema.parse_schema_source(input.text, input.source) {
      Ok(v) => parsed.push(v)
      Err(e) => return Err(e)
    }
  }
  match @schema.merge_schemas(parsed) {
    Ok(s) => @schema.resolve_schema(s)
    Err(e) => Err(e)
  }
}
