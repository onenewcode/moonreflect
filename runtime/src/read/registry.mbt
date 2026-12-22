///|
/// Opaque frozen metadata index with no update API. Its descriptors and identities
/// are immutable, and collection queries return copies. All submitted Named
/// instances, six builtin scalars and reachable builtin containers are included.
/// Schema identity is not evidence for casting source objects.
struct Registry {
  index : Map[@core.TypeRef, Int32]
  nodes : ReadOnlyArray[@core.TypeDesc]
  ordered : Array[@core.TypeDesc]
}

///|
/// Resolve the full immutable identity or return `UnknownType` at []. Unrelated
/// uninstantiated builtin containers are absent. Returns immutable metadata;
/// lookup does not add descriptors and cannot establish source-object type safety.
pub fn Registry::lookup(
  self : Registry,
  type_ref : @core.TypeRef,
) -> Result[@core.TypeDesc, @core.ReflectError] {
  match self.index.get(type_ref) {
    Some(slot) => Ok(self.nodes[slot])
    None => Err(error(@core.UnknownType))
  }
}

///|
/// Copy all descriptors in canonical structural order: Builtin before Named;
/// builtin tags Unit, Bool, Int, Int64, Double, String, Array, Option, Result;
/// Named namespace/name ASCII order then numeric version; arguments recursively
/// lexicographic, shorter prefix first. Order is independent of registration.
/// The array copy and nested descriptor getters cannot mutate this registry.
pub fn Registry::descriptors(self : Registry) -> Array[@core.TypeDesc] {
  self.ordered.copy()
}
