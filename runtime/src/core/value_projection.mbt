///|
priv enum Projection {
  RecordFields(ReadOnlyArray[(Int32, Value)], ReadOnlyArray[FieldDesc])
  NamedFields(Int32, ReadOnlyArray[(Int32, Value)], ReadOnlyArray[FieldDesc])
  TupleItems(Int32, ReadOnlyArray[Value], ReadOnlyArray[TypeRef])
  Elements(ReadOnlyArray[Value], TypeRef)
}

///|
priv enum ProjectionCheck {
  InvalidShape
  WrongIdentity(Int32)
  Excess(Int32)
  Complete(Value)
}

///|
#proof_pure
fn projection_size(projection : Projection) -> Int32 {
  match projection {
    RecordFields(fields, _) => fields.length()
    NamedFields(_, fields, _) => fields.length()
    TupleItems(_, items, _) => items.length()
    Elements(items, _) => items.length()
  }
}

///|
#proof_pure
fn projected_child(projection : Projection, index : Int32) -> Value {
  match projection {
    RecordFields(fields, _) =>
      match fields[index] {
        (_, child) => child
      }
    NamedFields(_, fields, _) =>
      match fields[index] {
        (_, child) => child
      }
    TupleItems(_, items, _) => items[index]
    Elements(items, _) => items[index]
  }
}

///|
#proof_pure
fn expected_child(projection : Projection, index : Int32) -> TypeRef {
  match projection {
    RecordFields(_, fields) => fields[index].ref_value
    NamedFields(_, _, fields) => fields[index].ref_value
    TupleItems(_, _, types) => types[index]
    Elements(_, element) => element
  }
}

///|
#proof_pure
fn projected_payload(projection : Projection) -> ValuePayload {
  match projection {
    RecordFields(fields, _) => Structure(fields)
    NamedFields(case_id, fields, _) => Enumeration(case_id, EnumNamed(fields))
    TupleItems(case_id, items, _) => Enumeration(case_id, EnumTuple(items))
    Elements(items, _) => ArrayItems(items)
  }
}

///|
fn ordered_field_ids(
  fields : ReadOnlyArray[(Int32, Value)],
  expected : ReadOnlyArray[FieldDesc],
) -> Bool where {
  proof_ensure: result => result == field_ids_match(fields, expected),
} {
  if fields.length() != expected.length() {
    false
  } else {
    for index = 0; index < fields.length(); index = index + 1 {
      let (id, _) = fields[index]
      if id != expected[index].id_value {
        break false
      }
    } nobreak {
      true
    } where {
      proof_invariant: 0 <= index && index <= fields.length(),
      proof_invariant: ∀ prior : Int32,
        0 <= prior && prior < index →
        field_id_at(fields, prior) == expected[prior].id_value,
      proof_yield: result => result == field_ids_match(fields, expected),
    }
  }
}

///|
fn matches_shape(
  projection : Projection,
) -> Bool where {
  proof_ensure: result => result == projection_shape_matches(projection),
} {
  match projection {
    RecordFields(fields, expected) => ordered_field_ids(fields, expected)
    NamedFields(_, fields, expected) => ordered_field_ids(fields, expected)
    TupleItems(_, items, types) => items.length() == types.length()
    Elements(_, _) => true
  }
}

///|
fn check_value_child(
  child : Value,
  expected : TypeRef,
  nodes : Int32,
  depth : Int32,
) -> @summary.ChildCheck where {
  proof_require: summary_in_bounds(nodes, depth),
  proof_ensure: result => child_checked(child, expected, nodes, depth, result),
} {
  let same_type = identity_equal(child.type_ref_value, expected)
  if child.node_count_value < 1 ||
    child.node_count_value > 100000 ||
    child.depth_value < 0 ||
    child.depth_value > 64 {
    if same_type {
      @summary.LimitExceeded
    } else {
      @summary.TypeMismatch
    }
  } else {
    @summary.check_child(
      same_type,
      nodes,
      depth,
      child.node_count_value,
      child.depth_value,
    )
  }
}

///|
fn record_child_cost(
  projection : Projection,
  profile : FixedArray[Int32],
  index : Int32,
  next_nodes : Int32,
) -> Unit where {
  proof_require: 0 <= index &&
  index < profile.length() &&
  profile.length() == projection_size(projection) &&
  projected_prefix(projection, profile, index) &&
  child_matches_at(projection, index) &&
  child_fits(projected_child(projection, index), nodes_before(profile, index)) &&
  next_nodes ==
  nodes_before(profile, index) +
  projected_child(projection, index).node_count_value &&
  1 <= next_nodes &&
  next_nodes <= 100000,
  proof_ensure: profile.length() == projection_size(projection) &&
  projected_prefix(projection, profile, index + 1) &&
  profile[index] == next_nodes,
} {
  profile[index] = next_nodes
}

