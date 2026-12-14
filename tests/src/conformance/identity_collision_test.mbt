///|
#derive(Eq)
priv struct CollidingIdentity {
  value : @core.TypeRef
}

///|
impl Hash for CollidingIdentity with fn hash_combine(_self, hasher) {
  hasher.combine_int(0)
}

///|
test "RF-ID-01/colliding buckets retain every label component and ordered edge" {
  let integer = int_ref()
  let text = expect_ok(@core.TypeRef::builtin(@core.String, []))
  let root = expect_ok(@core.TypeKey::new("example.model", "Root", 1))
  let arguments = [integer, text, integer]
  let original = expect_ok(@core.TypeRef::named(root, arguments))
  let identities = [
    original,
    expect_ok(@core.TypeRef::named(root, [integer, text, text])),
    expect_ok(@core.TypeRef::named(root, [integer, integer, text])),
    expect_ok(@core.TypeRef::named(root, [integer, text])),
    expect_ok(@core.TypeRef::named(root, [text, integer, text])),
    expect_ok(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("other.model", "Root", 1)),
        arguments,
      ),
    ),
    expect_ok(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("example.model", "Roots", 1)),
        arguments,
      ),
    ),
    expect_ok(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("example.model", "Root", 2)),
        arguments,
      ),
    ),
    integer,
    text,
    expect_ok(
      @core.TypeRef::named(
        expect_ok(@core.TypeKey::new("example.model", "Int", 1)),
        [],
      ),
    ),
  ]
  let entries : Map[CollidingIdentity, Int32] = Map([])
  let collision = Hash::hash(CollidingIdentity::{ value: original, })
  for position, value in identities {
    let key = CollidingIdentity::{ value, }
    assert_eq(Hash::hash(key), collision)
    assert_eq(entries.get(key), None)
    entries.set(key, position)
  }
  assert_eq(entries.length(), identities.length())
  for position, value in identities {
    assert_eq(entries.get({ value, }), Some(position))
  }
  let rebuilt = expect_ok(
    @core.TypeRef::named(
      expect_ok(@core.TypeKey::new("example.model", "Root", 1)),
      [
        int_ref(),
        expect_ok(@core.TypeRef::builtin(@core.String, [])),
        int_ref(),
      ],
    ),
  )
  assert_true(original == rebuilt)
  assert_eq(Hash::hash(original), Hash::hash(rebuilt))
  entries.set({ value: rebuilt, }, -1)
  assert_eq(entries.length(), identities.length())
  assert_eq(entries.get({ value: original, }), Some(-1))
  assert_eq(entries.get({ value: identities[1], }), Some(1))
}

///|
test "RF-ID-01/ordered identity buffers survive input writes and nested query writes" {
  let integer = int_ref()
  let text = expect_ok(@core.TypeRef::builtin(@core.String, []))
  let key = expect_ok(@core.TypeKey::new("example.model", "Ordered", 1))
  let arguments = [integer, text, integer]
  let child = expect_ok(@core.TypeRef::named(key, arguments))
  let pair = [child, child]
  let root = expect_ok(@core.TypeRef::builtin(@core.Result, pair))
  let original_hash = Hash::hash(root)
  arguments[1] = integer
  pair.clear()
  let returned = root.args()
  let nested = returned[0].args()
  nested[0] = text
  returned[1] = integer
  assert_true(root.args() == [child, child])
  for argument in root.args() {
    assert_true(argument.args() == [integer, text, integer])
  }
  assert_eq(Hash::hash(root), original_hash)
  assert_true(child != expect_ok(@core.TypeRef::named(key, arguments)))
  let empty = integer.args()
  empty.push(text)
  assert_true(integer.args().is_empty())
  let path = [@core.Case(2), @core.Field(3), @core.Index(4)]
  let error = @core.ReflectError::new(@core.TypeMismatch, path)
  path.clear()
  error.path()[1] = @core.Index(1)
  assert_eq(error.path(), [@core.Case(2), @core.Field(3), @core.Index(4)])
}
