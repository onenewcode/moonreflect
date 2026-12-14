///|
const MAX_ENTRIES : Int32 = 10000

///|
const MAX_REFERENCES : Int32 = 100000

///|
/// A single-use owner builder for typed entries. Aliases share registrations,
/// remaining capacity and the final frozen state. Entries may hold live
/// receivers, whose lifetime and exclusive use are the owner's responsibility.
struct CallRegistryBuilder {
  entries : Map[CallableKey, CallableEntry]
  max_entries : Int32
  mut references_left : Int32
  mut frozen : Bool
}

///|
/// Start an empty registry with at most 10000 entries and 100000 direct
/// signature references. No operation is automatically discovered.
pub fn CallRegistryBuilder::new() -> CallRegistryBuilder {
  {
    entries: Map([]),
    max_entries: MAX_ENTRIES,
    references_left: MAX_REFERENCES,
    frozen: false,
  }
}

///|
/// Tighten the inclusive limits to 0..10000 entries and 0..100000 direct type
/// references. Values outside these ranges give `LimitExceeded` at Registration
/// with no argument or path. An empty builder can always be frozen.
pub fn CallRegistryBuilder::with_limits(
  max_entries : Int32,
  max_references : Int32,
) -> Result[CallRegistryBuilder, CallError] {
  if max_entries < 0 ||
    max_entries > MAX_ENTRIES ||
    max_references < 0 ||
    max_references > MAX_REFERENCES {
    return Err(registration_error(LimitExceeded, None))
  }
  Ok({
    entries: Map([]),
    max_entries,
    references_left: max_references,
    frozen: false,
  })
}

///|
fn CallableDesc::reference_count(self : CallableDesc) -> Int32 {
  self.ordered.length() + (if self.receiver is Some(_) { 3 } else { 2 })
}

///|
/// Register a complete batch or leave the builder unchanged. Check
/// `RegistryFrozen`, entry count, then each signature's reference budget and
/// key in order. Each position, result, business error and exposed receiver
/// costs one reference. Excess returns `LimitExceeded`. Any duplicate, even
/// the same entry, yields `CallableConflict`. Errors occur at Registration
/// with empty paths. Retries are allowed while open. The input array is not
/// retained. Successful entries retain their typed owner closures.
pub fn CallRegistryBuilder::add_batch(
  self : CallRegistryBuilder,
  entries : Array[CallableEntry],
) -> Result[Unit, CallError] {
  if self.frozen {
    return Err(registration_error(RegistryFrozen, None))
  }
  if entries.length() > self.max_entries - self.entries.length() {
    return Err(registration_error(LimitExceeded, None))
  }
  let mut left = self.references_left
  let pending : Map[CallableKey, Unit] = Map([])
  for entry in entries {
    let cost = entry.desc.reference_count()
    if cost > left {
      return Err(registration_error(LimitExceeded, None))
    }
    left -= cost
    let key = entry.desc.key()
    if self.entries.contains(key) || pending.contains(key) {
      return Err(registration_error(CallableConflict, None))
    }
    pending[key] = ()
  }
  for entry in entries {
    self.entries[entry.desc.key()] = entry
  }
  self.references_left = left
  Ok(())
}

///|
/// An immutable owner-approved operation set paired with the exact frozen
/// metadata used to validate its signatures. Underlying receivers can still
/// change during execution. Reading any signature requires an `InvokeGrant`.
struct CallRegistry {
  entries : Map[CallableKey, CallableEntry]
  metadata : @registry.Registry
  seal : Ref[Bool]
}

///|
/// Owner capability issued once on successful freeze. Keep it with trusted
/// policy code. It can approve any operation in its own frozen registry.
struct CallAuthority {
  registry : CallRegistry
}

///|
/// Opaque permission to read and invoke selected entries of one registry.
/// Sharing it delegates the same access. Equivalent signatures or keys in
/// another registry never convey that permission.
struct InvokeGrant {
  seal : Ref[Bool]
  allowed : Map[CallableKey, Unit]
}

///|
/// Resolve parameters in order, result, business error and any exposed
/// receiver in the exact frozen `metadata`. An absent identity returns
/// `UnknownType` at Registration with an empty path and, for a parameter, its
/// zero-based index. Failures leave the builder open for retry with repaired
/// metadata. Success permanently seals the entry table and returns the registry
/// and its sole grant issuer. Later add or freeze attempts fail `RegistryFrozen`.
pub fn CallRegistryBuilder::freeze(
  self : CallRegistryBuilder,
  metadata : @registry.Registry,
) -> Result[(CallRegistry, CallAuthority), CallError] {
  if self.frozen {
    return Err(registration_error(RegistryFrozen, None))
  }
  for _, entry in self.entries {
    let desc = entry.desc
    for index, parameter in desc.ordered {
      if metadata.lookup(parameter.type_ref()) is Err(_) {
        return Err(registration_error(UnknownType, Some(index)))
      }
    }
    if metadata.lookup(desc.result) is Err(_) ||
      metadata.lookup(desc.business) is Err(_) {
      return Err(registration_error(UnknownType, None))
    }
    if desc.receiver is Some(receiver) && metadata.lookup(receiver) is Err(_) {
      return Err(registration_error(UnknownType, None))
    }
  }
  self.frozen = true
  let registry : CallRegistry = {
    entries: self.entries,
    metadata,
    seal: Ref(false),
  }
  Ok((registry, { registry, }))
}

///|
/// Copy the selected registered keys into a fresh permission set. Repeats and
/// unknown keys are ignored. Empty input grants nothing. The input array may
/// be changed immediately after this call. Issuing one grant leaves others valid.
pub fn CallAuthority::grant(
  self : CallAuthority,
  keys : Array[CallableKey],
) -> InvokeGrant {
  let allowed : Map[CallableKey, Unit] = Map([])
  for key in keys {
    if self.registry.entries.contains(key) {
      allowed[key] = ()
    }
  }
  { seal: self.registry.seal, allowed, }
}

///|
fn CallRegistry::authorized(
  self : CallRegistry,
  key : CallableKey,
  grant : InvokeGrant,
) -> Bool {
  physical_equal(self.seal, grant.seal) && grant.allowed.contains(key)
}

///|
fn CallRegistry::resolve(
  self : CallRegistry,
  key : CallableKey,
  grant : InvokeGrant,
) -> Result[CallableEntry, CallError] {
  if self.authorized(key, grant) && self.entries.get(key) is Some(entry) {
    Ok(entry)
  } else {
    Err(pre_entry_error(CallableUnavailable, Resolve, None))
  }
}

///|
/// Read an immutable signature when authorized. Missing, hidden and unapproved
/// keys (including a grant from a different registry) all yield
/// `CallableUnavailable` at Resolve, with no index, path or execution.
pub fn CallRegistry::describe(
  self : CallRegistry,
  key : CallableKey,
  grant : InvokeGrant,
) -> Result[CallableDesc, CallError] {
  match self.resolve(key, grant) {
    Ok(entry) => Ok(entry.desc)
    Err(error) => Err(error)
  }
}
