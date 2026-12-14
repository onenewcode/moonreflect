///|
/// Public descriptor/value shapes. `Scalar` covers the six builtin leaves;
/// `Struct` has ordered named fields and `Enum` has explicit public cases.
/// `Array`, `Option` and `Result` are the core containers, not user-defined
/// lookalikes. Equality compares variants; Debug text is diagnostic only.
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
/// Public enum payload shape: `Unit` has no payload, `Tuple` has nonempty
/// positional types, and `Named` has ordered fields (possibly none). Unit and
/// empty Named remain distinct in Eq and diagnostics; Debug is not a wire format.
#derive(Eq, Debug)
pub(all) enum PayloadKind {
  Unit
  Tuple
  Named
}

///|
/// Opaque immutable description of an explicitly public field. Equality includes
/// its positive ID, public display name and full TypeRef. IDs/names are unique
/// only within the enclosing struct or single named case payload.
#derive(Eq)
struct FieldDesc {
  id_value : Int32
  name_value : String
  ref_value : TypeRef
}

///|
/// Create a public field with positive `id`, nonempty Unicode `name`, and an
/// immutable `type_ref`. Invalid ID/name returns `InvalidDescriptor` at [].
/// Existence of the referenced type is checked when the registry freezes.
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
/// Return the stable public FieldId; it is not a compiler field offset.
pub fn FieldDesc::id(self : FieldDesc) -> Int32 {
  self.id_value
}

///|
/// Return the immutable public display name, which need not be an identifier.
pub fn FieldDesc::name(self : FieldDesc) -> String {
  self.name_value
}

///|
/// Return the immutable full field identity, including ordered generic arguments.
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
  TuplePayload(ReadOnlyArray[TypeRef])
  NamedPayload(ReadOnlyArray[FieldDesc])
}

///|
/// Opaque immutable payload description. Eq compares shape and ordered contents,
/// so Unit differs from empty Named and tuple order is significant. Input and
/// returned arrays are copied; nested descriptors and TypeRefs are immutable.
#derive(Eq)
struct CasePayload {
  repr : PayloadRepr
}

///|
/// Describe a case with no payload. This is distinct from `named([])`.
pub fn CasePayload::unit() -> CasePayload {
  { repr: UnitPayload, }
}

///|
/// Copy 1..10000 positional types in declaration order. More than 10000 returns
/// `LimitExceeded` before validation; an empty tuple returns `InvalidDescriptor`.
/// Errors have path []; referenced-type resolution is deferred to freeze.
pub fn CasePayload::tuple(
  items : Array[TypeRef],
) -> Result[CasePayload, ReflectError] {
  if items.length() > 10000 {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  if items.is_empty() {
    return Err(ReflectError::new(InvalidDescriptor, []))
  }
  Ok({ repr: TuplePayload(freeze_collection(items)), })
}

///|
/// Copy up to 10000 fields in declaration order; an empty named payload is valid.
/// Check length first (`LimitExceeded`), then duplicate IDs/names
/// (`DuplicateMember`). Errors have path [] and input arrays are never retained.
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
  Ok({ repr: NamedPayload(freeze_collection(fields)), })
}

///|
/// Return Unit, Tuple or Named without exposing the payload's representation.
pub fn CasePayload::kind(self : CasePayload) -> PayloadKind {
  match self.repr {
    UnitPayload => Unit
    TuplePayload(_) => Tuple
    NamedPayload(_) => Named
  }
}