///|
fn check_projection(
  type_ref : TypeRef,
  projection : Projection,
  profile : FixedArray[Int32],
) -> ProjectionCheck where {
  proof_require: profile.length() == projection_size(projection),
  proof_ensure: result => {
    projection_checked(type_ref, projection, profile, result)
  },
} {
  if !matches_shape(projection) {
    InvalidShape
  } else {
    for index = 0, limit = profile.length(), nodes = 1, depth = 0, wrong_type = false; index <
       limit; {
      let child = projected_child(projection, index)
      let expected = expected_child(projection, index)
      match check_value_child(child, expected, nodes, depth) {
        @summary.TypeMismatch => continue index, index, nodes, depth, true
        @summary.LimitExceeded => continue index, index, nodes, depth, false
        @summary.Accepted(next_nodes, next_depth) => {
          proof_assert next_depth >= depth && next_depth > child.depth_value
          proof_assert next_depth == depth ||
            next_depth == child.depth_value + 1
          proof_assert ∀ prior : Int32,
            0 <= prior && prior < index + 1 → prior < index || prior == index
          proof_assert ∀ prior : Int32,
            0 <= prior && prior < index + 1 →
            projected_child(projection, prior).depth_value < next_depth
          proof_assert next_depth == 0 ||
            (∃ prior : Int32,
              0 <= prior &&
                prior < index + 1 &&
                projected_child(projection, prior).depth_value == next_depth - 1)
          proof_assert projection_depth(projection, index + 1, next_depth)
          record_child_cost(projection, profile, index, next_nodes)
          continue index + 1, limit, next_nodes, next_depth, false
        }
      }
    } nobreak {
      if index == profile.length() {
        Complete(
          store_value(type_ref, projected_payload(projection), nodes, depth),
        )
      } else if wrong_type {
        WrongIdentity(index)
      } else {
        Excess(index)
      }
    } where {
      proof_invariant: 0 <= index && index <= limit && limit <= profile.length(),
      proof_invariant: profile.length() == projection_size(projection),
      proof_invariant: projection_shape_matches(projection),
      proof_invariant: summary_in_bounds(nodes, depth),
      proof_invariant: projected_prefix(projection, profile, index),
      proof_invariant: projection_depth(projection, index, depth),
      proof_invariant: nodes == nodes_before(profile, index),
      proof_invariant: limit == profile.length() ||
      (
        limit == index &&
        (if wrong_type {
          !child_matches_at(projection, index)
        } else {
          child_matches_at(projection, index) &&
          !child_fits(projected_child(projection, index), nodes)
        })
      ),
      proof_yield: result => {
        projection_checked(type_ref, projection, profile, result)
      },
    }
  }
}

///|
fn projection_error_path(
  projection : Projection,
  index : Int32?,
) -> Array[PathSegment] {
  match (projection, index) {
    (RecordFields(fields, _), Some(position)) => [Field(fields[position].0)]
    (NamedFields(case_id, fields, _), Some(position)) =>
      [Case(case_id), Field(fields[position].0)]
    (TupleItems(case_id, _, _), Some(position)) =>
      [Case(case_id), Index(position)]
    (Elements(_, _), Some(position)) => [Index(position)]
    (NamedFields(case_id, _, _), None) | (TupleItems(case_id, _, _), None) =>
      [Case(case_id)]
    _ => []
  }
}

///|
fn build_projection(
  type_ref : TypeRef,
  projection : Projection,
) -> Result[Value, ReflectError] {
  let profile = FixedArray::make(projection_size(projection), 0)
  match check_projection(type_ref, projection, profile) {
    InvalidShape =>
      Err(
        composite_error(TypeMismatch, projection_error_path(projection, None)),
      )
    WrongIdentity(index) =>
      Err(
        composite_error(
          TypeMismatch,
          projection_error_path(projection, Some(index)),
        ),
      )
    Excess(index) =>
      Err(
        composite_error(
          LimitExceeded,
          projection_error_path(projection, Some(index)),
        ),
      )
    Complete(value) => Ok(value)
  }
}
