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
/// The enum payload shape is kept private so callers can only create it through
/// the descriptor-checked constructors below.
priv enum EnumValuePayload {
  EnumUnit
  EnumTuple(ReadOnlyArray[Value])
  EnumNamed(ReadOnlyArray[(Int32, Value)])
}

///|
priv enum ValuePayload {
  Scalar(ScalarPayload)
  Structure(ReadOnlyArray[(Int32, Value)])
  Enumeration(Int32, EnumValuePayload)
  ArrayItems(ReadOnlyArray[Value])
  OptionNone
  OptionSome(Value)
  ResultOk(Value)
  ResultErr(Value)
}

///|
/// Opaque, recursively immutable value snapshot. It stores neither source
/// objects nor getters. Controlled factories fix identity and copy collections;
/// queries return immutable children or fresh arrays. The fixed inclusive bounds
/// are depth 64 (root 0), 100000 logical nodes including root, 10000 repeated
/// children per node, and 1048576 UTF-8 bytes per string. Shared children count
/// once per occurrence, not once per allocation. No Eq or serialization contract
/// is exported. Factory validity alone does not establish agreement with a
/// registry or a source projection; use typed `access.snapshot` for that workflow.
struct Value {
  type_ref_value : TypeRef
  payload : ValuePayload
  node_count_value : Int32
  depth_value : Int32
}

///|
fn store_value(
  type_ref : TypeRef,
  payload : ValuePayload,
  nodes : Int32,
  depth : Int32,
) -> Value where {
  proof_ensure: result => stored_value(result, type_ref, payload, nodes, depth),
} {
  {
    type_ref_value: type_ref,
    payload,
    node_count_value: nodes,
    depth_value: depth,
  }
}

///|
fn scalar_tag(
  payload : ScalarPayload,
) -> BuiltinTag where {
  proof_ensure: result => scalar_identity(payload, result),
} {
  match payload {
    ScalarUnit => Unit
    ScalarBool(_) => Bool
    ScalarInt(_) => Int
    ScalarInt64(_) => Int64
    ScalarDouble(_) => Double
    ScalarString(_) => String
  }
}

///|
fn scalar_value(payload : ScalarPayload) -> Value {
  let type_ref = TypeRef::builtin(scalar_tag(payload), []).unwrap()
  store_value(type_ref, Scalar(payload), 1, 0)
}

///|
/// Create the builtin Unit value: one node, depth 0. Unit is not a missing field.
pub fn Value::unit() -> Value {
  scalar_value(ScalarUnit)
}

///|
/// Store the given Bool under builtin Bool identity, with one node and depth 0.
pub fn Value::bool(value : Bool) -> Value {
  scalar_value(ScalarBool(value))
}

///|
/// Store the full Int32 value under builtin Int identity without conversion.
pub fn Value::int(value : Int32) -> Value {
  scalar_value(ScalarInt(value))
}

///|
/// Store Int64 exactly, including values beyond 2^53; no Double/JS Number
/// conversion occurs. The result is one builtin Int64 node at depth 0.
pub fn Value::int64(value : Int64) -> Value {
  scalar_value(ScalarInt64(value))
}

///|
/// Store MoonBit Double semantics, including NaN, infinities and negative zero.
/// This is not JSON serialization; it is one builtin Double node at depth 0.
pub fn Value::double(value : Double) -> Value {
  scalar_value(ScalarDouble(value))
}

///|
/// Store an immutable String if its UTF-8 budget is <=1048576 bytes, including
/// the empty string. Scan code points before allocating an encoded buffer;
/// lone UTF-16 surrogates cost replacement width 3 but the original string is
/// preserved. Excess returns `LimitExceeded` at [], with no partial Value.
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
  Ok(scalar_value(ScalarString(value)))
}

///|
/// Return this node's immutable full identity; this cannot prove a source cast.
pub fn Value::type_ref(
  self : Value,
) -> TypeRef where {
  proof_ensure: result => unchanged(result, self.type_ref_value),
} {
  self.type_ref_value
}

///|
/// Return the node's scalar, struct, enum, Array, Option or Result shape.
pub fn Value::kind(
  self : Value,
) -> TypeKind where {
  proof_ensure: result => observed_kind(self.payload, result),
} {
  match self.payload {
    Scalar(_) => Scalar
    Structure(_) => Struct
    Enumeration(_, _) => Enum
    ArrayItems(_) => Array
    OptionNone => Option
    OptionSome(_) => Option
    ResultOk(_) => Result
    ResultErr(_) => Result
  }
}

///|
/// Read builtin Unit. Other scalars return `TypeMismatch`, composites
/// `KindMismatch`, both at []. A failed read leaves the Value unchanged.
pub fn Value::as_unit(self : Value) -> Result[Unit, ReflectError] {
  match self.payload {
    Scalar(ScalarUnit) => Ok(())
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Read builtin Bool; other scalar tags return `TypeMismatch`, composites
/// `KindMismatch`, at []. Reads never consume or mutate the Value.
pub fn Value::as_bool(self : Value) -> Result[Bool, ReflectError] {
  match self.payload {
    Scalar(ScalarBool(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Read builtin Int exactly as Int32; other scalar tags return `TypeMismatch`,
/// composites `KindMismatch`, at []. The Value remains reusable after failure.
pub fn Value::as_int(self : Value) -> Result[Int32, ReflectError] {
  match self.payload {
    Scalar(ScalarInt(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Read builtin Int64 without a floating conversion. Other scalar tags return
/// `TypeMismatch`, composites `KindMismatch`, at []; no state changes.
pub fn Value::as_int64(self : Value) -> Result[Int64, ReflectError] {
  match self.payload {
    Scalar(ScalarInt64(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Read the stored Double, preserving NaN, infinities and negative zero. Other
/// scalar tags return `TypeMismatch`, composites `KindMismatch`, at [].
pub fn Value::as_double(self : Value) -> Result[Double, ReflectError] {
  match self.payload {
    Scalar(ScalarDouble(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Read the immutable stored String. Other scalar tags return `TypeMismatch`,
/// composites `KindMismatch`, at []. Sharing the result creates no mutable alias.
pub fn Value::as_string(self : Value) -> Result[String, ReflectError] {
  match self.payload {
    Scalar(ScalarString(value)) => Ok(value)
    Scalar(_) => Err(ReflectError::new(TypeMismatch, []))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}
