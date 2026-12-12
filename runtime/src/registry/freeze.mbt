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
  let mut node_count : Int32 = 0
  for tag in [@core.BuiltinTag::Unit, Bool, Int, Int64, Double, String] {
    let next_nodes = @transition.reserve_node(node_count, self.limits.nodes)
    if next_nodes < 0 {
      return Err(error(@core.LimitExceeded))
    }
    node_count = next_nodes
    let type_ref = @core.TypeRef::builtin(tag, []).unwrap()
    let desc = @core.TypeDesc::builtin(type_ref).unwrap()
    index.set(type_ref, desc)
    queue.push(desc)
  }
  for type_ref, desc in self.roots {
    let next_nodes = @transition.reserve_node(node_count, self.limits.nodes)
    if next_nodes < 0 {
      return Err(error(@core.LimitExceeded))
    }
    node_count = next_nodes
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
    let next_edges = @transition.record_edges(
      edges,
      refs.length(),
      self.limits.edges,
    )
    if next_edges < 0 {
      return Err(error(@core.LimitExceeded))
    }
    edges = next_edges
    for type_ref in refs {
      if type_ref.type_key() is Some(key) {
        let declaration = self.declarations.get(key)
        let resolution = @transition.resolve_named(
          declaration is Some(_),
          match declaration {
            Some(decl) => decl.declaration_arity() == type_ref.args().length()
            None => true
          },
          index.contains(type_ref),
        )
        if resolution == -2 {
          return Err(error(@core.InvalidArity))
        }
        if resolution == -1 {
          return Err(error(@core.UnresolvedType))
        }
      } else if !index.contains(type_ref) {
        let next_nodes = @transition.reserve_node(node_count, self.limits.nodes)
        if next_nodes < 0 {
          return Err(error(@core.LimitExceeded))
        }
        node_count = next_nodes
        let desc = @core.TypeDesc::builtin(type_ref).unwrap()
        index.set(type_ref, desc)
        queue.push(desc)
      }
    }
    cursor = cursor + 1
  }
  let memo : Map[(@core.TypeRef, @core.TypeRef), Int32] = Map([])
  queue.sort_by(fn(a, b) { compare_ref(a.type_ref(), b.type_ref(), memo) })
  if !@transition.freeze_commit(self.frozen, true) {
    return Err(error(@core.RegistryFrozen))
  }
  self.frozen = true
  Ok({ index, ordered: queue, })
}
