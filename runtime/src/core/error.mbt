///|
/// Matchable failure categories shared by runtime and schema tools.
/// `InvalidTypeKey` rejects identity tokens or versions; `InvalidArity` rejects
/// parameter counts. `InvalidDescriptor` rejects local descriptor shape and
/// `DuplicateMember` rejects repeated member IDs or names. `DescriptorConflict`
/// rejects incompatible registrations; `UnresolvedType` means freeze cannot
/// resolve a Named reference. `RegistryFrozen` rejects reuse of a frozen builder
/// and `UnknownType` means a frozen lookup is absent. `KindMismatch` rejects an
/// inapplicable operation; `TypeMismatch` rejects a payload or full identity.
/// `UnknownField` and `UnknownCase` cover hidden as well as absent members;
/// `IndexOutOfBounds` rejects an invalid index. `ProjectionUnavailable` means the
/// source value has no opted-in public projection. `LimitExceeded` covers graph,
/// depth, node, collection and text budgets; `UnsupportedType` rejects source
/// types without a supported adapter; `InvalidSchema` rejects generator input.
/// Equality compares categories. Debug names are diagnostic, not serialized IDs.
#derive(Eq, Debug)
pub(all) enum ErrorCode {
  InvalidTypeKey
  InvalidArity
  InvalidDescriptor
  DuplicateMember
  DescriptorConflict
  UnresolvedType
  RegistryFrozen
  UnknownType
  KindMismatch
  TypeMismatch
  UnknownField
  UnknownCase
  IndexOutOfBounds
  ProjectionUnavailable
  LimitExceeded
  UnsupportedType
  InvalidSchema
}

///|
/// A step relative to an operation's root: `Field(id)` uses an explicit public
/// FieldId, `Case(id)` an explicit public CaseId, and `Index(index)` a zero-based
/// array/tuple index (also index 0 for Some/Ok/Err). A failed lookup can contain
/// the caller's invalid ID or index. These are schema paths, not source addresses
/// or hidden-member discovery. Equality includes the variant and integer;
/// Debug is for diagnostics only.
#derive(Eq, Debug)
pub(all) enum PathSegment {
  Field(Int32)
  Case(Int32)
  Index(Int32)
}

///|
/// Opaque error with a category and an owned relative path. No source value,
/// secret field or filesystem path is captured. Equality compares code and
/// ordered path; Debug exposes only those diagnostic components.
#derive(Eq, Debug)
struct ReflectError {
  code_value : ErrorCode
  path_value : ReadOnlyArray[PathSegment]
}

///|
fn[T] freeze_collection(values : ArrayView[T]) -> ReadOnlyArray[T] {
  ReadOnlyArray::makei(values.length(), index => values[index])
}

///|
fn[T] copy_collection(values : ReadOnlyArray[T]) -> Array[T] {
  Array::makei(values.length(), index => values[index])
}

///|
/// Construct an error without validating the caller's chosen code/path pairing.
/// Copies `path`; later changes to it cannot change the error. Framework errors
/// use paths relative to the current value operation, or [] for metadata errors.
pub fn ReflectError::new(
  code : ErrorCode,
  path : Array[PathSegment],
) -> ReflectError {
  { code_value: code, path_value: freeze_collection(path), }
}

///|
/// Return the immutable failure category without changing the error.
pub fn ReflectError::code(self : ReflectError) -> ErrorCode {
  self.code_value
}

///|
/// Return a fresh ordered path array. Mutating it cannot change this error.
pub fn ReflectError::path(self : ReflectError) -> Array[PathSegment] {
  copy_collection(self.path_value)
}
