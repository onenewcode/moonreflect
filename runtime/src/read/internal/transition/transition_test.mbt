///|
test "registration commit is atomic at inclusive node and edge limits" {
  assert_eq(@transition.commit_add(false, 2, 3, 1, 2, 3, 5), 5)
  assert_eq(@transition.commit_add(false, 3, 3, 1, 0, 3, 5), -1)
  assert_eq(@transition.commit_add(false, 2, 5, 0, 1, 3, 5), -1)
  assert_eq(@transition.commit_add(true, 0, 0, 0, 0, 3, 5), -2)
}

///|
test "graph work-list reservations reject before mutation" {
  assert_eq(@transition.reserve_node(0, 1), 1)
  assert_eq(@transition.reserve_node(1, 1), -1)
  assert_eq(@transition.record_edges(4, 1, 5), 5)
  assert_eq(@transition.record_edges(5, 1, 5), -1)
}

///|
test "named edge resolution preserves error precedence" {
  assert_eq(@transition.resolve_named(true, false, false), -2)
  assert_eq(@transition.resolve_named(true, true, false), -1)
  assert_eq(@transition.resolve_named(false, false, true), 0)
}

///|
test "freeze commit is the only successful state transition" {
  assert_true(@transition.freeze_commit(false, true))
  assert_false(@transition.freeze_commit(false, false))
  assert_false(@transition.freeze_commit(true, true))
}

///|
test "submission compares complete descriptors and distinguishes absence" {
  let incoming = (17, [3, 4])
  assert_true(@transition.classify_submission(None, incoming) is NewRoot)
  assert_true(
    @transition.classify_submission(Some((17, [3, 4])), incoming) is Repeated,
  )
  assert_true(
    @transition.classify_submission(Some((17, [4, 3])), incoming) is Conflicting,
  )
}

///|
test "immutable submission replacement preserves failed batches and seals" {
  let open = @transition.Open(3)
  let frozen : @transition.Transaction[Int32] = @transition.Frozen
  assert_true(open.publish(None) == @transition.Open(3))
  assert_true(open.publish(Some(4)) == @transition.Open(4))
  assert_true(frozen.publish(Some(4)) == @transition.Frozen)
  assert_true(open.seal(false) == @transition.Open(3))
  assert_true(open.seal(true) == @transition.Frozen)
  assert_true(frozen.seal(false) == @transition.Frozen)
}

///|
test "reference cursor returns each occurrence across empty groups" {
  let absent : ReadOnlyArray[ReadOnlyArray[Int32]] = []
  let empty : ReadOnlyArray[ReadOnlyArray[Int32]] = [[], []]
  let groups : ReadOnlyArray[ReadOnlyArray[Int32]] = [
    [],
    [5, 5],
    [],
    [],
    [9],
    [5, 7],
    [],
  ]
  assert_true(@transition.first_reference(absent) is None)
  assert_true(@transition.first_reference(empty) is None)
  let positions = []
  let mut current = @transition.first_reference(groups)
  while current is Some(cursor) {
    positions.push(
      (cursor.group, cursor.offset, groups[cursor.group][cursor.offset]),
    )
    current = cursor.next(groups)
  }
  assert_eq(positions, [(1, 0, 5), (1, 1, 5), (4, 0, 9), (5, 0, 5), (5, 1, 7)])
}

///|
test "graph progress charges edges and advances one pending node at a time" {
  let empty = @transition.GraphProgress::new(2, 1)
  assert_eq(empty.pending_index(), None)
  let first = empty.reserve().unwrap()
  assert_eq(first.pending_index(), Some(0))
  assert_eq(first.remaining_edges(), 1)
  let charged = first.charge(1).unwrap()
  assert_eq(charged.remaining_edges(), 0)
  assert_true(charged.charge(1) is None)
  let second = charged.reserve().unwrap()
  assert_true(second.reserve() is None)
  let pending_second = second.complete()
  assert_eq(pending_second.pending_index(), Some(1))
  let drained = pending_second.complete()
  assert_eq(drained.pending_index(), None)
  assert_eq(drained.complete().pending_index(), None)
  assert_eq(drained.complete().remaining_edges(), 0)
}

