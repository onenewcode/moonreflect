///|
#derive(Eq, Debug)
pub(all) enum TypeKind {
  Scalar
  Struct
  Enum
  Array
  Option
  Result
}

///|
#derive(Eq, Debug)
pub(all) enum PayloadKind {
  Unit
  Tuple
  Named
}

///|
#derive(Eq)
struct FieldDesc {
  id_value : Int32
  name_value : String
  ref_value : TypeRef
}

///|
pub fn FieldDesc::new(
  id : Int32,
  name : String,
  type_ref : TypeRef,
) -> Result[FieldDesc, ReflectError] {
  if id <= 0 || name.is_empty() {
    return Err(ReflectError::new(InvalidDescriptor, []))
  }
  Ok({ id_value: id, name_value: name, ref_value: type_ref, })
}

///|
pub fn FieldDesc::id(self : FieldDesc) -> Int32 {
  self.id_value
}

///|
pub fn FieldDesc::name(self : FieldDesc) -> String {
  self.name_value
}

///|
pub fn FieldDesc::type_ref(self : FieldDesc) -> TypeRef {
  self.ref_value
}

///|
fn validate_fields(fields : Array[FieldDesc]) -> Result[Unit, ReflectError] {
  let ids : Map[Int32, Unit] = Map([])
  let names : Map[String, Unit] = Map([])
  for field in fields {
    if ids.contains(field.id_value) || names.contains(field.name_value) {
      return Err(ReflectError::new(DuplicateMember, []))
    }
    ids.set(field.id_value, ())
    names.set(field.name_value, ())
  }
  Ok(())
}

///|
#derive(Eq)
priv enum PayloadRepr {
  UnitPayload
  TuplePayload(Array[TypeRef])
  NamedPayload(Array[FieldDesc])
}

///|
#derive(Eq)
struct CasePayload {
  repr : PayloadRepr
}

///|
pub fn CasePayload::unit() -> CasePayload {
  { repr: UnitPayload, }
}

