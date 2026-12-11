///|
/// Collected process exit code, decoded diagnostics, and exact stdout/stderr bytes.
/// Read-only fields preserve the complete combined process output.
pub struct CommandResult {
  code : Int32
  output : String
  bytes : Bytes
}

///|
/// Runs argv in the given directory with a ten-minute deadline and a 64 MiB output bound. Returns code 127 on process errors; combines stdout/stderr and retains exact bytes.
pub async fn command(
  cwd : String,
  args : Array[String],
  overrides~ : Map[String, String] = Map([]),
) -> CommandResult {
  if args.is_empty() {
    return { code: 127, output: "empty command", bytes: b"empty command", }
  }
  let rest : Array[String] = []
  for i = 1; i < args.length(); i = i + 1 {
    rest.push(args[i])
  }
  try {
    let environment = @env.get_env_vars()
    match @env.get_env_var("MOONREFLECT_TOOLCHAIN_BIN") {
      Some(bin) =>
        environment.set(
          "PATH",
          bin +
          @path.delimiter.to_string() +
          @env.get_env_var("PATH").unwrap_or(""),
        )
      None => ()
    }
    for key, value in overrides {
      environment.set(key, value)
    }
    let result = @async.with_timeout(600000, async fn() {
      @process.run(
        args[0],
        rest[:],
        cwd~,
        stdout=Collect,
        stderr=DuplicateStdout,
        inherit_env=false,
        extra_env=environment,
        cancel_handler=@process.hard_cancel(),
        accepted_exit_code=fn(_) { true },
      )
    })
    let bytes = result.stdout_binary()
    if bytes.length() > 67108864 {
      {
        code: 125,
        output: "command output exceeded 64 MiB evidence limit",
        bytes: b"command output exceeded 64 MiB evidence limit",
      }
    } else {
      { code: result.exit_code, output: @utf8.decode_lossy(bytes[:]), bytes, }
    }
  } catch {
    err => {
      let output = "process failed: " + err.to_string()
      { code: 127, output, bytes: @utf8.encode(output), }
    }
  }
}

///|
/// Parses nonempty ASCII digits into a nonnegative Int32. Returns None for signs, other characters, or values above 2147483647.
pub fn parse_decimal(text : StringView) -> Int32? {
  if text.is_empty() {
    return None
  }
  let mut n = 0
  for c in text {
    if c < '0' || c > '9' {
      return None
    }
    let digit = c.to_int() - '0'.to_int()
    if n > 214748364 || (n == 214748364 && digit > 7) {
      return None
    }
    n = n * 10 + digit
  }
  Some(n)
}

///|
/// Sums Moon test summary lines without overflow. The boolean is true only with at least one positive total, all tests passed, zero failures, and valid integer summaries.
pub fn test_counts(output : String) -> (Int32, Bool) {
  let mut total = 0
  let mut valid = true
  let mut seen = false
  for line in output.split("\n") {
    let text = line.to_owned()
    if text.has_prefix("Total tests: ") {
      let parts = text.split(",").collect()
      if parts.length() != 3 {
        return (0, false)
      }
      let numbers : Array[Int32] = []
      for part in parts {
        let pair = part.to_owned().split(":").collect()
        if pair.length() != 2 {
          return (0, false)
        }
        let value = pair[1].to_owned().trim(chars=" .\r\t")
        match parse_decimal(value) {
          Some(n) => numbers.push(n)
          None => return (0, false)
        }
      }
      seen = true
      if total > 2147483647 - numbers[0] {
        return (0, false)
      }
      total = total + numbers[0]
      valid = valid && numbers[0] == numbers[1] && numbers[2] == 0
    }
  }
  (total, seen && valid && total > 0)
}

///|
/// Builds a JSON object from ordered key/value entries; duplicate keys keep the last value. Values are retained, so callers treat nested containers as read-only.
pub fn json_object(entries : Array[(String, @json.Json)]) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  for entry in entries {
    map.set(entry.0, entry.1)
  }
  @json.Json::object(map)
}

///|
/// Builds a fresh JSON array of string values without retaining the input array.
pub fn strings_json(values : Array[String]) -> @json.Json {
  @json.Json::array(values.map(fn(s) { @json.Json::string(s) }))
}

///|
/// Wraps immutable text as a JSON string.
pub fn json_string(value : String) -> @json.Json {
  @json.Json::string(value)
}

///|
/// Converts an Int32 to its exact JSON numeric value.
pub fn json_int(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
/// Matches literal alternatives separated by |, with ordered arbitrary-text spans spelled [\\s\\S]*. Supports escaped brackets and dots; rejects other supported-pattern metacharacters instead of silently broadening them.
pub fn diagnostic_matches(pattern : String, output : String) -> Bool {
  // The frozen manifests use literal alternatives and ordered any-text spans.
  // Reject every unknown regex metacharacter rather than accepting it loosely.
  for alternative in pattern.split("|") {
    let mut rest = output
    let mut matched = true
    for token in alternative.to_owned().split("[\\s\\S]*") {
      let literal = token
        .to_owned()
        .replace_all(old="\\[", new="[")
        .replace_all(old="\\]", new="]")
        .replace_all(old="\\.", new=".")
      if literal.contains("\\") ||
        literal.contains("*") ||
        literal.contains("+") ||
        literal.contains("?") {
        matched = false
        break
      }
      match rest.find(literal) {
        Some(index) => rest = rest[index + literal.length():].to_owned()
        None => {
          matched = false
          break
        }
      }
    }
    if matched {
      return true
    }
  }
  false
}
