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
struct Value {
  payload : ScalarPayload
}

///|
pub fn Value::unit() -> Value {
  { payload: ScalarUnit, }
}

///|
pub fn Value::bool(value : Bool) -> Value {
  { payload: ScalarBool(value), }
}

///|
pub fn Value::int(value : Int32) -> Value {
  { payload: ScalarInt(value), }
}

///|
pub fn Value::int64(value : Int64) -> Value {
  { payload: ScalarInt64(value), }
}

///|
pub fn Value::double(value : Double) -> Value {
  { payload: ScalarDouble(value), }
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
  Ok({ payload: ScalarString(value), })
}

///|
pub fn Value::type_ref(self : Value) -> TypeRef {
  let tag = match self.payload {
    ScalarUnit => BuiltinTag::Unit
    ScalarBool(_) => BuiltinTag::Bool
    ScalarInt(_) => BuiltinTag::Int
    ScalarInt64(_) => BuiltinTag::Int64
    ScalarDouble(_) => BuiltinTag::Double
    ScalarString(_) => BuiltinTag::String
  }
  // These fixed tags always have arity zero; no caller-supplied identity.
  TypeRef::builtin(tag, []).unwrap()
}

///|
pub fn Value::kind(_self : Value) -> TypeKind {
  TypeKind::Scalar
}

///|
pub fn Value::as_unit(self : Value) -> Result[Unit, ReflectError] {
  match self.payload {
    ScalarUnit => Ok(())
    _ => Err(ReflectError::new(TypeMismatch, []))
  }
}

///|
pub fn Value::as_bool(self : Value) -> Result[Bool, ReflectError] {
  match self.payload {
    ScalarBool(value) => Ok(value)
    _ => Err(ReflectError::new(TypeMismatch, []))
  }
}

///|
pub fn Value::as_int(self : Value) -> Result[Int32, ReflectError] {
  match self.payload {
    ScalarInt(value) => Ok(value)
    _ => Err(ReflectError::new(TypeMismatch, []))
  }
}

///|
pub fn Value::as_int64(self : Value) -> Result[Int64, ReflectError] {
  match self.payload {
    ScalarInt64(value) => Ok(value)
    _ => Err(ReflectError::new(TypeMismatch, []))
  }
}

///|
pub fn Value::as_double(self : Value) -> Result[Double, ReflectError] {
  match self.payload {
    ScalarDouble(value) => Ok(value)
    _ => Err(ReflectError::new(TypeMismatch, []))
  }
}

///|
pub fn Value::as_string(self : Value) -> Result[String, ReflectError] {
  match self.payload {
    ScalarString(value) => Ok(value)
    _ => Err(ReflectError::new(TypeMismatch, []))
  }
}
