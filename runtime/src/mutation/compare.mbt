///|
fn same_scalar(left : @core.Value, right : @core.Value) -> Bool {
  match left.type_ref().builtin_tag() {
    Some(@core.Unit) => right.as_unit() is Ok(_)
    Some(@core.Bool) => left.as_bool() == right.as_bool()
    Some(@core.Int) => left.as_int() == right.as_int()
    Some(@core.Int64) => left.as_int64() == right.as_int64()
    Some(@core.String) => left.as_string() == right.as_string()
    Some(@core.Double) => {
      let a = left.as_double().unwrap()
      let b = right.as_double().unwrap()
      (a.is_nan() && b.is_nan()) || a.total_compare(b) == 0
    }
    _ => false
  }
}

///|
// The source and result have both passed registry validation. Walk them in
// lockstep, substituting each preflighted edit exactly at its target. This
// avoids allocating a second patched Value tree and preserves Case locations.
fn mismatch(
  source : @core.Value,
  actual : @core.Value,
  path : Array[@core.PathSegment],
  edits : Array[Edit],
) -> Array[@core.PathSegment]? {
  let mut expected = source
  let below = []
  for edit in edits {
    if edit.target == path {
      expected = edit.value
      break
    }
    if starts_with(edit.target, path) {
      below.push(edit)
    }
  }
  if expected.type_ref() != actual.type_ref() ||
    expected.kind() != actual.kind() {
    return Some(path)
  }
  match expected.kind() {
    @core.Scalar =>
      if same_scalar(expected, actual) {
        None
      } else {
        Some(path)
      }
    @core.Option =>
      match (expected.as_option(), actual.as_option()) {
        (Ok(None), Ok(None)) => None
        (Ok(Some(left)), Ok(Some(right))) =>
          mismatch(left, right, extended(path, @core.Index(0)), below)
        _ => Some(path)
      }
    @core.Result =>
      match (expected.as_result(), actual.as_result()) {
        (Ok(Ok(left)), Ok(Ok(right))) | (Ok(Err(left)), Ok(Err(right))) =>
          mismatch(left, right, extended(path, @core.Index(0)), below)
        _ => Some(path)
      }
    @core.Struct | @core.Array | @core.Enum => {
      let parent = match expected.case_id() {
        Ok(id) => {
          if actual.case_id() != Ok(id) {
            return Some(path)
          }
          extended(path, @core.Case(id))
        }
        Err(_) => path
      }
      if expected.fields() is Ok(fields) {
        let other = actual.fields().unwrap()
        for i, (id, child) in fields {
          let child_path = extended(parent, @core.Field(id))
          if mismatch(child, other[i].1, child_path, below) is Some(location) {
            return Some(location)
          }
        }
      } else if expected.items() is Ok(items) {
        let other = actual.items().unwrap()
        if items.length() != other.length() {
          return Some(parent)
        }
        for i, child in items {
          let child_path = extended(parent, @core.Index(i))
          if mismatch(child, other[i], child_path, below) is Some(location) {
            return Some(location)
          }
        }
      }
      None
    }
  }
}
