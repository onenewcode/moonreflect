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
