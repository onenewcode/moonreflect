///|
test "closure refuses missing, premature, mismatched and unprocessed references" {
  let keys : ReadOnlyArray[Int32] = [2, 3]
  let root = Visit::Reference(-1, 0, 2)
  let edge = Visit::Reference(0, 1, 3)
  let back = Visit::Reference(1, 0, 2)
  assert_true(
    closed_worklist(keys, [
      root,
      Drained(-1),
      edge,
      Drained(0),
      back,
      Drained(1),
    ]),
  )
  assert_false(
    closed_worklist(keys, [Drained(-1), edge, Drained(0), Drained(1)]),
  )
  assert_false(
    closed_worklist(keys, [root, edge, Drained(-1), Drained(0), Drained(1)]),
  )
  assert_false(
    closed_worklist(keys, [
      root,
      Drained(-1),
      Reference(0, 1, 2),
      Drained(0),
      Drained(1),
    ]),
  )
  assert_false(closed_worklist(keys, [root, Drained(-1), edge, Drained(0)]))
  assert_false(
    closed_worklist(keys, [root, Drained(-1), edge, Drained(1), Drained(0)]),
  )
  let empty : ReadOnlyArray[Int32] = []
  assert_true(closed_worklist(empty, [Drained(-1)]))
}
