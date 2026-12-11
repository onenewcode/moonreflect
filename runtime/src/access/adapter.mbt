///|
/// A typed read-only projection from MoonBit T to one schema TypeRef. Private
/// fields retain the encoder and identity; T is checked by the compiler, and the
/// TypeRef cannot justify casting an unknown object. Encoders must opt in public
/// members, keep sources unmodified/stable during sampling, and obey session
/// checks before recursion/allocation. Custom callback loops or side effects
/// cannot be automatically constrained. The adapter retains its callback/captures;
/// a completed Value retains neither the adapter nor the source.
pub struct Adapter[T] {
  priv type_ref : @core.TypeRef
  priv encode : (T, SnapshotSession) -> Result[@core.Value, @core.ReflectError]
}

///|
/// Retain an immutable target TypeRef and typed encoder without invoking it or
/// resolving a registry. The encoder receives a fresh snapshot-owned session;
/// it must propagate errors with public relative paths and build complete Values.
/// Root identity and all nodes are verified by snapshot. The adapter may be
/// reused across calls; synchronization of captured mutable state is the caller's
/// responsibility. It grants no access to private source members.
pub fn[T] Adapter::new(
  type_ref : @core.TypeRef,
  encode : (T, SnapshotSession) -> Result[@core.Value, @core.ReflectError],
) -> Adapter[T] {
  { type_ref, encode, }
}

///|
/// Return the immutable target schema identity, not a cast/type witness for T.
pub fn[T] Adapter::type_ref(self : Adapter[T]) -> @core.TypeRef {
  self.type_ref
}
