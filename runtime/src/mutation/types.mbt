///|
/// Adaptation errors from an authorized replacement transaction. Equality
/// compares the category. Debug prints its diagnostic name.
/// `WriteUnavailable` means the grant belongs to another rebuilder.
/// `InvalidPatch` rejects an empty batch, a root or case target, or overlapping
/// edits. `UnknownType` means a descriptor is missing. `UnsupportedType` means
/// the owner lacks a suitable copy, decoding or projection operation.
/// `KindMismatch` rejects a path or value of the wrong shape. `TypeMismatch`
/// rejects a different closed identity or an inconsistent payload.
/// `UnknownField` and `UnknownCase` hide the difference between inaccessible
/// and absent members. `IndexOutOfBounds` covers denied or absent elements.
/// `ProjectionUnavailable` stops at the public parent of a hidden source case.
/// `LimitExceeded` rejects an exhausted request, value or work budget.
/// `InvalidAdapter` rejects an inconsistent candidate or a nonpublic owner path.
#derive(Eq, Debug)
pub(all) enum WriteCode {
  WriteUnavailable
  InvalidPatch
  UnknownType
  UnsupportedType
  KindMismatch
  TypeMismatch
  UnknownField
  UnknownCase
  IndexOutOfBounds
  ProjectionUnavailable
  LimitExceeded
  InvalidAdapter
}

///|
/// Immutable first failure of a factory or rebuild, containing a category,
/// public source-relative location and optional zero-based edit ordinal.
/// No source, replacement, owner callback or partial candidate is retained.
struct WriteError {
  category : WriteCode
  location : Array[@core.PathSegment]
  ordinal : Int32?
}

///|
fn failure(
  category : WriteCode,
  location : Array[@core.PathSegment],
  ordinal : Int32?,
) -> WriteError {
  { category, location: location.copy(), ordinal, }
}

///|
/// Return the first failed check's category.
pub fn WriteError::code(self : WriteError) -> WriteCode {
  self.category
}

///|
/// Return a fresh path from the public root. A denied input includes only the
/// first rejected segment and its public prefix. Global errors have no segments.
pub fn WriteError::path(self : WriteError) -> Array[@core.PathSegment] {
  self.location.copy()
}

///|
/// Return the zero-based failing edit, or None for factory, grant, whole-batch,
/// copy, projection and final validation failures.
pub fn WriteError::edit_index(self : WriteError) -> Int32? {
  self.ordinal
}

///|
/// Owner application failures. `Unsupported` declines the typed conversion.
/// `Rejected(error, path)` preserves the domain error and supplies its public
/// location from the source root. Use [] for cross-field constraints. The owner
/// must keep private state and candidate aliases out of the error.
pub(all) enum EditFailure[E] {
  Unsupported
  Rejected(E, Array[@core.PathSegment])
}

///|
/// `Adapt(error)` describes a rejected request or an adapter failure.
/// `Business(error, path)` preserves the owner's typed domain error with an
/// owned public path. The owner controls sharing inside E. Both outcomes
/// discard the entire candidate and allow a fresh request with the same grant.
pub(all) enum MutationFailure[E] {
  Adapt(WriteError)
  Business(E, Array[@core.PathSegment])
}

///|
/// An immutable whole-node replacement. Paths are relative to the source
/// projection. The immutable replacement can be shared between requests.
struct Edit {
  target : Array[@core.PathSegment]
  value : @core.Value
}

///|
/// Copy up to 128 path segments and retain the immutable replacement. Longer
/// paths fail before copying with `LimitExceeded` at [] and no edit index.
/// Authorization, structure, overlap and the ban on root and Case targets are
/// checked by `rebuild` in the context of the complete ordered batch.
pub fn Edit::replace(
  path : Array[@core.PathSegment],
  value : @core.Value,
) -> Result[Edit, WriteError] {
  if path.length() > 128 {
    return Err(failure(LimitExceeded, [], None))
  }
  Ok({ target: path.copy(), value, })
}

///|
/// Return a fresh path array. Modifying it cannot redirect this edit.
pub fn Edit::path(self : Edit) -> Array[@core.PathSegment] {
  self.target.copy()
}

