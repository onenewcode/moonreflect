///|
fn tag_rank(tag : @core.BuiltinTag) -> Int32 {
  let kind : @order.BuiltinTagKind = match tag {
    Unit => Unit
    Bool => Bool
    Int => Int
    Int64 => Int64
    Double => Double
    String => String
    Array => Array
    Option => Option
    Result => Result
  }
  @order.tag_rank(kind)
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
    let cmp = @order.compare_int32(aa[i].to_int(), bb[i].to_int())
    if cmp != 0 {
      return cmp
    }
  }
  @order.compare_int32(aa.length(), bb.length())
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
    (Some(at), Some(bt)) => @order.compare_int32(tag_rank(at), tag_rank(bt))
    (Some(_), None) => -1
    (None, Some(_)) => 1
    (None, None) => {
      let ak = a.type_key().unwrap()
      let bk = b.type_key().unwrap()
      let ns = compare_ascii(ak.namespace_name(), bk.namespace_name())
      let name = if ns != 0 { 0 } else { compare_ascii(ak.name(), bk.name()) }
      let version = if ns != 0 || name != 0 {
        0
      } else {
        @order.compare_int32(ak.schema_version(), bk.schema_version())
      }
      @order.compare_step(ns, @order.compare_step(name, version))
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
      order = @order.compare_int32(aa.length(), ba.length())
    }
  }
  memo.set((a, b), order)
  order
}
