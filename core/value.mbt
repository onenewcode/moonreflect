///|
/// Private payload: scalar factories determine identity without caller input.
priv enum ScalarPayload {
  ScalarUnit
  ScalarBool(Bool)
  ScalarInt(Int32)
  ScalarInt64(Int64)
  ScalarDouble(Double)
  ScalarString(String)
}

///|

///|
/// The enum payload shape is kept private so callers can only create it through
/// the descriptor-checked constructors below.
priv enum EnumValuePayload {
  EnumUnit
  EnumTuple(Array[Value])
  EnumNamed(Array[(Int32, Value)])
}

///|
priv enum ValuePayload {
  Scalar(ScalarPayload)
  Structure(Array[(Int32, Value)])
  Enumeration(Int32, EnumValuePayload)
  ArrayItems(Array[Value])
  OptionNone
  OptionSome(Value)
  ResultOk(Value)
  ResultErr(Value)
}

///|
struct Value {
  type_ref_value : TypeRef
  payload : ValuePayload
  node_count_value : Int32
  depth_value : Int32
}

///|
fn scalar_value(tag : BuiltinTag, payload : ScalarPayload) -> Value {
  let type_ref = TypeRef::builtin(tag, []).unwrap()
  {
    type_ref_value: type_ref,
    payload: Scalar(payload),
    node_count_value: 1,
    depth_value: 0,
  }
}

///|
pub fn Value::unit() -> Value {
  scalar_value(Unit, ScalarUnit)
}

///|
pub fn Value::bool(value : Bool) -> Value {
  scalar_value(Bool, ScalarBool(value))
}

///|
pub fn Value::int(value : Int32) -> Value {
  scalar_value(Int, ScalarInt(value))
}

///|
pub fn Value::int64(value : Int64) -> Value {
  scalar_value(Int64, ScalarInt64(value))
}

///|
pub fn Value::double(value : Double) -> Value {
  scalar_value(Double, ScalarDouble(value))
}

///|
/// Scan code points without allocating an encoded buffer. Explicit iter handles
/// lone UTF-16 surrogates as single values, budgeted at replacement width (3).
pub fn Value::string(value : String) -> Result[Value, ReflectError] {
  let mut remaining = 1048576
  for character in value.iter() {
    let code = character.to_int()
    let width = if code <= 0x7f {
      1
    } else if code <= 0x7ff {
      2
    } else if code <= 0xffff {
      3
    } else {
      4
    }
    if width > remaining {
      return Err(ReflectError::new(LimitExceeded, []))
    }
    remaining = remaining - width
  }
  let type_ref = TypeRef::builtin(String, []).unwrap()
  Ok({
    type_ref_value: type_ref,
    payload: Scalar(ScalarString(value)),
    node_count_value: 1,
    depth_value: 0,
  })
}

///|
pub fn Value::type_ref(self : Value) -> TypeRef {
  self.type_ref_value
}

///|
pub fn Value::kind(self : Value) -> TypeKind {
  match self.payload {
    Scalar(_) => Scalar
    Structure(_) => Struct
    Enumeration(_, _) => Enum
    ArrayItems(_) => Array
    OptionNone | OptionSome(_) => Option
    ResultOk(_) | ResultErr(_) => Result
  }
}

///|
pub fn Value::as_unit(self : Value) -> Result[Unit, ReflectError] {
  match self.payload {
    Scalar(ScalarUnit) => Ok(())
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn Value::as_bool(self : Value) -> Result[Bool, ReflectError] {
  match self.payload {
    Scalar(ScalarBool(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn Value::as_int(self : Value) -> Result[Int32, ReflectError] {
  match self.payload {
    Scalar(ScalarInt(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn Value::as_int64(self : Value) -> Result[Int64, ReflectError] {
  match self.payload {
    Scalar(ScalarInt64(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn Value::as_double(self : Value) -> Result[Double, ReflectError] {
  match self.payload {
    Scalar(ScalarDouble(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn Value::as_string(self : Value) -> Result[String, ReflectError] {
  match self.payload {
    Scalar(ScalarString(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}
