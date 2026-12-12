///|
/// Core schema tags, separate from every Named identity, even a Named `Int`.
/// `Unit`, `Bool`, `Int`, `Int64`, `Double` and `String` take no arguments;
/// `Array` and `Option` take one element type; `Result` takes success and error
/// types in that order. Tags describe schema identity, never a cast permission.
/// Equality and hashing distinguish tags; Debug is diagnostic, not a wire format.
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
/// Immutable logical declaration identity: namespace, name and schema version.
/// Equality and hashing include all three components; equal keys hash equally.
/// Hash values and Debug text are not stable persistence formats. A key is not
/// a MoonBit type witness and cannot authorize converting an unknown value.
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
/// Validate a declaration key. `namespace_name` consists of dot-separated
/// `[a-z][a-z0-9_]*` segments, `name` matches `[A-Z][A-Za-z0-9_]*`, and
/// `schema_version` is positive. Invalid input returns `InvalidTypeKey` at [].
/// This checks schema tokens, not source-language keywords. Strings are immutable.
///
/// ```mbt check
/// test {
///   let key = @core.TypeKey::new("example.model", "Box", 1).unwrap()
///   let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
///   let box_type = @core.TypeRef::named(key, [int_type]).unwrap()
///   assert_eq(key.schema_version(), 1)
///   assert_true(box_type.type_key() == Some(key))
///   assert_true(box_type.args() == [int_type])
/// }
/// ```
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
/// Return the validated namespace string; sharing this immutable string is safe.
pub fn TypeKey::namespace_name(self : TypeKey) -> String {
  self.namespace_value
}

///|
/// Return the validated declaration name as an immutable string.
pub fn TypeKey::name(self : TypeKey) -> String {
  self.name_value
}

///|
/// Return the positive schema version; versions are part of identity.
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
/// Opaque finite schema expression with an ordered list of immutable arguments.
/// Builtin and Named labels are disjoint. Equality is structural, including all
/// ordered arguments; hashing agrees with equality but is not a stable digest.
/// Identity cannot prove that an unknown source object has a MoonBit type.
/// Construction copies arrays and getters return copies, including for nested
/// expressions, so mutable aliases cannot change an accepted identity.
struct TypeRef {
  repr : RefLabel
  arguments : Array[TypeRef]
  depth_cache : Int32
  canonical : Array[CanonicalNode]
  edge_count : Int32
}

///|
/// Compare the full label and ordered argument graph structurally. Shared
/// subexpressions do not change equality or require exponential expansion.
pub impl Eq for TypeRef with fn equal(self, other) {
  let self_builtin = match self.repr {
    Builtin(_) => true
    Named(_) => false
  }
  let other_builtin = match other.repr {
    Builtin(_) => true
    Named(_) => false
  }
  @summary.label_family_equal(self_builtin, other_builtin) &&
  self.canonical == other.canonical
}

///|
/// Hash the same structural identity used by Eq. Collisions still require Eq;
/// hash numbers are not schema IDs and have no cross-process/backend guarantee.
pub impl Hash for TypeRef with fn hash_combine(self, hasher) {
  Hash::hash_combine(self.canonical, hasher)
}

///|
fn arity(tag : BuiltinTag) -> Int32 {
  let is_unary = match tag {
    Array | Option => true
    _ => false
  }
  let is_binary = tag == Result
  @summary.builtin_arity(is_unary, is_binary)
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
/// Build a core identity with exactly the tag's argument count, otherwise
/// `InvalidArity` at []. All arguments are already immutable TypeRefs.
/// Construction then enforces depth <=64 (leaf depth 0), <=10000 arguments,
/// <=10000 canonical nodes, <=100000 canonical edges, and <=1000000 normalization
/// work units (root, direct arguments, and each argument's canonical nodes and
/// edges). Exceeding a bound returns `LimitExceeded` at [], without retaining the
/// input array. Equal boundaries are accepted; no registry lookup occurs here.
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
/// Build a Named identity from a validated key and ordered arguments. Copies
/// the argument array and enforces the same finite-graph/depth/work bounds as
/// `TypeRef::builtin`, reporting `LimitExceeded` at [] on excess. Declaration
/// existence and arity are checked by descriptors/registry, not this constructor.
pub fn TypeRef::named(
  key : TypeKey,
  args : Array[TypeRef],
) -> Result[TypeRef, ReflectError] {
  make_ref(Named(key), args)
}

///|
/// Return Some(tag) for Builtin or None for Named; no registry is consulted.
pub fn TypeRef::builtin_tag(self : TypeRef) -> BuiltinTag? {
  match self.repr {
    Builtin(tag) => Some(tag)
    Named(_) => None
  }
}

///|
/// Return the immutable Named key, or None for Builtin. This is schema identity,
/// not evidence permitting a cast of a source object.
pub fn TypeRef::type_key(self : TypeRef) -> TypeKey? {
  match self.repr {
    Named(key) => Some(key)
    Builtin(_) => None
  }
}

///|
/// Copy the ordered argument array. Elements are immutable TypeRefs, so changing
/// this array or a nested `args()` result cannot change any identity.
pub fn TypeRef::args(self : TypeRef) -> Array[TypeRef] {
  self.arguments.copy()
}

///|
/// Return cached maximum argument depth: a leaf is 0 and a parent is one plus
/// its deepest argument. Successful construction bounds this value at 64.
pub fn TypeRef::depth(self : TypeRef) -> Int32 {
  self.depth_cache
}
