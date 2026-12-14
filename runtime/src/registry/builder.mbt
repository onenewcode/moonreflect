///|
#derive(Eq)
priv struct Registration {
  roots : @hashmap.HashMap[@core.TypeRef, @core.TypeDesc]
  containers : @hashmap.HashMap[@core.TypeRef, @core.TypeDesc]
  declarations : @hashmap.HashMap[@core.TypeKey, @core.TypeDesc]
  nodes : Int32
  edges : Int32
}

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
  mut registration : Registration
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
/// Budgets are inclusive. Add checks explicit roots/direct edges and freeze checks
/// the full graph including builtin descriptors and their argument edges.
pub fn RegistryBuilder::with_limits(limits : GraphLimits) -> RegistryBuilder {
  {
    limits,
    frozen: false,
    registration: {
      roots: @hashmap.HashMap::empty(),
      containers: @hashmap.HashMap::empty(),
      declarations: @hashmap.HashMap::empty(),
      nodes: 0,
      edges: 0,
    },
  }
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
  self.add_batch_with_roots(descriptors, [])
}

///|
/// Stage Named descriptors and explicit builtin references in one transaction.
/// Use this to request a container even when no Named member references it.
/// Frozen builders fail first with `RegistryFrozen`. Either array exceeding
/// 10000 entries then yields `LimitExceeded`. Check descriptors in `add_batch`
/// order, including its `InvalidDescriptor`, `DescriptorConflict`, `InvalidArity`
/// and budget checks, then process roots in order. A direct Named root yields
/// `InvalidDescriptor`. Named arguments are resolved at freeze and can be added
/// later. The six scalars and duplicate container roots cost nothing on add.
/// Each new container costs one node and one edge per argument, including
/// repeated arguments. Exceeding either inclusive limit yields `LimitExceeded`.
/// Errors use path []. Failure discards both arrays' staged changes. An Open
/// builder can retry. Success retains immutable metadata and neither input array.
///
/// ```mbt check
/// test {
///   let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
///   let rows = @core.TypeRef::builtin(@core.Array, [int_type]).unwrap()
///   let builder = @registry.RegistryBuilder::new()
///   builder.add_batch_with_roots([], [rows]).unwrap()
///   let registry = builder.freeze().unwrap()
///   assert_true(registry.lookup(rows).unwrap().type_ref() == rows)
///   assert_eq(registry.descriptors().length(), 7)
/// }
/// ```
pub fn RegistryBuilder::add_batch_with_roots(
  self : RegistryBuilder,
  descriptors : Array[@core.TypeDesc],
  builtin_roots : Array[@core.TypeRef],
) -> Result[Unit, @core.ReflectError] {
  if self.frozen {
    return Err(error(@core.RegistryFrozen))
  }
  if descriptors.length() > 10000 || builtin_roots.length() > 10000 {
    return Err(error(@core.LimitExceeded))
  }
  let staged = self.registration.stage(self.limits, descriptors, builtin_roots)
  let prior = @transition.Open(self.registration)
  match (staged, prior.publish(staged.to_option())) {
    (Err(error), _) => Err(error)
    (Ok(_), Open(registration)) => {
      self.registration = registration
      Ok(())
    }
    (Ok(_), Frozen) => Err(error(@core.RegistryFrozen))
  }
}

///|
fn Registration::stage(
  self : Registration,
  limits : GraphLimits,
  descriptors : Array[@core.TypeDesc],
  builtin_roots : Array[@core.TypeRef],
) -> Result[Registration, @core.ReflectError] {
  let mut roots = self.roots
  let mut declarations = self.declarations
  let mut nodes = self.nodes
  let mut edges = self.edges
  for desc in descriptors {
    let type_ref = desc.type_ref()
    let key = match type_ref.type_key() {
      Some(key) => key
      None => return Err(error(@core.InvalidDescriptor))
    }
    match @transition.classify_submission(roots.get(type_ref), desc) {
      Conflicting => return Err(error(@core.DescriptorConflict))
      Repeated => continue
      NewRoot => ()
    }
    if declarations.get(key) is Some(old) {
      match declaration_check(old, desc) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    }
    let next_nodes = @transition.reserve_node(nodes, limits.nodes)
    if next_nodes < 0 {
      return Err(error(@core.LimitExceeded))
    }
    let count = match references(desc, limits.edges - edges, None) {
      Ok(count) => count
      Err(e) => return Err(e)
    }
    let next_edges = @transition.record_edges(edges, count, limits.edges)
    if next_edges < 0 {
      return Err(error(@core.LimitExceeded))
    }
    nodes = next_nodes
    edges = next_edges
    roots = roots.insert(type_ref, desc)
    declarations = declarations.insert(key, desc)
  }
  let mut containers = self.containers
  for type_ref in builtin_roots {
    match type_ref.builtin_tag() {
      None => return Err(error(@core.InvalidDescriptor))
      Some(Array | Option | Result) => ()
      Some(_) => continue
    }
    if containers.get(type_ref) is Some(_) {
      continue
    }
    let reserved = @transition.reserve_node(nodes, limits.nodes)
    let charged = @transition.record_edges(
      edges,
      type_ref.args().length(),
      limits.edges,
    )
    if reserved < 0 || charged < 0 {
      return Err(error(@core.LimitExceeded))
    }
    nodes = reserved
    edges = charged
    containers = containers.insert(
      type_ref,
      @core.TypeDesc::builtin(type_ref).unwrap(),
    )
  }
  let committed = @transition.commit_add(
    false,
    self.nodes,
    self.edges,
    nodes - self.nodes,
    edges - self.edges,
    limits.nodes,
    limits.edges,
  )
  if committed < 0 {
    return Err(error(@core.LimitExceeded))
  }
  Ok({ roots, containers, declarations, nodes, edges: committed, })
}
