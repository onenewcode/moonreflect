///|
#derive(Eq, Hash, Debug)
pub(all) enum BuiltinTag {
  Unit
  Bool
  Int
  Int64
  Double
  String
  Array
  Option
  Result
}

///|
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
#derive(Eq, Debug)
pub(all) enum PathSegment {
  Field(Int32)
  Case(Int32)
  Index(Int32)
}

///|
#derive(Eq, Debug)
struct ReflectError {
  code_value : ErrorCode
  path_value : Array[PathSegment]
}

///|
pub fn ReflectError::new(
  code : ErrorCode,
  path : Array[PathSegment],
) -> ReflectError {
  { code_value: code, path_value: path.copy(), }
}

///|
pub fn ReflectError::code(self : ReflectError) -> ErrorCode {
  self.code_value
}

///|
pub fn ReflectError::path(self : ReflectError) -> Array[PathSegment] {
  self.path_value.copy()
}

///|
#derive(Eq, Hash, Debug)
struct TypeKey {
  namespace_value : String
  name_value : String
  version_value : Int32
}

///|
fn lower(c : Char) -> Bool {
  c >= 'a' && c <= 'z'
}

///|
fn upper(c : Char) -> Bool {
  c >= 'A' && c <= 'Z'
}

///|
fn digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn valid_namespace(value : String) -> Bool {
  let mut first = true
  for c in value.iter() {
    if c == '.' {
      if first {
        return false
      }
      first = true
    } else if first {
      if !lower(c) {
        return false
      }
      first = false
    } else if !lower(c) && !digit(c) && c != '_' {
      return false
    }
  }
  !first
}

///|
fn valid_name(value : String) -> Bool {
  let mut first = true
  for c in value.iter() {
    if first {
      if !upper(c) {
        return false
      }
      first = false
    } else if !upper(c) && !lower(c) && !digit(c) && c != '_' {
      return false
    }
  }
  !first
}

///|
pub fn TypeKey::new(
  namespace_name : String,
  name : String,
  schema_version : Int32,
) -> Result[TypeKey, ReflectError] {
  if schema_version <= 0 ||
    !valid_namespace(namespace_name) ||
    !valid_name(name) {
    return Err(ReflectError::new(InvalidTypeKey, []))
  }
  Ok({
    namespace_value: namespace_name,
    name_value: name,
    version_value: schema_version,
  })
}

///|
pub fn TypeKey::namespace_name(self : TypeKey) -> String {
  self.namespace_value
}

///|
pub fn TypeKey::name(self : TypeKey) -> String {
  self.name_value
}

///|
pub fn TypeKey::schema_version(self : TypeKey) -> Int32 {
  self.version_value
}

///|
#derive(Eq, Hash)
priv enum RefLabel {
  Builtin(BuiltinTag)
  Named(TypeKey)
}

///|
/// A canonical postorder DAG node. Child indices refer only to earlier nodes.
#derive(Eq, Hash)
priv struct CanonicalNode {
  label : RefLabel
  children : Array[Int32]
}

///|
/// Abstract outside this package. All arrays are owned and never exposed.
struct TypeRef {
  repr : RefLabel
  arguments : Array[TypeRef]
  depth_cache : Int32
  canonical : Array[CanonicalNode]
  edge_count : Int32
}

///|
/// Canonical tables preserve structural equality while avoiding exponential
/// expansion when the same immutable argument is used repeatedly.
pub impl Eq for TypeRef with fn equal(self, other) {
  self.canonical == other.canonical
}

///|
pub impl Hash for TypeRef with fn hash_combine(self, hasher) {
  Hash::hash_combine(self.canonical, hasher)
}

///|
fn arity(tag : BuiltinTag) -> Int32 {
  match tag {
    Array | Option => 1
    Result => 2
    _ => 0
  }
}

///|
/// Traverse each child's finite canonical table, translating indices into a
/// new shared table. Hashes are only map accelerators; equality is structural.
fn canonicalize(
  label : RefLabel,
  args : Array[TypeRef],
) -> Result[(Array[CanonicalNode], Int32), ReflectError] {
  let nodes : Array[CanonicalNode] = []
  let indices : Map[CanonicalNode, Int32] = Map([])
  let roots : Array[Int32] = []
  let mut edges = 0
  for arg in args {
    let translation : Array[Int32] = []
    for node in arg.canonical {
      let translated = CanonicalNode::{
        label: node.label,
        children: node.children.map(fn(i) { translation[i] }),
      }
      let index = match indices.get(translated) {
        Some(index) => index
        None => {
          if nodes.length() >= 10000 || node.children.length() > 100000 - edges {
            return Err(ReflectError::new(LimitExceeded, []))
          }
          edges = edges + node.children.length()
          let index = nodes.length()
          indices.set(translated, index)
          nodes.push(translated)
          index
        }
      }
      translation.push(index)
    }
    roots.push(translation[translation.length() - 1])
  }
  if nodes.length() >= 10000 || roots.length() > 100000 - edges {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  edges = edges + roots.length()
  nodes.push({ label, children: roots, })
  Ok((nodes, edges))
}

///|
fn make_ref(
  label : RefLabel,
  args : Array[TypeRef],
) -> Result[TypeRef, ReflectError] {
  if args.length() > 10000 {
    return Err(ReflectError::new(LimitExceeded, []))
  }
  let mut depth = 0
  let mut remaining_work = 1000000 - 1 - args.length()
  for arg in args {
    if arg.depth_cache >= 64 {
      return Err(ReflectError::new(LimitExceeded, []))
    }
    depth = depth.max(arg.depth_cache + 1)
    if arg.canonical.length() > remaining_work {
      return Err(ReflectError::new(LimitExceeded, []))
    }
    remaining_work = remaining_work - arg.canonical.length()
    if arg.edge_count > remaining_work {
      return Err(ReflectError::new(LimitExceeded, []))
    }
    remaining_work = remaining_work - arg.edge_count
  }
  let (canonical, edge_count) = match canonicalize(label, args) {
    Ok(result) => result
    Err(error) => return Err(error)
  }
  let arguments = args.copy()
  Ok({ repr: label, arguments, depth_cache: depth, canonical, edge_count, })
}

///|
pub fn TypeRef::builtin(
  tag : BuiltinTag,
  args : Array[TypeRef],
) -> Result[TypeRef, ReflectError] {
  if args.length() != arity(tag) {
    return Err(ReflectError::new(InvalidArity, []))
  }
  make_ref(Builtin(tag), args)
}

///|
/// Declaration arity is checked by the registry once its declaration exists.
pub fn TypeRef::named(
  key : TypeKey,
  args : Array[TypeRef],
) -> Result[TypeRef, ReflectError] {
  make_ref(Named(key), args)
}

///|
pub fn TypeRef::builtin_tag(self : TypeRef) -> BuiltinTag? {
  match self.repr {
    Builtin(tag) => Some(tag)
    Named(_) => None
  }
}

///|
pub fn TypeRef::type_key(self : TypeRef) -> TypeKey? {
  match self.repr {
    Named(key) => Some(key)
    Builtin(_) => None
  }
}

///|
pub fn TypeRef::args(self : TypeRef) -> Array[TypeRef] {
  self.arguments.copy()
}

///|
pub fn TypeRef::depth(self : TypeRef) -> Int32 {
  self.depth_cache
}