///|
pub fn CasePayload::tuple(
  items : Array[TypeRef],
) -> Result[CasePayload, ReflectError] {
  if items.length() > 10000 {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  if items.is_empty() {
    return Err(ReflectError::new(InvalidDescriptor, []))
  }
  Ok({ repr: TuplePayload(items.copy()), })
}

///|
pub fn CasePayload::named(
  fields : Array[FieldDesc],
) -> Result[CasePayload, ReflectError] {
  if fields.length() > 10000 {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  match validate_fields(fields) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  Ok({ repr: NamedPayload(fields.copy()), })
}

///|
pub fn CasePayload::kind(self : CasePayload) -> PayloadKind {
  match self.repr {
    UnitPayload => Unit
    TuplePayload(_) => Tuple
    NamedPayload(_) => Named
  }
}

///|
pub fn CasePayload::items(
  self : CasePayload,
) -> Result[Array[TypeRef], ReflectError] {
  match self.repr {
    TuplePayload(items) => Ok(items.copy())
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn CasePayload::fields(
  self : CasePayload,
) -> Result[Array[FieldDesc], ReflectError] {
  match self.repr {
    NamedPayload(fields) => Ok(fields.copy())
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
fn find_field(
  fields : Array[FieldDesc],
  id : Int32,
) -> Result[FieldDesc, ReflectError] {
  for field in fields {
    if field.id_value == id {
      return Ok(field)
    }
  }
  Err(ReflectError::new(UnknownField, []))
}

///|
pub fn CasePayload::lookup_field(
  self : CasePayload,
  id : Int32,
) -> Result[FieldDesc, ReflectError] {
  match self.repr {
    NamedPayload(fields) => find_field(fields, id)
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
#derive(Eq)
struct CaseDesc {
  id_value : Int32
  name_value : String
  payload_value : CasePayload
}

///|
pub fn CaseDesc::new(
  id : Int32,
  name : String,
  payload : CasePayload,
) -> Result[CaseDesc, ReflectError] {
  if id <= 0 || name.is_empty() {
    return Err(ReflectError::new(InvalidDescriptor, []))
  }
  Ok({ id_value: id, name_value: name, payload_value: payload, })
}

///|
pub fn CaseDesc::id(self : CaseDesc) -> Int32 {
  self.id_value
}

///|
pub fn CaseDesc::name(self : CaseDesc) -> String {
  self.name_value
}

///|
pub fn CaseDesc::payload(self : CaseDesc) -> CasePayload {
  self.payload_value
}

///|
#derive(Eq)
priv enum DescriptorRepr {
  Structure(Array[FieldDesc])
  Enumeration(Array[CaseDesc])
  CoreBuiltin(TypeKind)
}

///|
#derive(Eq)
struct TypeDesc {
  ref_value : TypeRef
  arity_value : Int32
  repr : DescriptorRepr
}

///|
fn validate_named_ref(
  type_ref : TypeRef,
  declaration_arity : Int32,
) -> Result[Unit, ReflectError] {
  if type_ref.type_key() is None {
    return Err(ReflectError::new(InvalidDescriptor, []))
  }
  if declaration_arity < 0 || declaration_arity != type_ref.arguments.length() {
    return Err(ReflectError::new(InvalidArity, []))
  }
  Ok(())
}

///|
pub fn TypeDesc::structure(
  type_ref : TypeRef,
  declaration_arity : Int32,
  fields : Array[FieldDesc],
) -> Result[TypeDesc, ReflectError] {
  if fields.length() > 10000 {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  match validate_named_ref(type_ref, declaration_arity) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  match validate_fields(fields) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  Ok({
    ref_value: type_ref,
    arity_value: declaration_arity,
    repr: Structure(fields.copy()),
  })
}

///|
pub fn TypeDesc::enumeration(
  type_ref : TypeRef,
  declaration_arity : Int32,
  cases : Array[CaseDesc],
) -> Result[TypeDesc, ReflectError] {
  if cases.length() > 10000 {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  match validate_named_ref(type_ref, declaration_arity) {
    Err(error) => return Err(error)
    Ok(_) => ()
  }
  let ids : Map[Int32, Unit] = Map([])
  let names : Map[String, Unit] = Map([])
  for case in cases {
    if ids.contains(case.id_value) || names.contains(case.name_value) {
      return Err(ReflectError::new(DuplicateMember, []))
    }
    ids.set(case.id_value, ())
    names.set(case.name_value, ())
  }
  Ok({
    ref_value: type_ref,
    arity_value: declaration_arity,
    repr: Enumeration(cases.copy()),
  })
}

///|
pub fn TypeDesc::builtin(type_ref : TypeRef) -> Result[TypeDesc, ReflectError] {
  let tag = match type_ref.builtin_tag() {
    None => return Err(ReflectError::new(InvalidDescriptor, []))
    Some(tag) => tag
  }
  let kind : TypeKind = match tag {
    Array => Array
    Option => Option
    Result => Result
    _ => Scalar
  }
  Ok({ ref_value: type_ref, arity_value: arity(tag), repr: CoreBuiltin(kind), })
}

///|
pub fn TypeDesc::type_ref(self : TypeDesc) -> TypeRef {
  self.ref_value
}

///|
pub fn TypeDesc::declaration_arity(self : TypeDesc) -> Int32 {
  self.arity_value
}

///|
pub fn TypeDesc::kind(self : TypeDesc) -> TypeKind {
  match self.repr {
    Structure(_) => Struct
    Enumeration(_) => Enum
    CoreBuiltin(kind) => kind
  }
}

///|
pub fn TypeDesc::fields(
  self : TypeDesc,
) -> Result[Array[FieldDesc], ReflectError] {
  match self.repr {
    Structure(fields) => Ok(fields.copy())
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn TypeDesc::cases(
  self : TypeDesc,
) -> Result[Array[CaseDesc], ReflectError] {
  match self.repr {
    Enumeration(cases) => Ok(cases.copy())
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn TypeDesc::lookup_field(
  self : TypeDesc,
  id : Int32,
) -> Result[FieldDesc, ReflectError] {
  match self.repr {
    Structure(fields) => find_field(fields, id)
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
pub fn TypeDesc::lookup_case(
  self : TypeDesc,
  id : Int32,
) -> Result[CaseDesc, ReflectError] {
  match self.repr {
    Enumeration(cases) => {
      for case in cases {
        if case.id_value == id {
          return Ok(case)
        }
      }
      Err(ReflectError::new(UnknownCase, []))
    }
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}
