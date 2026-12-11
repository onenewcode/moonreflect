///|
/// A sanitized generator diagnostic: code is the stable error category, source
/// is a relative label (or empty), path is local to that input, and message contains
/// no raw filesystem exception. Errors are immutable and retryable with fixed input.
pub struct SchemaError {
  code : String
  source : String
  path : String
  message : String
}

///|
/// Formats code, optional relative source, local path and message for stderr.
/// Returns a fresh immutable string and does not alter the diagnostic.
pub fn SchemaError::to_string(self : SchemaError) -> String {
  if self.source.is_empty() {
    "\{self.code} at \{self.path}: \{self.message}"
  } else {
    "\{self.code} in \{self.source} at \{self.path}: \{self.message}"
  }
}

///|
/// Inclusive limit of 10,000 declarations across all merged input schemas.
pub const MAX_DECLARATIONS : Int32 = 10000

///|
/// Largest accepted schema version, inclusive: signed Int32 maximum.
pub const MAX_SCHEMA_VERSION : Int32 = 2147483647

///|
fn is_keyword(name : String) -> Bool {
  match name {
    "as"
    | "async"
    | "bench"
    | "break"
    | "catch"
    | "const"
    | "continue"
    | "derive"
    | "else"
    | "enum"
    | "extern"
    | "false"
    | "fn"
    | "for"
    | "guard"
    | "if"
    | "impl"
    | "import"
    | "in"
    | "init"
    | "is"
    | "let"
    | "main"
    | "match"
    | "mut"
    | "open"
    | "package"
    | "priv"
    | "pub"
    | "raise"
    | "return"
    | "self"
    | "Self"
    | "struct"
    | "suberror"
    | "test"
    | "trait"
    | "true"
    | "try"
    | "type"
    | "typealias"
    | "while"
    | "with" => true
    _ => false
  }
}

///|
/// Validated structural schema type expression. form selects builtin, named or
/// parameter; tag, ns/name/schema_version, or parameter is meaningful accordingly.
/// args preserves argument order. Arrays remain internal working data: consumers
/// must read them without mutation while validation or generation is running.
pub struct TypeExpr {
  form : String
  tag : String
  ns : String
  name : String
  schema_version : Int32
  parameter : String
  args : Array[TypeExpr]
}

///|
/// Validated struct field: positive id and lower-case source name identify the
/// field; type_expr is its type, and reflect authorizes public reflection only.
/// A false reflect value still retains the source member in its private type.
pub struct FieldExpr {
  id : Int32
  name : String
  type_expr : TypeExpr
  reflect : Bool
}

///|
/// Validated named enum payload field with positive id, source name, type_expr
/// and explicit reflect projection authorization. Hidden fields remain source data.
pub struct PayloadFieldExpr {
  id : Int32
  name : String
  type_expr : TypeExpr
  reflect : Bool
}

///|
/// Validated enum payload shape: Unit has no children, Tuple keeps ordered type
/// expressions, and Named keeps ordered id/name/type/reflect fields. Non-unit
/// payload arrays are nonempty and remain internal read-only working data.
pub enum PayloadExpr {
  Unit
  Tuple(Array[TypeExpr])
  Named(Array[PayloadFieldExpr])
}

///|
/// Validated enum case: positive id, upper-case source name, payload shape and
/// reflect authorization. Hidden cases stay constructible but cannot be reflected.
pub struct CaseExpr {
  id : Int32
  name : String
  payload : PayloadExpr
  reflect : Bool
}

///|
/// Schema-owned declaration with safe source label and local diagnostic path.
/// ns/name/schema_version are identity; parameters preserve generic argument order;
/// kind selects struct fields or enum cases. Arrays are internal working data and
/// must not be mutated during resolution or rendering.
pub struct DeclarationExpr {
  source : String
  path : String
  ns : String
  name : String
  schema_version : Int32
  parameters : Array[String]
  kind : String
  fields : Array[FieldExpr]
  cases : Array[CaseExpr]
}

