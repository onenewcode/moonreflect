///|
const MAX_ARGUMENTS : Int32 = 256

///|
/// Logical identity of one explicit synchronous operation. Equality and hashing
/// include the namespace, name and version. Keys carry no execution authority.
#derive(Eq, Hash)
struct CallableKey {
  namespace_value : String
  name_value : String
  version_value : Int32
}

///|
fn valid_identifier(name : String) -> Bool {
  let mut first = true
  for ch in name.iter() {
    if ch >= 'a' && ch <= 'z' {
      first = false
    } else if first || (ch != '_' && (ch < '0' || ch > '9')) {
      return false
    }
  }
  !first
}

///|
/// Use a dot-separated namespace of `[a-z][a-z0-9_]*` segments, a single such
/// name and a positive version. Violations return `InvalidCallable` at
/// Registration with no argument or path. Strings are immutable.
pub fn CallableKey::new(
  namespace_name : String,
  name : String,
  version : Int32,
) -> Result[CallableKey, CallError] {
  if !valid_identifier(name) ||
    @core.TypeKey::new(namespace_name, "Callable", version) is Err(_) {
    return Err(registration_error(InvalidCallable, None))
  }
  Ok({
    namespace_value: namespace_name,
    name_value: name,
    version_value: version,
  })
}

///|
/// Return the immutable namespace used for lookup.
pub fn CallableKey::namespace_name(self : CallableKey) -> String {
  self.namespace_value
}

///|
/// Return the immutable public operation name.
pub fn CallableKey::name(self : CallableKey) -> String {
  self.name_value
}

///|
/// Return the positive version that distinguishes this operation from revisions.
pub fn CallableKey::version(self : CallableKey) -> Int32 {
  self.version_value
}

///|
/// One explicitly public position in a signature. Its stable ID and name are
/// descriptive. The codec receives arguments in array order.
struct Parameter {
  id_value : Int32
  name_value : String
  declared : @core.TypeRef
}

///|
/// Pair a positive ID and `[a-z][a-z0-9_]*` name with an immutable closed
/// schema identity. Invalid tokens return `InvalidCallable` at Registration,
/// before the parameter is associated with an argument index.
pub fn Parameter::new(
  id : Int32,
  name : String,
  type_ref : @core.TypeRef,
) -> Result[Parameter, CallError] {
  if id <= 0 || !valid_identifier(name) {
    return Err(registration_error(InvalidCallable, None))
  }
  Ok({ id_value: id, name_value: name, declared: type_ref, })
}

///|
/// Return the positive ID used to describe this parameter across versions.
pub fn Parameter::id(self : Parameter) -> Int32 {
  self.id_value
}

///|
/// Return the immutable name opted in by the owner.
pub fn Parameter::name(self : Parameter) -> String {
  self.name_value
}

///|
/// Return the immutable schema required at this argument position.
pub fn Parameter::type_ref(self : Parameter) -> @core.TypeRef {
  self.declared
}

///|
/// Immutable projection of one owner-approved synchronous signature. All
/// parameter, return, business error and optional receiver types are public
/// to holders of a grant for this entry. A signature contains no receiver.
struct CallableDesc {
  identity : CallableKey
  ordered : Array[Parameter]
  result : @core.TypeRef
  business : @core.TypeRef
  receiver : @core.TypeRef?
}

///|
/// Declare ordered parameters, result and business error schemas. Pass `None`
/// to keep the receiver identity private or for a free function. Before copying
/// the parameter array, reject more than 256 positions with `LimitExceeded`.
/// A repeated ID or name yields `InvalidCallable` at its second zero-based
/// position. Both errors occur at Registration with an empty path. Empty
/// signatures are valid. Freeze resolves the immutable schema references.
///
/// ```mbt check
/// test {
///   let key = @callable.CallableKey::new("example.api", "read", 1).unwrap()
///   let unit = @core.TypeRef::builtin(@core.Unit, []).unwrap()
///   let desc = @callable.CallableDesc::new(key, [], unit, unit, None).unwrap()
///   assert_true(desc.key() == key && desc.is_synchronous())
///   assert_eq(desc.parameters().length(), 0)
/// }
/// ```
pub fn CallableDesc::new(
  key : CallableKey,
  parameters : Array[Parameter],
  result : @core.TypeRef,
  business : @core.TypeRef,
  receiver : @core.TypeRef?,
) -> Result[CallableDesc, CallError] {
  if parameters.length() > MAX_ARGUMENTS {
    return Err(registration_error(LimitExceeded, None))
  }
  let ids : Map[Int32, Unit] = Map([])
  let names : Map[String, Unit] = Map([])
  for index, parameter in parameters {
    if ids.contains(parameter.id()) || names.contains(parameter.name()) {
      return Err(registration_error(InvalidCallable, Some(index)))
    }
    ids[parameter.id()] = ()
    names[parameter.name()] = ()
  }
  Ok({ identity: key, ordered: parameters.copy(), result, business, receiver, })
}

///|
/// Return the immutable key of this signature.
pub fn CallableDesc::key(self : CallableDesc) -> CallableKey {
  self.identity
}

///|
/// Copy the ordered array. Its elements share only immutable signature data.
pub fn CallableDesc::parameters(self : CallableDesc) -> Array[Parameter] {
  self.ordered.copy()
}

///|
/// Return the immutable type expected from a successful result adapter.
pub fn CallableDesc::result_type(self : CallableDesc) -> @core.TypeRef {
  self.result
}

///|
/// Return the immutable type used to project all owner business rejections.
pub fn CallableDesc::business_type(self : CallableDesc) -> @core.TypeRef {
  self.business
}

///|
/// Return the explicitly public receiver identity, if any. A hidden receiver
/// and a free function both yield `None`.
pub fn CallableDesc::receiver_type(self : CallableDesc) -> @core.TypeRef? {
  self.receiver
}

///|
/// All supported operations execute synchronously on the caller's stack.
pub fn CallableDesc::is_synchronous(_self : CallableDesc) -> Bool {
  true
}
