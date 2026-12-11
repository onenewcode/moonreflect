///|
/// Opaque immutable inclusive graph budgets: at most 10000 descriptor nodes and
/// 100000 reference edges. Six builtin scalars always count as nodes at freeze.
/// Edges count each direct TypeRef argument and each public field/tuple/named
/// payload type occurrence; repeated edges count again. Case wrappers add none.
struct GraphLimits {
  nodes : Int32
  edges : Int32
}

///|
/// Accept node/edge bounds in 0..10000 and 0..100000 respectively. Outside these
/// ranges return `LimitExceeded` at []. Zero is valid configuration, although
/// freeze needs at least six nodes even for an empty builder.
pub fn GraphLimits::new(
  max_nodes : Int32,
  max_edges : Int32,
) -> Result[GraphLimits, @core.ReflectError] {
  if max_nodes < 0 || max_nodes > 10000 || max_edges < 0 || max_edges > 100000 {
    return Err(error(@core.LimitExceeded))
  }
  Ok({ nodes: max_nodes, edges: max_edges, })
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
  roots : Map[@core.TypeRef, @core.TypeDesc]
  declarations : Map[@core.TypeKey, @core.TypeDesc]
  mut edges : Int32
}

///|
/// Opaque frozen metadata index with no update API. Its descriptors and identities
/// are immutable, and collection queries return copies. All submitted Named
/// instances, six builtin scalars and reachable builtin containers are included.
/// Schema identity is not evidence for casting source objects.
struct Registry {
  index : Map[@core.TypeRef, @core.TypeDesc]
  ordered : Array[@core.TypeDesc]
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
/// Implement per-collection budget checks before appending any references.
fn references(
  desc : @core.TypeDesc,
  budget : Int32,
) -> Result[Array[@core.TypeRef], @core.ReflectError] {
  let refs = desc.type_ref().args()
  if refs.length() > budget {
    return Err(error(@core.LimitExceeded))
  }
  match desc.fields() {
    Ok(fields) => {
      if fields.length() > budget - refs.length() {
        return Err(error(@core.LimitExceeded))
      }
      for field in fields {
        refs.push(field.type_ref())
      }
    }
    Err(_) =>
      match desc.cases() {
        Ok(cases) =>
          for case in cases {
            let payload = case.payload()
            match payload.items() {
              Ok(items) => {
                if items.length() > budget - refs.length() {
                  return Err(error(@core.LimitExceeded))
                }
                for item in items {
                  refs.push(item)
                }
              }
              Err(_) =>
                match payload.fields() {
                  Ok(fields) => {
                    if fields.length() > budget - refs.length() {
                      return Err(error(@core.LimitExceeded))
                    }
                    for field in fields {
                      refs.push(field.type_ref())
                    }
                  }
                  Err(_) => ()
                }
            }
          }
        Err(_) => ()
      }
  }
  Ok(refs)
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
  for type_ref, desc in staged {
    self.roots.set(type_ref, desc)
  }
  for key, desc in declarations {
    self.declarations.set(key, desc)
  }
  self.edges = edge_count
  Ok(())
}

///|
/// Resolve the finite graph and consume this builder on success. Include all
/// submitted Named roots, six builtin scalars, and synthesize reachable Builtin
/// containers. Missing full Named instances return `UnresolvedType`; wrong arity
/// against a known declaration returns `InvalidArity`; inconsistent skeletons
/// return `DescriptorConflict`; graph-budget excess returns `LimitExceeded`.
/// Frozen is checked first (`RegistryFrozen`); other simultaneous failures have
/// no promised ordering. All errors have path []; failure while Open preserves
/// that state with no partial registry. Success freezes every builder alias;
/// future add/freeze fails. Traversal visits complete identities, allowing finite
/// recursive graphs.
pub fn RegistryBuilder::freeze(
  self : RegistryBuilder,
) -> Result[Registry, @core.ReflectError] {
  if self.frozen {
    return Err(error(@core.RegistryFrozen))
  }
  let index : Map[@core.TypeRef, @core.TypeDesc] = Map([])
  let queue : Array[@core.TypeDesc] = []
  for tag in [@core.BuiltinTag::Unit, Bool, Int, Int64, Double, String] {
    if queue.length() >= self.limits.nodes {
      return Err(error(@core.LimitExceeded))
    }
    let type_ref = @core.TypeRef::builtin(tag, []).unwrap()
    let desc = @core.TypeDesc::builtin(type_ref).unwrap()
    index.set(type_ref, desc)
    queue.push(desc)
  }
  for type_ref, desc in self.roots {
    if queue.length() >= self.limits.nodes {
      return Err(error(@core.LimitExceeded))
    }
    let key = type_ref.type_key().unwrap()
    match declaration_check(self.declarations.get(key).unwrap(), desc) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    index.set(type_ref, desc)
    queue.push(desc)
  }
  let mut cursor = 0
  let mut edges = 0
  while cursor < queue.length() {
    let refs = match references(queue[cursor], self.limits.edges - edges) {
      Ok(refs) => refs
      Err(e) => return Err(e)
    }
    edges = edges + refs.length()
    for type_ref in refs {
      if type_ref.type_key() is Some(key) {
        if self.declarations.get(key) is Some(decl) {
          if decl.declaration_arity() != type_ref.args().length() {
            return Err(error(@core.InvalidArity))
          }
        }
        if !index.contains(type_ref) {
          return Err(error(@core.UnresolvedType))
        }
      } else if !index.contains(type_ref) {
        if queue.length() >= self.limits.nodes {
          return Err(error(@core.LimitExceeded))
        }
        let desc = @core.TypeDesc::builtin(type_ref).unwrap()
        index.set(type_ref, desc)
        queue.push(desc)
      }
    }
    cursor = cursor + 1
  }
  let memo : Map[(@core.TypeRef, @core.TypeRef), Int32] = Map([])
  queue.sort_by(fn(a, b) { compare_ref(a.type_ref(), b.type_ref(), memo) })
  self.frozen = true
  Ok({ index, ordered: queue, })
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
    Some(desc) => Ok(desc)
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

///|
fn tag_rank(tag : @core.BuiltinTag) -> Int32 {
  match tag {
    Unit => 0
    Bool => 1
    Int => 2
    Int64 => 3
    Double => 4
    String => 5
    Array => 6
    Option => 7
    Result => 8
  }
}

///|
/// Identity tokens are ASCII; compare code units before considering length.
fn compare_ascii(a : String, b : String) -> Int32 {
  let aa : Array[Char] = []
  let bb : Array[Char] = []
  for c in a.iter() {
    aa.push(c)
  }
  for c in b.iter() {
    bb.push(c)
  }
  let common = aa.length().min(bb.length())
  for i in 0..<common {
    if aa[i] < bb[i] {
      return -1
    }
    if aa[i] > bb[i] {
      return 1
    }
  }
  aa.length().compare(bb.length())
}

///|
/// Memoized structural lexicographic comparison does not expand shared DAGs.
fn compare_ref(
  a : @core.TypeRef,
  b : @core.TypeRef,
  memo : Map[(@core.TypeRef, @core.TypeRef), Int32],
) -> Int32 {
  if a == b {
    return 0
  }
  if memo.get((a, b)) is Some(order) {
    return order
  }
  let mut order = match (a.builtin_tag(), b.builtin_tag()) {
    (Some(at), Some(bt)) => tag_rank(at).compare(tag_rank(bt))
    (Some(_), None) => -1
    (None, Some(_)) => 1
    (None, None) => {
      let ak = a.type_key().unwrap()
      let bk = b.type_key().unwrap()
      let ns = compare_ascii(ak.namespace_name(), bk.namespace_name())
      if ns != 0 {
        ns
      } else {
        let name = compare_ascii(ak.name(), bk.name())
        if name != 0 {
          name
        } else {
          ak.schema_version().compare(bk.schema_version())
        }
      }
    }
  }
  if order == 0 {
    let aa = a.args()
    let ba = b.args()
    for i in 0..<aa.length().min(ba.length()) {
      order = compare_ref(aa[i], ba[i], memo)
      if order != 0 {
        break
      }
    }
    if order == 0 {
      order = aa.length().compare(ba.length())
    }
  }
  memo.set((a, b), order)
  order
}