///|
fn closed_progress(nodes : Int32, edges : Int32) -> @transition.GraphProgress {
  let mut progress = @transition.GraphProgress::new(nodes, edges)
  for _ in 0..<nodes {
    progress = progress.reserve().unwrap().complete()
  }
  progress.charge(edges).unwrap()
}

///|
fn graph_vertices(nodes : Int32) -> ReadOnlyArray[@transition.Vertex[Int32]] {
  ReadOnlyArray::makei(nodes, fn(slot) {
    { identity: 100 + slot, slot, named: slot == 6, }
  })
}

///|
test "closure requires six scalars, all roots and a drained queue" {
  let empty = graph_vertices(6)
  assert_true(closed_progress(6, 0).verify_closure(empty, 6, 6, []))
  assert_false(closed_progress(6, 0).verify_closure(empty, 5, 5, []))
  assert_false(closed_progress(6, 0).verify_closure(empty, 7, 7, []))
  let single = graph_vertices(7)
  assert_true(closed_progress(7, 0).verify_closure(single, 7, 7, []))
  assert_false(closed_progress(7, 0).verify_closure(single, 6, 6, []))
  assert_false(closed_progress(7, 0).verify_closure(empty, 6, 6, []))
  let mut pending = @transition.GraphProgress::new(7, 0)
  for _ in 0..<7 {
    pending = pending.reserve().unwrap()
  }
  assert_false(pending.verify_closure(single, 7, 7, []))
}

///|
test "closure distinguishes explicit builtin roots from discovered nodes" {
  let vertices = graph_vertices(9)
  let progress = closed_progress(9, 1)
  let edge : @transition.Occurrence[Int32] = {
    owner: 7,
    target: 8,
    reference: 108,
  }
  assert_true(progress.verify_closure(vertices, 7, 8, [edge]))
  assert_false(progress.verify_closure(vertices, 7, 7, [edge]))
  assert_false(progress.verify_closure(vertices, 8, 8, [edge]))
  assert_false(progress.verify_closure(vertices, 7, 6, [edge]))
  assert_false(progress.verify_closure(vertices, 6, 8, [edge]))
}

///|
test "closure matches all occurrences and rejects wrong identities or slots" {
  let vertices = graph_vertices(9)
  let first : @transition.Occurrence[Int32] = {
    owner: 6,
    target: 7,
    reference: 107,
  }
  let second : @transition.Occurrence[Int32] = {
    owner: 7,
    target: 8,
    reference: 108,
  }
  let progress = closed_progress(9, 3)
  assert_true(progress.verify_closure(vertices, 7, 7, [first, first, second]))
  assert_false(progress.verify_closure(vertices, 7, 7, [first, second]))
  assert_false(progress.verify_closure(vertices, 7, 7, [second, first, first]))
  assert_false(progress.verify_closure(vertices, 7, 7, [first, first, first]))
  let invalid : Array[@transition.Occurrence[Int32]] = [
    { owner: 7, target: 7, reference: 108, },
    { owner: 8, target: 8, reference: 108, },
    { owner: 7, target: -1, reference: 108, },
    { owner: 7, target: 9, reference: 109, },
    { owner: -1, target: 8, reference: 108, },
    { owner: 7, target: 8, reference: 107, },
  ]
  for bad in invalid {
    assert_false(progress.verify_closure(vertices, 7, 7, [first, first, bad]))
  }
  let incorrect = ReadOnlyArray::makei(9, fn(slot) {
    if slot == 8 {
      @transition.Vertex::{ identity: 108, slot: 7, named: false, }
    } else {
      vertices[slot]
    }
  })
  assert_false(progress.verify_closure(incorrect, 7, 7, [first, first, second]))
}
