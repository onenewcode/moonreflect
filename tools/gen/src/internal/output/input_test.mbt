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
