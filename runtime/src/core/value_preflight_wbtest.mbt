///|
priv struct ProjectionRun {
  result : Result[Value, ReflectError]
  copies : Int32
  constructions : Int32
}

///|
fn instrument_fields(
  desc : TypeDesc,
  case_id : Int32?,
  fields : Array[(Int32, Value)],
) -> ProjectionRun {
  let mut copies = 0
  let mut constructions = 0
  let result = project_fields(
    desc,
    case_id,
    fields,
    freeze=fn(source) {
      copies += 1
      freeze_collection(source)
    },
    construct=fn(type_ref, projection) {
      constructions += 1
      build_projection(type_ref, projection)
    },
  )
  { result, copies, constructions, }
}

///|
fn instrument_items(input : ItemInput, items : Array[Value]) -> ProjectionRun {
  let mut copies = 0
  let mut constructions = 0
  let result = project_items(
    input,
    items,
    freeze=fn(source) {
      copies += 1
      freeze_collection(source)
    },
    construct=fn(type_ref, projection) {
      constructions += 1
      build_projection(type_ref, projection)
    },
  )
  { result, copies, constructions, }
}

///|
fn rejected_before_copy(
  run : ProjectionRun,
  code : ErrorCode,
  path : Array[PathSegment],
) -> Unit raise {
  assert_true(composite_error_is(run.result, code, path))
  assert_eq(run.copies, 0)
  assert_eq(run.constructions, 0)
}

///|
test "all four preflights reject before copying inputs or constructing a parent" {
  let child = composite_named("ProjectionTree")
  let fields = [
    composite_ok(FieldDesc::new(31, "left", child)),
    composite_ok(FieldDesc::new(17, "right", child)),
  ]
  let record = composite_record("ProjectionPair", fields)
  let choices = composite_ok(
    TypeDesc::enumeration(child, 0, [
      composite_case(1, "Leaf", CasePayload::unit()),
      composite_case(
        2,
        "Pair",
        composite_ok(CasePayload::tuple([child, child])),
      ),
      composite_case(3, "NamedPair", composite_ok(CasePayload::named(fields))),
      composite_case(4, "Branch", composite_ok(CasePayload::tuple([child]))),
    ]),
  )
  let array = ArrayInput(composite_builtin(Array, [child]))
  let tuple = TupleInput(choices, 2)
  let leaf = composite_ok(Value::enum_unit(choices, 1))
  let bad = Value::bool(false)
  let mut deep = leaf
  let mut large = leaf
  for _ in 0..<64 {
    deep = composite_ok(Value::enum_tuple(choices, 4, [deep]))
  }
  for _ in 0..<15 {
    large = composite_ok(Value::enum_tuple(choices, 2, [large, large]))
  }
  assert_eq(deep.depth(), 64)
  assert_eq(large.node_count(), 65535)
  let many_fields = Array::make(10001, (31, bad))
  let many_items = Array::make(10001, bad)
  for
    run in [
      instrument_fields(choices, None, many_fields),
      instrument_fields(record, Some(3), many_fields),
      instrument_items(TupleInput(record, 2), many_items),
      instrument_items(ArrayInput(child), many_items),
    ] {
    rejected_before_copy(run, LimitExceeded, [])
  }
  for
    run in [
      instrument_fields(choices, None, []),
      instrument_fields(record, Some(3), []),
      instrument_items(TupleInput(record, 2), []),
      instrument_items(ArrayInput(child), []),
    ] {
    rejected_before_copy(run, KindMismatch, [])
  }
  for
    run in [
      instrument_fields(choices, Some(99), []),
      instrument_items(TupleInput(choices, 99), []),
    ] {
    rejected_before_copy(run, UnknownCase, [])
  }
  for
    run in [
      instrument_fields(choices, Some(1), []),
      instrument_items(TupleInput(choices, 1), []),
    ] {
    rejected_before_copy(run, TypeMismatch, [Case(1)])
  }
  rejected_before_copy(instrument_items(tuple, [bad]), TypeMismatch, [Case(2)])
  for
    (desc, selected, prefix) in [
      (record, None, []),
      (choices, Some(3), [Case(3)]),
    ] {
    for invalid in [[], [(31, bad), (99, deep)], [(17, leaf), (31, leaf)]] {
      rejected_before_copy(
        instrument_fields(desc, selected, invalid),
        TypeMismatch,
        prefix,
      )
    }
    for
      (first, second, code, id) in [
        (bad, deep, TypeMismatch, 31),
        (leaf, bad, TypeMismatch, 17),
        (deep, bad, LimitExceeded, 31),
        (leaf, deep, LimitExceeded, 17),
        (large, large, LimitExceeded, 17),
      ] {
      rejected_before_copy(
        instrument_fields(desc, selected, [(31, first), (17, second)]),
        code,
        prefix + [Field(id)],
      )
    }
  }
  for (input, prefix) in [(array, []), (tuple, [Case(2)])] {
    for
      (first, second, code, index) in [
        (bad, deep, TypeMismatch, 0),
        (leaf, bad, TypeMismatch, 1),
        (deep, bad, LimitExceeded, 0),
        (leaf, deep, LimitExceeded, 1),
        (large, large, LimitExceeded, 1),
      ] {
      rejected_before_copy(
        instrument_items(input, [first, second]),
        code,
        prefix + [Index(index)],
      )
    }
  }
  for
    run in [
      instrument_fields(record, None, [(31, leaf), (17, leaf)]),
      instrument_fields(choices, Some(3), [(31, leaf), (17, leaf)]),
      instrument_items(tuple, [leaf, leaf]),
      instrument_items(array, [leaf, leaf]),
    ] {
    assert_eq(run.copies, 1)
    assert_eq(run.constructions, 1)
    assert_eq(composite_ok(run.result).node_count(), 3)
  }
}
