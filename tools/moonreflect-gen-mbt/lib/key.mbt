///|
pub fn hex_of_char(ch : Char) -> String {
  let code = ch.to_int()
  let digits = "0123456789abcdef"
  let a = code / 16 % 16
  let b = code % 16
  digits[a].to_string() + digits[b].to_string()
}

///|
/// Identifier-safe injective encoding: every char becomes exactly 4 lowercase
/// hex digits. Schema input is bounded to small tokens, so this is cheap and it
/// never emits punctuation that could break a generated MoonBit identifier.
pub fn encode_name(name : String) -> String {
  let parts : Array[String] = []
  for ch in name {
    let code = ch.to_int()
    let d3 = code / 4096 % 16
    let d2 = code / 256 % 16
    let d1 = code / 16 % 16
    let d0 = code % 16
    let digits = "0123456789abcdef"
    parts.push(digits[d3].to_string())
    parts.push(digits[d2].to_string())
    parts.push(digits[d1].to_string())
    parts.push(digits[d0].to_string())
  }
  parts.join("")
}

///|
pub fn type_ref_key(value : TypeRef) -> String {
  let parts : Array[String] = []
  if value.form == "builtin" {
    parts.push("B" + encode_name(value.tag))
  } else {
    parts.push(
      "N" +
      encode_name(value.ns) +
      "n" +
      encode_name(value.name) +
      "v" +
      value.schema_version.to_string(),
    )
  }
  for arg in value.args {
    parts.push("A" + type_ref_key(arg) + "E")
  }
  parts.join("")
}

///|
pub fn ref_fn_of(value : TypeRef) -> String {
  "ref_" + type_ref_key(value)
}

///|
pub fn desc_fn_of(value : TypeRef) -> String {
  "desc_" + type_ref_key(value)
}