///|
/// Return a copied positional-type array for Tuple; otherwise `KindMismatch`
/// at []. Array mutation cannot change this payload or its immutable TypeRefs.
pub fn CasePayload::items(
  self : CasePayload,
) -> Result[Array[TypeRef], ReflectError] {
  match self.repr {
    TuplePayload(items) => Ok(copy_collection(items))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Return a copied field array for Named; otherwise `KindMismatch` at [].
/// Field descriptors and all nested identities remain immutable.
pub fn CasePayload::fields(
  self : CasePayload,
) -> Result[Array[FieldDesc], ReflectError] {
  match self.repr {
    NamedPayload(fields) => Ok(copy_collection(fields))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
fn field_index(
  fields : ReadOnlyArray[FieldDesc],
  id : Int32,
) -> Int32? where {
  proof_ensure: result => field_index_matches(fields, id, result),
} {
  for index = 0; index < fields.length(); {
    if fields[index].id_value == id {
      break Some(index)
    }
    continue index + 1
  } nobreak {
    None
  } where {
    proof_invariant: 0 <= index && index <= fields.length(),
    proof_invariant: ∀ prior : Int32,
      0 <= prior && prior < index → fields[prior].id_value != id,
    proof_yield: result => field_index_matches(fields, id, result),
  }
}

///|
fn find_field(
  fields : ReadOnlyArray[FieldDesc],
  id : Int32,
) -> Result[FieldDesc, ReflectError] {
  match field_index(fields, id) {
    Some(index) => Ok(fields[index])
    None => Err(ReflectError::new(UnknownField, []))
  }
}

///|
/// Find a Named field by public ID. Absent IDs, including nonpositive IDs, return
/// `UnknownField`; other shapes return `KindMismatch`. Both use path [], as
/// metadata queries do not describe an originating value. Hidden and absent
/// members are indistinguishable. The returned descriptor is immutable.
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
/// Opaque immutable public enum case. Eq compares its ID, name and complete
/// payload shape/content. The ID is explicit schema identity, not a compiler
/// discriminant; only opted-in cases belong in a descriptor.
#derive(Eq)
struct CaseDesc {
  id_value : Int32
  name_value : String
  payload_value : CasePayload
}

///|
/// Describe a case with positive `id`, nonempty Unicode `name` and immutable
/// payload. Invalid ID/name returns `InvalidDescriptor` at []; enclosing enum
/// construction checks uniqueness. No mutable payload array is exposed.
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
/// Return the stable public CaseId, independent of compiler layout.
pub fn CaseDesc::id(self : CaseDesc) -> Int32 {
  self.id_value
}

///|
/// Return the immutable public display name.
pub fn CaseDesc::name(self : CaseDesc) -> String {
  self.name_value
}

///|
/// Return the immutable payload descriptor; its collection getters copy arrays.
pub fn CaseDesc::payload(self : CaseDesc) -> CasePayload {
  self.payload_value
}

///|
#derive(Eq)
priv enum DescriptorRepr {
  Structure(ReadOnlyArray[FieldDesc])
  Enumeration(ReadOnlyArray[CaseDesc])
  CoreBuiltin(TypeKind)
}

///|
/// Opaque immutable descriptor for one closed TypeRef and its public projection.
/// Eq compares full identity, declaration arity, kind and ordered members/payloads.
/// Construction validates local shape, not graph resolution or source-object
/// type safety. Only opted-in members should be supplied. All member arrays are
/// copied on input/output; sharing immutable descriptors cannot mutate a registry.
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
/// Describe a Named struct, including an empty public projection. `type_ref`
/// must be Named and `declaration_arity` must be nonnegative and equal its number
/// of arguments. Validate in order: <=10000 fields (`LimitExceeded`), Named
/// identity (`InvalidDescriptor`), arity (`InvalidArity`), unique field IDs/names
/// (`DuplicateMember`). Errors have path []. Copy fields in declaration order;
/// referenced types are resolved later by registry freeze.
///
/// ```mbt check
/// test {
///   let key = @core.TypeKey::new("example", "Record", 1).unwrap()
///   let record = @core.TypeRef::named(key, []).unwrap()
///   let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
///   let field = @core.FieldDesc::new(7, "count", int_type).unwrap()
///   let desc = @core.TypeDesc::structure(record, 0, [field]).unwrap()
///   assert_eq(desc.lookup_field(7).unwrap().name(), "count")
///   assert_true(desc.fields().unwrap() == [field])
/// }
/// ```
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
    repr: Structure(freeze_collection(fields)),
  })
}

///|
/// Describe a Named enum's ordered public cases. An empty projection is valid
/// metadata but has no constructible public case. Validate <=10000 cases, Named
/// identity, matching nonnegative declaration arity, then unique case IDs/names;
/// failures are respectively `LimitExceeded`, `InvalidDescriptor`, `InvalidArity`
/// or `DuplicateMember`, all at []. Case-local field IDs may repeat in other
/// cases. Copy the cases array; referenced types are resolved during freeze.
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
    repr: Enumeration(freeze_collection(cases)),
  })
}