///|
/// Returns 0 for scalar builtins, 1 for Array/Option, and 2 for Result.
/// Unknown tags return UnsupportedType at the supplied-empty local path.
pub fn builtin_arity(tag : String) -> Result[Int32, SchemaError] {
  match tag {
    "Unit" | "Bool" | "Int" | "Int64" | "Double" | "String" => Ok(0)
    "Array" | "Option" => Ok(1)
    "Result" => Ok(2)
    _ => Err(error("UnsupportedType", "", "unsupported builtin \{tag}"))
  }
}

///|
fn upper_token_valid(name : String) -> Bool {
  if is_keyword(name) {
    return false
  }
  let chars = name.iter().collect()
  if chars.is_empty() {
    return false
  }
  match chars[0] {
    'A'..<='Z' => ()
    _ => return false
  }
  for ch in chars {
    match ch {
      'A'..<='Z' | 'a'..<='z' | '0'..<='9' | '_' => ()
      _ => return false
    }
  }
  true
}

///|
fn type_args(
  fields : Map[String, @json.Json],
  path : String,
  depth : Int32,
) -> Result[Array[TypeExpr], SchemaError] {
  let raw = match fields.get("args") {
    Some(value) =>
      match array_of(value, "\{path}.args") {
        Ok(value) => value
        Err(err) => return Err(err)
      }
    None => []
  }
  let args : Array[TypeExpr] = []
  for index, item in raw {
    match parse_type_expr_at(item, "\{path}.args[\{index}]", depth + 1) {
      Ok(value) => args.push(value)
      Err(err) => return Err(err)
    }
  }
  Ok(args)
}

///|
/// Parses one JSON type expression with local diagnostic path. Rejects unknown
/// forms/keys, unsupported builtins, invalid arity, identity tokens and nesting
/// beyond 64 using structured SchemaError data. No input arrays are retained.
pub fn parse_type_expr(
  value : @json.Json,
  path : String,
) -> Result[TypeExpr, SchemaError] {
  parse_type_expr_at(value, path, 1)
}

