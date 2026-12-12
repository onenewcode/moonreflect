///|
/// Opaque mutable, single-use registration transaction. Aliases share Open/Frozen
/// state. Batches commit atomically; failure while Open preserves that state and
/// its accepted metadata. Failure after freezing leaves the builder Frozen.
/// Missing references may be repaired by adding descriptors; replacing/removing
/// committed descriptors is unsupported. External synchronization is required
/// for concurrent use. It stores metadata, never arbitrary source objects.
struct RegistryBuilder {
  limits : GraphLimits
  mut frozen : Bool
  roots : Map[@core.TypeRef, @core.TypeDesc]
  declarations : Map[@core.TypeKey, @core.TypeDesc]
  mut edges : Int32
}

///|
fn error(code : @core.ErrorCode) -> @core.ReflectError {
  @core.ReflectError::new(code, [])
}

///|
/// Create a fresh Open builder with limits of 10000 nodes and 100000 edges.
///
/// ```mbt check
/// test {
///   let builder = @registry.RegistryBuilder::new()
///   builder.add_batch([]).unwrap()
///   let registry = builder.freeze().unwrap()
///   assert_eq(registry.descriptors().length(), 6)
///   match builder.freeze() {
///     Err(error) => assert_eq(error.code(), @core.RegistryFrozen)
///     Ok(_) => abort("builder must stay frozen")
///   }
/// }
/// ```
pub fn RegistryBuilder::new() -> RegistryBuilder {
  RegistryBuilder::with_limits({ nodes: 10000, edges: 100000, })
}

///|
/// Create a fresh Open builder using the validated immutable graph limits.
/// Budgets are inclusive; add checks Named roots/direct edges and freeze checks
/// the full graph including builtin descriptors and their argument edges.
pub fn RegistryBuilder::with_limits(limits : GraphLimits) -> RegistryBuilder {
  { limits, frozen: false, roots: Map([]), declarations: Map([]), edges: 0, }
}

///|
fn same_fields(a : Array[@core.FieldDesc], b : Array[@core.FieldDesc]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i].id() != b[i].id() || a[i].name() != b[i].name() {
      return false
    }
  }
  true
}

///|
fn same_skeleton(a : @core.TypeDesc, b : @core.TypeDesc) -> Bool {
  if a.kind() != b.kind() {
    return false
  }
  match a.kind() {
    @core.Struct =>
      match (a.fields(), b.fields()) {
        (Ok(af), Ok(bf)) => same_fields(af, bf)
        _ => false
      }
    @core.Enum =>
      match (a.cases(), b.cases()) {
        (Ok(ac), Ok(bc)) => {
          if ac.length() != bc.length() {
            return false
          }
          for i in 0..<ac.length() {
            let ap = ac[i].payload()
            let bp = bc[i].payload()
            if ac[i].id() != bc[i].id() ||
              ac[i].name() != bc[i].name() ||
              ap.kind() != bp.kind() {
              return false
            }
            match (ap.items(), bp.items()) {
              (Ok(ai), Ok(bi)) => if ai.length() != bi.length() { return false }
              _ =>
                match (ap.fields(), bp.fields()) {
                  (Ok(af), Ok(bf)) => if !same_fields(af, bf) { return false }
                  _ => ()
                }
            }
          }
          true
        }
        _ => false
      }
    _ => false
  }
}

///|
fn declaration_check(
  a : @core.TypeDesc,
  b : @core.TypeDesc,
) -> Result[Unit, @core.ReflectError] {
  if a.declaration_arity() != b.declaration_arity() {
    return Err(error(@core.InvalidArity))
  }
  if !same_skeleton(a, b) {
    return Err(error(@core.DescriptorConflict))
  }
  Ok(())
}

///|
/// Atomically add up to 10000 Named descriptors, preserving immutable metadata
/// without retaining the caller's array. Identical full TypeRefs/descriptors are
/// idempotent; different descriptors for one ref return `DescriptorConflict`.
/// Same-key instances must have equal arity (`InvalidArity`) and ordered public
/// skeleton (`DescriptorConflict`). Builtin input is `InvalidDescriptor`.
/// Check Frozen first (`RegistryFrozen`), batch length next (`LimitExceeded`),
/// then process input order: Named kind, full-ref conflict, declaration arity/
/// skeleton, and node/direct-edge budgets (`LimitExceeded`). Errors use path [].
/// Any failure discards the whole staged batch. References may remain unresolved
/// until freeze; mutable input or returned descriptor arrays cannot alter it.
pub fn RegistryBuilder::add_batch(
  self : RegistryBuilder,
  descriptors : Array[@core.TypeDesc],
) -> Result[Unit, @core.ReflectError] {
  if self.frozen {
    return Err(error(@core.RegistryFrozen))
  }
  if descriptors.length() > 10000 {
    return Err(error(@core.LimitExceeded))
  }
  let staged : Map[@core.TypeRef, @core.TypeDesc] = Map([])
  let declarations : Map[@core.TypeKey, @core.TypeDesc] = Map([])
  let mut edge_count = self.edges
  for desc in descriptors {
    let type_ref = desc.type_ref()
    let key = match type_ref.type_key() {
      Some(key) => key
      None => return Err(error(@core.InvalidDescriptor))
    }
    let previous = match staged.get(type_ref) {
      Some(old) => Some(old)
      None => self.roots.get(type_ref)
    }
    match previous {
      Some(old) => {
        if old != desc {
          return Err(error(@core.DescriptorConflict))
        }
        continue
      }
      None => ()
    }
    let previous = match declarations.get(key) {
      Some(old) => Some(old)
      None => self.declarations.get(key)
    }
    if previous is Some(old) {
      match declaration_check(old, desc) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    }
    if self.roots.length() + staged.length() >= self.limits.nodes {
      return Err(error(@core.LimitExceeded))
    }
    let refs = match references(desc, self.limits.edges - edge_count) {
      Ok(refs) => refs
      Err(e) => return Err(e)
    }
    edge_count = edge_count + refs.length()
    staged.set(type_ref, desc)
    declarations.set(key, desc)
  }
  let next_edges = @transition.commit_add(
    self.frozen,
    self.roots.length(),
    self.edges,
    staged.length(),
    edge_count - self.edges,
    self.limits.nodes,
    self.limits.edges,
  )
  if next_edges == -2 {
    return Err(error(@core.RegistryFrozen))
  }
  if next_edges == -1 {
    return Err(error(@core.LimitExceeded))
  }
  for type_ref, desc in staged {
    self.roots.set(type_ref, desc)
  }
  for key, desc in declarations {
    self.declarations.set(key, desc)
  }
  self.edges = next_edges
  Ok(())
}