///|
/// Obtain the core-defined descriptor of a validated Builtin identity. Scalars
/// have arity 0, Array/Option arity 1 and Result arity 2; kind follows the tag.
/// A Named identity returns `InvalidDescriptor` at []. This does not register
/// the descriptor or allow applications to override builtin meanings.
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
/// Return the immutable closed identity represented by this descriptor.
pub fn TypeDesc::type_ref(self : TypeDesc) -> TypeRef {
  self.ref_value
}

///|
/// Return the declaration's parameter count, equal to this instance's arg count.
pub fn TypeDesc::declaration_arity(self : TypeDesc) -> Int32 {
  self.arity_value
}

///|
/// Return the public scalar, struct, enum or core-container shape.
pub fn TypeDesc::kind(self : TypeDesc) -> TypeKind {
  match self.repr {
    Structure(_) => Struct
    Enumeration(_) => Enum
    CoreBuiltin(kind) => kind
  }
}

///|
/// Copy struct fields in declaration order. Other kinds return `KindMismatch`
/// at []. Nested descriptors/identities remain immutable after array mutation.
pub fn TypeDesc::fields(
  self : TypeDesc,
) -> Result[Array[FieldDesc], ReflectError] {
  match self.repr {
    Structure(fields) => Ok(copy_collection(fields))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Copy enum cases in declaration order, possibly empty. Other kinds return
/// `KindMismatch` at []; nested payload collection getters also return copies.
pub fn TypeDesc::cases(
  self : TypeDesc,
) -> Result[Array[CaseDesc], ReflectError] {
  match self.repr {
    Enumeration(cases) => Ok(copy_collection(cases))
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}

///|
/// Return the immutable public struct field with `id`. Missing/hidden IDs,
/// including nonpositive IDs, return `UnknownField`; non-structs return
/// `KindMismatch`. Metadata errors have path [], without source or hidden names.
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
fn case_index(
  cases : ReadOnlyArray[CaseDesc],
  id : Int32,
) -> Int32? where {
  proof_ensure: result => case_index_matches(cases, id, result),
} {
  for index = 0; index < cases.length(); {
    if cases[index].id_value == id {
      break Some(index)
    }
    continue index + 1
  } nobreak {
    None
  } where {
    proof_invariant: 0 <= index && index <= cases.length(),
    proof_invariant: ∀ prior : Int32,
      0 <= prior && prior < index → cases[prior].id_value != id,
    proof_yield: result => case_index_matches(cases, id, result),
  }
}

///|
/// Return the immutable public enum case with `id`. Missing/hidden IDs,
/// including nonpositive IDs, return `UnknownCase`; non-enums return
/// `KindMismatch`. Metadata errors have path [], without hidden-member details.
pub fn TypeDesc::lookup_case(
  self : TypeDesc,
  id : Int32,
) -> Result[CaseDesc, ReflectError] {
  match self.repr {
    Enumeration(cases) =>
      match case_index(cases, id) {
        Some(index) => Ok(cases[index])
        None => Err(ReflectError::new(UnknownCase, []))
      }
    _ => Err(ReflectError::new(KindMismatch, []))
  }
}