///|
fn parse_type_expr_at(
  value : @json.Json,
  path : String,
  depth : Int32,
) -> Result[TypeExpr, SchemaError] {
  if depth > 64 {
    return Err(error("LimitExceeded", path, "type expression depth exceeds 64"))
  }
  let fields = match object_of(value, path) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match exact_keys(fields, path, [], ["builtin", "named", "param", "args"]) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let mut form_count = 0
  if fields.contains("builtin") {
    form_count = form_count + 1
  }
  if fields.contains("named") {
    form_count = form_count + 1
  }
  if fields.contains("param") {
    form_count = form_count + 1
  }
  if form_count != 1 {
    return Err(
      error("InvalidSchema", path, "exactly one type form is required"),
    )
  }
  if fields.contains("builtin") {
    let tag = match
      string_of(fields.get("builtin").unwrap(), "\{path}.builtin") {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    let arity = match builtin_arity(tag) {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    let args = match type_args(fields, path, depth) {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    if args.length() != arity {
      return Err(error("InvalidArity", path, "builtin arity mismatch"))
    }
    return Ok({
      form: "builtin",
      tag,
      ns: "",
      name: "",
      schema_version: 0,
      parameter: "",
      args,
    })
  }
  if fields.contains("param") {
    let parameter = match
      string_of(fields.get("param").unwrap(), "\{path}.param") {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    if !upper_token_valid(parameter) || fields.contains("args") {
      return Err(error("InvalidSchema", path, "invalid parameter"))
    }
    return Ok({
      form: "param",
      tag: "",
      ns: "",
      name: "",
      schema_version: 0,
      parameter,
      args: [],
    })
  }
  let key_fields = match
    object_of(fields.get("named").unwrap(), "\{path}.named") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match
    exact_keys(
      key_fields,
      "\{path}.named",
      ["namespace", "name", "schema_version"],
      [],
    ) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let key_ns = match
    string_of(key_fields.get("namespace").unwrap(), "\{path}.named.namespace") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if !ns_valid(key_ns) {
    return Err(
      error("InvalidSchema", "\{path}.named.namespace", "invalid namespace"),
    )
  }
  let key_name = match
    string_of(key_fields.get("name").unwrap(), "\{path}.named.name") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if !upper_token_valid(key_name) {
    return Err(error("InvalidSchema", "\{path}.named.name", "invalid name"))
  }
  let version = match
    integer_of(
      key_fields.get("schema_version").unwrap(),
      "\{path}.named.schema_version",
    ) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if version <= 0 {
    return Err(
      error(
        "InvalidSchema",
        "\{path}.named.schema_version",
        "schema_version must be positive",
      ),
    )
  }
  let args = match type_args(fields, path, depth) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  Ok({
    form: "named",
    tag: "",
    ns: key_ns,
    name: key_name,
    schema_version: version,
    parameter: "",
    args,
  })
}

///|
/// Creates a diagnostic with the supplied category, local path and safe message.
/// The source is empty until the input coordinator attaches a sanitized label.
pub fn error(code : String, path : String, message : String) -> SchemaError {
  { code, source: "", path, message, }
}

///|
fn object_of(
  value : @json.Json,
  path : String,
) -> Result[Map[String, @json.Json], SchemaError] {
  match value {
    @json.Json::Object(fields) => Ok(fields)
    _ => Err(error("InvalidSchema", path, "expected a JSON object"))
  }
}

///|
fn array_of(
  value : @json.Json,
  path : String,
) -> Result[Array[@json.Json], SchemaError] {
  match value {
    @json.Json::Array(items) => Ok(items)
    _ => Err(error("InvalidSchema", path, "expected a JSON array"))
  }
}

///|
fn exact_keys(
  fields : Map[String, @json.Json],
  path : String,
  required : Array[String],
  optional : Array[String],
) -> Result[Unit, SchemaError] {
  for key in required {
    if !fields.contains(key) {
      return Err(error("InvalidSchema", path, "missing key \{key}"))
    }
  }
  for key, _ in fields {
    if !(required.contains(key) || optional.contains(key)) {
      return Err(error("InvalidSchema", path, "unknown key \{key}"))
    }
  }
  Ok(())
}

///|
fn integer_of(value : @json.Json, path : String) -> Result[Int32, SchemaError] {
  match value {
    @json.Json::Number(number, repr~) =>
      match repr {
        Some(text) if text.contains(".") ||
          text.contains("e") ||
          text.contains("E") =>
          Err(error("InvalidSchema", path, "expected an integer"))
        _ if number != number.to_int().to_double() =>
          Err(error("InvalidSchema", path, "expected an integer"))
        _ if number < 0.0 || number > MAX_SCHEMA_VERSION.to_double() =>
          Err(error("InvalidSchema", path, "integer out of range"))
        _ => Ok(number.to_int())
      }
    _ => Err(error("InvalidSchema", path, "expected an integer"))
  }
}

///|
fn string_of(value : @json.Json, path : String) -> Result[String, SchemaError] {
  match value {
    @json.Json::String(text) => Ok(text)
    _ => Err(error("InvalidSchema", path, "expected a string"))
  }
}

///|
fn ns_valid(name : String) -> Bool {
  let segments = name.split(".").collect()
  if segments.is_empty() {
    return false
  }
  for segment in segments {
    if segment.is_empty() {
      return false
    }
    let chars = segment.iter().collect()
    match chars[0] {
      'a'..<='z' => ()
      _ => return false
    }
    for ch in chars {
      match ch {
        'a'..<='z' | '0'..<='9' | '_' => ()
        _ => return false
      }
    }
  }
  true
}

///|
fn lower_token_valid(name : String) -> Bool {
  if is_keyword(name) {
    return false
  }
  let chars = name.iter().collect()
  if chars.is_empty() {
    return false
  }
  match chars[0] {
    'a'..<='z' => ()
    _ => return false
  }
  for ch in chars {
    match ch {
      'A'..<='Z' | 'a'..<='z' | '0'..<='9' | '_' => ()
      _ => return false
    }
  }
  true
}

///|
fn bool_field(
  fields : Map[String, @json.Json],
  key : String,
  path : String,
) -> Result[Bool, SchemaError] {
  match fields.get(key) {
    None => Ok(false)
    Some(@json.Json::True) => Ok(true)
    Some(@json.Json::False) => Ok(false)
    Some(_) => Err(error("InvalidSchema", path, "expected a boolean"))
  }
}

///|
fn validate_type_params(
  expr : TypeExpr,
  parameters : Array[String],
  path : String,
) -> Result[Unit, SchemaError] {
  if expr.form == "param" && !parameters.contains(expr.parameter) {
    return Err(
      error("InvalidSchema", path, "unbound parameter \{expr.parameter}"),
    )
  }
  for index, arg in expr.args {
    match validate_type_params(arg, parameters, "\{path}.args[\{index}]") {
      Ok(_) => ()
      Err(err) => return Err(err)
    }
  }
  Ok(())
}

///|
fn validate_field_params(
  field : FieldExpr,
  parameters : Array[String],
  path : String,
) -> Result[Unit, SchemaError] {
  validate_type_params(field.type_expr, parameters, "\{path}.type")
}

///|
fn validate_case_params(
  case : CaseExpr,
  parameters : Array[String],
  path : String,
) -> Result[Unit, SchemaError] {
  match case.payload {
    Unit => Ok(())
    Tuple(items) => {
      for index, item in items {
        match
          validate_type_params(item, parameters, "\{path}.items[\{index}]") {
          Ok(_) => ()
          Err(err) => return Err(err)
        }
      }
      Ok(())
    }
    Named(fields) => {
      for index, field in fields {
        match
          validate_type_params(
            field.type_expr,
            parameters,
            "\{path}.fields[\{index}].type",
          ) {
          Ok(_) => ()
          Err(err) => return Err(err)
        }
      }
      Ok(())
    }
  }
}

///|
/// Parses one struct field JSON with a local path. Validates positive integer id,
/// source name, type expression and optional Boolean reflect (default false).
/// Malformed values return a category/path diagnostic without mutating the input.
pub fn parse_field_expr(
  value : @json.Json,
  path : String,
) -> Result[FieldExpr, SchemaError] {
  let fields = match object_of(value, path) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match exact_keys(fields, path, ["id", "name", "type"], ["reflect"]) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let id = match integer_of(fields.get("id").unwrap(), "\{path}.id") {
    Ok(value) if value > 0 => value
    Ok(_) =>
      return Err(
        error("InvalidSchema", "\{path}.id", "field id must be positive"),
      )
    Err(err) => return Err(err)
  }
  let name = match string_of(fields.get("name").unwrap(), "\{path}.name") {
    Ok(value) if lower_token_valid(value) => value
    Ok(_) =>
      return Err(error("InvalidSchema", "\{path}.name", "invalid field name"))
    Err(err) => return Err(err)
  }
  let type_expr = match
    parse_type_expr(fields.get("type").unwrap(), "\{path}.type") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  let reflect = match bool_field(fields, "reflect", "\{path}.reflect") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  Ok({ id, name, type_expr, reflect, })
}

///|
fn parse_payload_field_expr(
  value : @json.Json,
  path : String,
) -> Result[PayloadFieldExpr, SchemaError] {
  let field = match parse_field_expr(value, path) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  Ok({
    id: field.id,
    name: field.name,
    type_expr: field.type_expr,
    reflect: field.reflect,
  })
}

///|
/// Parses unit, ordered tuple or named payload JSON at path. Rejects empty
/// non-unit payloads, duplicate ids/names and unknown keys with local diagnostics.
pub fn parse_payload_expr(
  value : @json.Json,
  path : String,
) -> Result[PayloadExpr, SchemaError] {
  let fields = match object_of(value, path) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match exact_keys(fields, path, ["kind"], ["items", "fields"]) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let kind = match string_of(fields.get("kind").unwrap(), "\{path}.kind") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if kind == "unit" {
    match exact_keys(fields, path, ["kind"], []) {
      Err(err) => return Err(err)
      Ok(_) => return Ok(Unit)
    }
  }
  if kind == "tuple" {
    match exact_keys(fields, path, ["kind", "items"], []) {
      Err(err) => return Err(err)
      Ok(_) => ()
    }
    let raw = match array_of(fields.get("items").unwrap(), "\{path}.items") {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    if raw.is_empty() {
      return Err(
        error("InvalidSchema", "\{path}.items", "tuple payload cannot be empty"),
      )
    }
    let items : Array[TypeExpr] = []
    for index, item in raw {
      match parse_type_expr(item, "\{path}.items[\{index}]") {
        Ok(value) => items.push(value)
        Err(err) => return Err(err)
      }
    }
    return Ok(Tuple(items))
  }
  if kind == "named" {
    match exact_keys(fields, path, ["kind", "fields"], []) {
      Err(err) => return Err(err)
      Ok(_) => ()
    }
    let raw = match array_of(fields.get("fields").unwrap(), "\{path}.fields") {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    let items : Array[PayloadFieldExpr] = []
    let ids : Map[Int32, Unit] = Map([])
    let names : Map[String, Unit] = Map([])
    for index, item in raw {
      match parse_payload_field_expr(item, "\{path}.fields[\{index}]") {
        Ok(value) => {
          if ids.contains(value.id) || names.contains(value.name) {
            return Err(
              error(
                "DuplicateMember",
                "\{path}.fields[\{index}]",
                "duplicate field",
              ),
            )
          }
          ids.set(value.id, ())
          names.set(value.name, ())
          items.push(value)
        }
        Err(err) => return Err(err)
      }
    }
    return Ok(Named(items))
  }
  Err(error("InvalidSchema", "\{path}.kind", "unknown payload kind"))
}

///|
/// Parses an enum case at path, checking positive id, constructor name, payload
/// shape and optional reflect authorization. Failure leaves input JSON unchanged.
pub fn parse_case_expr(
  value : @json.Json,
  path : String,
) -> Result[CaseExpr, SchemaError] {
  let fields = match object_of(value, path) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match exact_keys(fields, path, ["id", "name", "payload"], ["reflect"]) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let id = match integer_of(fields.get("id").unwrap(), "\{path}.id") {
    Ok(value) if value > 0 => value
    Ok(_) =>
      return Err(
        error("InvalidSchema", "\{path}.id", "case id must be positive"),
      )
    Err(err) => return Err(err)
  }
  let name = match string_of(fields.get("name").unwrap(), "\{path}.name") {
    Ok(value) if upper_token_valid(value) => value
    Ok(_) =>
      return Err(error("InvalidSchema", "\{path}.name", "invalid case name"))
    Err(err) => return Err(err)
  }
  let payload = match
    parse_payload_expr(fields.get("payload").unwrap(), "\{path}.payload") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  let reflect = match bool_field(fields, "reflect", "\{path}.reflect") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  Ok({ id, name, payload, reflect, })
}

///|
/// Parses a schema-owned declaration in namespace ns at the local path. Validates
/// kind, identity, parameters, members and duplicate member ids/names; returns
/// structured errors before instantiation and does not retain JSON containers.
pub fn parse_declaration_expr(
  value : @json.Json,
  ns : String,
  path : String,
) -> Result[DeclarationExpr, SchemaError] {
  let fields = match object_of(value, path) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match
    exact_keys(fields, path, ["name", "schema_version", "parameters", "kind"], [
      "fields", "cases",
    ]) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let name = match string_of(fields.get("name").unwrap(), "\{path}.name") {
    Ok(value) if upper_token_valid(value) => value
    Ok(_) =>
      return Err(
        error("InvalidSchema", "\{path}.name", "invalid declaration name"),
      )
    Err(err) => return Err(err)
  }
  let schema_version = match
    integer_of(fields.get("schema_version").unwrap(), "\{path}.schema_version") {
    Ok(value) if value > 0 => value
    Ok(_) =>
      return Err(
        error(
          "InvalidSchema",
          "\{path}.schema_version",
          "schema_version must be positive",
        ),
      )
    Err(err) => return Err(err)
  }
  let raw_parameters = match
    array_of(fields.get("parameters").unwrap(), "\{path}.parameters") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  let parameters : Array[String] = []
  for index, parameter in raw_parameters {
    match string_of(parameter, "\{path}.parameters[\{index}]") {
      Ok(value) if upper_token_valid(value) =>
        if parameters.contains(value) {
          return Err(
            error(
              "InvalidSchema",
              "\{path}.parameters[\{index}]",
              "duplicate parameter",
            ),
          )
        } else {
          parameters.push(value)
        }
      Ok(_) =>
        return Err(
          error(
            "InvalidSchema",
            "\{path}.parameters[\{index}]",
            "invalid parameter",
          ),
        )
      Err(err) => return Err(err)
    }
  }
  let kind = match string_of(fields.get("kind").unwrap(), "\{path}.kind") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if kind == "struct" {
    match
      exact_keys(
        fields,
        path,
        ["name", "schema_version", "parameters", "kind", "fields"],
        [],
      ) {
      Err(err) => return Err(err)
      Ok(_) => ()
    }
    let raw_fields = match
      array_of(fields.get("fields").unwrap(), "\{path}.fields") {
      Ok(value) => value
      Err(err) => return Err(err)
    }
    let parsed : Array[FieldExpr] = []
    let ids : Map[Int32, Unit] = Map([])
    let names : Map[String, Unit] = Map([])
    for index, item in raw_fields {
      match parse_field_expr(item, "\{path}.fields[\{index}]") {
        Ok(field) => {
          if ids.contains(field.id) || names.contains(field.name) {
            return Err(
              error(
                "DuplicateMember",
                "\{path}.fields[\{index}]",
                "duplicate field",
              ),
            )
          }
          ids.set(field.id, ())
          names.set(field.name, ())
          match
            validate_field_params(field, parameters, "\{path}.fields[\{index}]") {
            Ok(_) => ()
            Err(err) => return Err(err)
          }
          parsed.push(field)
        }
        Err(err) => return Err(err)
      }
    }
    return Ok({
      source: "",
      path,
      ns,
      name,
      schema_version,
      parameters,
      kind,
      fields: parsed,
      cases: [],
    })
  }
  if kind == "enum" {
    match
      exact_keys(
        fields,
        path,
        ["name", "schema_version", "parameters", "kind", "cases"],
        [],
      ) {
      Err(err) => return Err(err)
      Ok(_) => ()
    }
    let raw_cases = match
      array_of(fields.get("cases").unwrap(), "\{path}.cases") {
      Ok(value) if value.is_empty() =>
        return Err(
          error("InvalidSchema", "\{path}.cases", "enum cases cannot be empty"),
        )
      Ok(value) => value
      Err(err) => return Err(err)
    }
    let parsed : Array[CaseExpr] = []
    let ids : Map[Int32, Unit] = Map([])
    let names : Map[String, Unit] = Map([])
    for index, item in raw_cases {
      match parse_case_expr(item, "\{path}.cases[\{index}]") {
        Ok(case) => {
          if ids.contains(case.id) || names.contains(case.name) {
            return Err(
              error(
                "DuplicateMember",
                "\{path}.cases[\{index}]",
                "duplicate case",
              ),
            )
          }
          ids.set(case.id, ())
          names.set(case.name, ())
          match
            validate_case_params(case, parameters, "\{path}.cases[\{index}]") {
            Ok(_) => ()
            Err(err) => return Err(err)
          }
          parsed.push(case)
        }
        Err(err) => return Err(err)
      }
    }
    return Ok({
      source: "",
      path,
      ns,
      name,
      schema_version,
      parameters,
      kind,
      fields: [],
      cases: parsed,
    })
  }
  Err(error("InvalidSchema", "\{path}.kind", "unknown declaration kind"))
}

///|
/// One parsed input: source is a safe relative label, ns the default namespace,
/// declarations retain input member order, and roots may be empty until merging.
/// The arrays are internal working data, not a public stable import API.
pub struct ParsedSchema {
  source : String
  ns : String
  declarations : Array[DeclarationExpr]
  roots : Array[TypeExpr]
}

///|
/// Parses strict format-version-1 JSON without filesystem access. Duplicate keys,
/// unknown fields, noninteger identity numbers, malformed identifiers and invalid
/// members return structured local errors. Empty per-file roots are accepted.
#warnings("-deprecated-alert_visibility")
pub fn parse_schema(text : String) -> Result[ParsedSchema, SchemaError] {
  let json = @json.parse(
    text,
    max_nesting_depth=512,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    @json.DepthLimitExceeded =>
      return Err(error("LimitExceeded", "", "JSON nesting exceeds 512"))
    _ => return Err(error("InvalidSchema", "", "invalid JSON"))
  }
  let fields = match object_of(json, "") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  match
    exact_keys(
      fields,
      "",
      ["format_version", "namespace", "declarations", "roots"],
      [],
    ) {
    Err(err) => return Err(err)
    Ok(_) => ()
  }
  let version_value = match
    integer_of(fields.get("format_version").unwrap(), "format_version") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if version_value != 1 {
    return Err(
      error("InvalidSchema", "format_version", "unsupported format_version"),
    )
  }
  let schema_namespace = match
    string_of(fields.get("namespace").unwrap(), "namespace") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if !ns_valid(schema_namespace) {
    return Err(error("InvalidSchema", "namespace", "invalid namespace"))
  }
  let declarations = match
    array_of(fields.get("declarations").unwrap(), "declarations") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  if declarations.length() > MAX_DECLARATIONS {
    return Err(
      error("LimitExceeded", "declarations", "declaration limit exceeded"),
    )
  }
  let parsed_declarations : Array[DeclarationExpr] = []
  let declaration_keys : Map[String, Unit] = Map([])
  for index, declaration in declarations {
    match
      parse_declaration_expr(
        declaration,
        schema_namespace,
        "declarations[\{index}]",
      ) {
      Ok(value) => {
        let key = "\{schema_namespace}:\{value.name}:\{value.schema_version.to_string()}"
        if declaration_keys.contains(key) {
          return Err(
            error(
              "DescriptorConflict",
              "declarations[\{index}]",
              "duplicate declaration",
            ),
          )
        }
        declaration_keys.set(key, ())
        parsed_declarations.push(value)
      }
      Err(err) => return Err(err)
    }
  }
  let roots = match array_of(fields.get("roots").unwrap(), "roots") {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  let parsed_roots : Array[TypeExpr] = []
  for index, root in roots {
    match parse_type_expr(root, "roots[\{index}]") {
      Ok(expr) => {
        match validate_type_params(expr, [], "roots[\{index}]") {
          Ok(_) => ()
          Err(err) => return Err(err)
        }
        parsed_roots.push(expr)
      }
      Err(err) => return Err(err)
    }
  }
  Ok({
    source: "",
    ns: schema_namespace,
    declarations: parsed_declarations,
    roots: parsed_roots,
  })
}

///|
/// Merged validated inputs. declarations and roots retain input order; sources
/// maps declaration identity to relative origin, while root_sources/root_paths
/// align with roots for local diagnostics. Arrays/maps must not be mutated by readers.
pub struct SchemaSet {
  sources : Map[String, String]
  root_sources : Array[String]
  root_paths : Array[String]
  declarations : Array[DeclarationExpr]
  roots : Array[TypeExpr]
}

///|
fn declaration_key(declaration : DeclarationExpr) -> String {
  "\{declaration.ns}:\{declaration.name}:\{declaration.schema_version.to_string()}"
}

///|
fn validate_type_references(
  expr : TypeExpr,
  parameters : Array[String],
  declarations : Map[String, DeclarationExpr],
  path : String,
) -> Result[Unit, SchemaError] {
  if expr.form == "param" {
    if !parameters.contains(expr.parameter) {
      return Err(
        error("InvalidSchema", path, "unbound parameter \{expr.parameter}"),
      )
    }
    return Ok(())
  }
  for index, arg in expr.args {
    match
      validate_type_references(
        arg,
        parameters,
        declarations,
        "\{path}.args[\{index}]",
      ) {
      Ok(_) => ()
      Err(err) => return Err(err)
    }
  }
  if expr.form == "named" {
    let key = "\{expr.ns}:\{expr.name}:\{expr.schema_version.to_string()}"
    let declaration = match declarations.get(key) {
      Some(value) => value
      None =>
        return Err(
          error("UnresolvedType", path, "unresolved named type \{expr.name}"),
        )
    }
    if expr.args.length() != declaration.parameters.length() {
      return Err(error("InvalidArity", path, "named arity mismatch"))
    }
  }
  Ok(())
}

///|
/// Validates all member and root references against merged declarations, including
/// unbound parameters and generic arity. Returns the originating safe source and
/// local path on failure; reads but never modifies the supplied working graph.
pub fn validate_schema_set(schema : SchemaSet) -> Result[Unit, SchemaError] {
  let declarations : Map[String, DeclarationExpr] = Map([])
  for declaration in schema.declarations {
    declarations.set(declaration_key(declaration), declaration)
  }
  for declaration in schema.declarations {
    for index, field in declaration.fields {
      match
        validate_type_references(
          field.type_expr,
          declaration.parameters,
          declarations,
          "\{declaration.path}.fields[\{index}].type",
        ) {
        Ok(_) => ()
        Err(err) =>
          return Err(
            err.with_source(
              schema.sources.get(declaration_key(declaration)).unwrap_or(""),
            ),
          )
      }
    }
    for case_index, case in declaration.cases {
      match case.payload {
        Unit => ()
        Tuple(items) =>
          for index, item in items {
            match
              validate_type_references(
                item,
                declaration.parameters,
                declarations,
                "\{declaration.path}.cases[\{case_index}].payload.items[\{index}]",
              ) {
              Ok(_) => ()
              Err(err) =>
                return Err(
                  err.with_source(
                    schema.sources
                    .get(declaration_key(declaration))
                    .unwrap_or(""),
                  ),
                )
            }
          }
        Named(fields) =>
          for index, field in fields {
            match
              validate_type_references(
                field.type_expr,
                declaration.parameters,
                declarations,
                "\{declaration.path}.cases[\{case_index}].payload.fields[\{index}].type",
              ) {
              Ok(_) => ()
              Err(err) =>
                return Err(
                  err.with_source(
                    schema.sources
                    .get(declaration_key(declaration))
                    .unwrap_or(""),
                  ),
                )
            }
          }
      }
    }
  }
  for index, root in schema.roots {
    match
      validate_type_references(root, [], declarations, schema.root_paths[index]) {
      Ok(_) => ()
      Err(err) => return Err(err.with_source(schema.root_sources[index]))
    }
  }
  Ok(())
}

///|
/// Merges parsed inputs, requiring a nonempty combined root list and at most
/// 10,000 declarations. Duplicate TypeKeys return DescriptorConflict; unresolved
/// references and invalid arity preserve local origins. No input collection is mutated.
pub fn merge_schemas(
  schemas : Array[ParsedSchema],
) -> Result[SchemaSet, SchemaError] {
  let declarations : Array[DeclarationExpr] = []
  let roots : Array[TypeExpr] = []
  let sources : Map[String, String] = Map([])
  let root_sources : Array[String] = []
  let root_paths : Array[String] = []
  let seen : Map[String, Unit] = Map([])
  for schema in schemas {
    for declaration in schema.declarations {
      let key = declaration_key(declaration)
      if seen.contains(key) {
        return Err(
          error(
            "DescriptorConflict",
            "declarations",
            "duplicate declaration \{key}",
          ).with_source(schema.source),
        )
      }
      sources.set(key, schema.source)
      seen.set(key, ())
      if declarations.length() >= MAX_DECLARATIONS {
        return Err(
          error("LimitExceeded", "declarations", "declaration limit exceeded"),
        )
      }
      declarations.push(declaration)
    }
    for index, root in schema.roots {
      roots.push(root)
      root_sources.push(schema.source)
      root_paths.push("roots[\{index}]")
    }
  }
  if roots.is_empty() {
    return Err(error("InvalidSchema", "roots", "at least one root is required"))
  }
  let result = { declarations, roots, sources, root_sources, root_paths, }
  match validate_schema_set(result) {
    Ok(_) => Ok(result)
    Err(err) => Err(err)
  }
}

///|
/// Maximum aggregate size of schema inputs in bytes, inclusive (8 MiB).
pub const MAX_INPUT_BYTES : Int32 = 8388608

///|
/// Adds a safe input label to an error without changing its code or schema path.
pub fn SchemaError::with_source(
  self : SchemaError,
  source : String,
) -> SchemaError {
  { code: self.code, source, path: self.path, message: self.message, }
}

///|
/// Parses one schema and records its relative diagnostic source.
/// The source must be a sanitized relative label, not an absolute user path.
pub fn parse_schema_source(
  text : String,
  source : String,
) -> Result[ParsedSchema, SchemaError] {
  match parse_schema(text) {
    Ok(schema) => {
      let declarations = schema.declarations.map(fn(d) {
        {
          source,
          path: d.path,
          ns: d.ns,
          name: d.name,
          schema_version: d.schema_version,
          parameters: d.parameters,
          kind: d.kind,
          fields: d.fields,
          cases: d.cases,
        }
      })
      Ok({ ns: schema.ns, declarations, roots: schema.roots, source, })
    }
    Err(err) => Err(err.with_source(source))
  }
}