///|
/// Return the shared immutable replacement. Its collection queries make copies.
pub fn Edit::replacement(self : Edit) -> @core.Value {
  self.value
}

///|
/// Immutable inclusive limits. Each whole-object copy gets a fresh snapshot
/// budget. Work counts the two copies and every decoded replacement node,
/// including private nodes and repeated occurrences of shared data.
struct RebuildLimits {
  max_edits : Int32
  max_path : Int32
  max_work : Int32
  snapshot : @access.SnapshotLimits
}

///|
/// Accept 0..256 edits, 0..128 segments per path, 0..1000000 logical work
/// nodes and the supplied depth, per-object node, collection and UTF-8 limits.
/// Invalid bounds yield `LimitExceeded` at [] with no edit index. Zero is a
/// valid budget and can make a nonempty request impossible.
pub fn RebuildLimits::new(
  max_edits : Int32,
  max_path : Int32,
  max_work : Int32,
  snapshot_limits : @access.SnapshotLimits,
) -> Result[RebuildLimits, WriteError] {
  if max_edits < 0 ||
    max_edits > 256 ||
    max_path < 0 ||
    max_path > 128 ||
    max_work < 0 ||
    max_work > 1000000 {
    return Err(failure(LimitExceeded, [], None))
  }
  Ok({ max_edits, max_path, max_work, snapshot: snapshot_limits, })
}

///|
/// Allow 256 edits, 128 path segments per edit and 1000000 work nodes.
/// Snapshot bounds are depth 64 (root 0), 100000 nodes per object, 10000
/// repeated children per collection and 1048576 UTF-8 bytes per string.
pub fn RebuildLimits::default() -> RebuildLimits {
  {
    max_edits: 256,
    max_path: 128,
    max_work: 1000000,
    snapshot: @access.SnapshotLimits::default(),
  }
}

///|
/// A private credential for one owner projection of T. An owner decides who
/// receives it. Reuse is permitted after success or failure. It retains neither
/// a source object nor a mutable copy of the write policy.
struct WriteGrant[T] {
  seal : Array[T?]
}

///|
/// A retained set of typed owner operations for one projection of T. The caller
/// supplies a stable source on each invocation. Keep policy and callbacks stable
/// throughout each call, including any shared mutable descendants.
struct Rebuilder[T, E] {
  reader : @access.Adapter[T]
  authorize : (Array[@core.PathSegment], Bool) -> Bool
  copy : (T, RebuildContext) -> Result[T, @core.ReflectError]
  apply : (T, Edit) -> Result[T, EditFailure[E]]
  validate : (T) -> Result[Unit, (E, Array[@core.PathSegment])]
  seal : Array[T?]
}

///|
/// Pair a reader and explicit owner policy with a fresh, independently sealed
/// grant. `authorize` receives each path prefix as a fresh array. Its boolean
/// is true only at the complete edit target. Replacement cases also require
/// authorization at their full Case path with false. `copy` must recursively
/// detach all state including private fields, charging each occurrence through
/// its context before allocation. It runs for both the source and final object.
/// `apply` decodes one preflighted edit into the private candidate. `validate`
/// checks the whole result and can reject with a typed error and public path.
/// All callbacks must avoid external side effects, capturing source or candidate
/// aliases and leaking private state through errors. Untrusted callback work
/// cannot be interrupted. The grant remains distinct across factory calls even
/// for the same reader, T and policy. Type identity alone confers no permission.
pub fn[T, E] Rebuilder::new(
  reader : @access.Adapter[T],
  authorize : (Array[@core.PathSegment], Bool) -> Bool,
  copy : (T, RebuildContext) -> Result[T, @core.ReflectError],
  apply : (T, Edit) -> Result[T, EditFailure[E]],
  validate : (T) -> Result[Unit, (E, Array[@core.PathSegment])],
) -> (Rebuilder[T, E], WriteGrant[T]) {
  let seal : Array[T?] = [None]
  ({ reader, authorize, copy, apply, validate, seal, }, { seal, })
}
