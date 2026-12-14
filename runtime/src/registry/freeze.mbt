///|
fn[Member] collect_group(
  members : Array[Member],
  project : (Member) -> @core.TypeRef,
  used : Int32,
  budget : Int32,
  groups : Array[ReadOnlyArray[@core.TypeRef]]?,
) -> Int32 {
  let next = @transition.record_edges(used, members.length(), budget)
  if next >= 0 && groups is Some(output) {
    output.push(
      ReadOnlyArray::makei(members.length(), fn(index) {
        project(members[index])
      }),
    )
  }
  next
}

///|
/// Check each collection before projecting it. Staging needs just the count.
/// Freeze also retains the admitted groups in declaration order.
fn references(
  desc : @core.TypeDesc,
  budget : Int32,
  groups : Array[ReadOnlyArray[@core.TypeRef]]?,
) -> Result[Int32, @core.ReflectError] {
  let mut count = collect_group(
    desc.type_ref().args(),
    fn(item) { item },
    0,
    budget,
    groups,
  )
  if count < 0 {
    return Err(error(@core.LimitExceeded))
  }
  match desc.fields() {
    Ok(fields) => {
      count = collect_group(
        fields,
        @core.FieldDesc::type_ref,
        count,
        budget,
        groups,
      )
      if count < 0 {
        return Err(error(@core.LimitExceeded))
      }
    }
    Err(_) =>
      match desc.cases() {
        Ok(cases) =>
          for case in cases {
            let payload = case.payload()
            match payload.items() {
              Ok(items) =>
                count = collect_group(
                  items,
                  fn(item) { item },
                  count,
                  budget,
                  groups,
                )
              Err(_) =>
                match payload.fields() {
                  Ok(fields) =>
                    count = collect_group(
                      fields,
                      @core.FieldDesc::type_ref,
                      count,
                      budget,
                      groups,
                    )
                  Err(_) => ()
                }
            }
            if count < 0 {
              return Err(error(@core.LimitExceeded))
            }
          }
        Err(_) => ()
      }
  }
  Ok(count)
}

///|
/// Resolve the finite graph and consume this builder on success. Include all
/// submitted Named and container roots, six scalars, and synthesize reachable Builtin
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
  let registry = self.registration.freeze(self.limits)
  let prior = @transition.Open(self.registration)
  match prior.seal(registry is Ok(_)) {
    Open(_) => ()
    Frozen => self.frozen = true
  }
  registry
}

///|
fn Registration::freeze(
  self : Registration,
  limits : GraphLimits,
) -> Result[Registry, @core.ReflectError] {
  let index : Map[@core.TypeRef, Int32] = Map([])
  let queue : Array[@core.TypeDesc] = []
  let occurrences : Array[@transition.Occurrence[@core.TypeRef]] = []
  let mut progress = @transition.GraphProgress::new(limits.nodes, limits.edges)
  for tag in [@core.BuiltinTag::Unit, Bool, Int, Int64, Double, String] {
    progress = match progress.reserve() {
      Some(next) => next
      None => return Err(error(@core.LimitExceeded))
    }
    let type_ref = @core.TypeRef::builtin(tag, []).unwrap()
    let desc = @core.TypeDesc::builtin(type_ref).unwrap()
    index.set(type_ref, queue.length())
    queue.push(desc)
  }
  for type_ref, desc in self.roots.iter2() {
    progress = match progress.reserve() {
      Some(next) => next
      None => return Err(error(@core.LimitExceeded))
    }
    let key = type_ref.type_key().unwrap()
    match declaration_check(self.declarations.get(key).unwrap(), desc) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    index.set(type_ref, queue.length())
    queue.push(desc)
  }
  let named_end = queue.length()
  for type_ref, desc in self.containers.iter2() {
    progress = match progress.reserve() {
      Some(next) => next
      None => return Err(error(@core.LimitExceeded))
    }
    index.set(type_ref, queue.length())
    queue.push(desc)
  }
  while progress.pending_index() is Some(cursor) {
    let admitted = []
    let count = match
      references(queue[cursor], progress.remaining_edges(), Some(admitted)) {
      Ok(count) => count
      Err(e) => return Err(e)
    }
    progress = match progress.charge(count) {
      Some(next) => next
      None => return Err(error(@core.LimitExceeded))
    }
    let groups = ReadOnlyArray::from_array(admitted)
    let mut position = @transition.first_reference(groups)
    while position is Some(edge) {
      let type_ref = groups[edge.group][edge.offset]
      let known = index.get(type_ref)
      if type_ref.type_key() is Some(key) {
        let declaration = self.declarations.get(key)
        let resolution = @transition.resolve_named(
          declaration is Some(_),
          match declaration {
            Some(decl) => decl.declaration_arity() == type_ref.args().length()
            None => true
          },
          known is Some(_),
        )
        if resolution == -2 {
          return Err(error(@core.InvalidArity))
        }
        if resolution == -1 {
          return Err(error(@core.UnresolvedType))
        }
      }
      let target = match known {
        Some(slot) => slot
        None => {
          progress = match progress.reserve() {
            Some(next) => next
            None => return Err(error(@core.LimitExceeded))
          }
          let slot = queue.length()
          let desc = @core.TypeDesc::builtin(type_ref).unwrap()
          index.set(type_ref, slot)
          queue.push(desc)
          slot
        }
      }
      occurrences.push({ owner: cursor, target, reference: type_ref, })
      position = edge.next(groups)
    }
    progress = progress.complete()
  }
  let nodes = ReadOnlyArray::from_array(queue)
  let vertices : ReadOnlyArray[@transition.Vertex[@core.TypeRef]] = ReadOnlyArray::makei(
    nodes.length(),
    fn(slot) {
      let identity = nodes[slot].type_ref()
      {
        identity,
        slot: index.get(identity).unwrap_or(-1),
        named: identity.type_key() is Some(_),
      }
    },
  )
  if !progress.verify_closure(
      vertices,
      named_end,
      6 + self.nodes,
      ReadOnlyArray::from_array(occurrences),
    ) {
    return Err(error(@core.DescriptorConflict))
  }
  let memo : Map[(@core.TypeRef, @core.TypeRef), Int32] = Map([])
  queue.sort_by(fn(a, b) { compare_ref(a.type_ref(), b.type_ref(), memo) })
  Ok({ index, nodes, ordered: queue, })
}
