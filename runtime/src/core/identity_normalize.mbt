///|
priv enum Preparation {
  AtLimit(Int32)
  Prepared(Int32)
}

///|
fn prepare_arguments(
  args : ReadOnlyArray[TypeRef],
  profile : FixedArray[Int32],
) -> Preparation where {
  proof_require: args.length() <= 10000 && profile.length() == args.length(),
  proof_ensure: result => prepared(args, profile, result),
} {
  let mut depth = 0
  let mut failed_at = -1
  for index = 0; index < args.length(); index = index + 1 {
    if failed_at < 0 {
      let child = args[index]
      let remaining = if index == 0 {
        999999 - args.length()
      } else {
        profile[index - 1]
      }
      let nodes = child.canonical.length()
      if child.depth_cache < 0 ||
        child.depth_cache >= 64 ||
        nodes == 0 ||
        nodes > remaining ||
        child.edge_count < 0 ||
        child.edge_count > remaining - nodes {
        failed_at = index
      } else {
        profile[index] = remaining - nodes - child.edge_count
        if child.depth_cache >= depth {
          depth = child.depth_cache + 1
        }
      }
    }
  } where {
    proof_invariant: 0 <= index && index <= args.length(),
    proof_invariant: profile.length() == args.length(),
    proof_invariant: failed_at == -1 ||
    (
      0 <= failed_at &&
      failed_at < index &&
      charged_prefix(args, profile, failed_at) &&
      !fits_argument(args[failed_at], before_argument(profile, failed_at))
    ),
    proof_invariant: failed_at >= 0 || charged_prefix(args, profile, index),
    proof_invariant: failed_at >= 0 || maximum_depth(args, index, depth),
  }
  if failed_at >= 0 {
    AtLimit(failed_at)
  } else {
    Prepared(depth)
  }
}

///|
fn remap_edges(
  children : ReadOnlyArray[Int32],
  prior : Int32,
  translation : FixedArray[Int32],
  limit : Int32,
  mapped : FixedArray[Int32],
) -> Bool where {
  proof_require: mapped.length() == children.length(),
  proof_ensure: result => {
    remapping(children, prior, translation, limit, mapped, result)
  },
} {
  for index = 0; index < children.length(); index = index + 1 {
    let child = children[index]
    if child < 0 || child >= prior || child >= translation.length() {
      break false
    }
    let next = translation[child]
    if next < 0 || next >= limit {
      break false
    }
    mapped[index] = next
  } nobreak {
    true
  } where {
    proof_invariant: 0 <= index && index <= children.length(),
    proof_invariant: mapped.length() == children.length(),
    proof_invariant: ∀ seen : Int32,
      0 <= seen && seen < index →
      source_edge_ready(children[seen], prior, translation, limit),
    proof_invariant: ∀ seen : Int32,
      0 <= seen && seen < index →
      mapped[seen] == translation[children[seen]] &&
      0 <= mapped[seen] &&
      mapped[seen] < limit,
    proof_yield: result => {
      remapping(children, prior, translation, limit, mapped, result)
    },
  }
}

///|
fn translated_edges(
  children : ReadOnlyArray[Int32],
  prior : Int32,
  translation : FixedArray[Int32],
  limit : Int32,
) -> FixedArray[Int32]? where {
  proof_ensure: result => {
    match result {
      None => !edges_ready(children, prior, translation, limit)
      Some(mapped) =>
        remapping(children, prior, translation, limit, mapped, true)
    }
  },
} {
  let mapped = FixedArray::make(children.length(), 0)
  if remap_edges(children, prior, translation, limit, mapped) {
    Some(mapped)
  } else {
    None
  }
}

///|
fn edges_after_insert(
  nodes : Int32,
  edges : Int32,
  outgoing : Int32,
) -> Int32? where {
  proof_ensure: result => {
    match result {
      None =>
        nodes < 0 ||
        nodes >= 10000 ||
        edges < 0 ||
        edges > 100000 ||
        outgoing < 0 ||
        outgoing > 100000 - edges
      Some(total) =>
        0 <= nodes &&
        nodes < 10000 &&
        0 <= edges &&
        0 <= outgoing &&
        total == edges + outgoing &&
        edges <= total &&
        total <= 100000
    }
  },
} {
  if nodes < 0 ||
    nodes >= 10000 ||
    edges < 0 ||
    edges > 100000 ||
    outgoing < 0 ||
    outgoing > 100000 - edges {
    None
  } else {
    Some(edges + outgoing)
  }
}
