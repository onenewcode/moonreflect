///|
/// Computes a fresh outer array of structurally ordered named instances reachable
/// from roots through authorized fields/cases and all identity arguments. Hidden-only
/// members do not expand reflection. Instance objects are shared read-only working data.
pub fn public_instances(schema : ResolvedSchema) -> Array[Instance] {
  let ordered = sorted_instances(schema)
  let all : Map[TypeRef, Instance] = Map([])
  for instance in ordered {
    all.set(instance.type_ref, instance)
  }
  let exposed_keys : Map[TypeRef, Unit] = Map([])
  let frontier : Array[TypeRef] = []
  for root in schema.ordered_roots {
    frontier.push(root)
  }
  let mut cursor = 0
  while cursor < frontier.length() {
    let value = frontier[cursor]
    cursor = cursor + 1
    // Walk the full TypeRef args tree; every Named occurrence is public identity.
    let stack : Array[TypeRef] = []
    stack.push(value)
    let mut walk = 0
    while walk < stack.length() {
      let current = stack[walk]
      walk = walk + 1
      if current.form == "named" {
        if all.contains(current) && !exposed_keys.contains(current) {
          exposed_keys.set(current, ())
          let instance = all.get(current).unwrap()
          // Schedule public members and their args.
          for field in instance.fields {
            if field.reflect {
              frontier.push(field.type_ref)
            }
          }
          for case_item in instance.cases {
            if case_item.reflect {
              match case_item.payload {
                ResolvedPayload::Unit => ()
                ResolvedPayload::Tuple(items) =>
                  for item in items {
                    frontier.push(item)
                  }
                ResolvedPayload::Named(fields) =>
                  for field in fields {
                    if field.reflect {
                      frontier.push(field.type_ref)
                    }
                  }
              }
            }
          }
        }
      }
      for arg in current.args {
        stack.push(arg)
      }
    }
  }
  let exposed : Array[Instance] = []
  for instance in ordered {
    if exposed_keys.contains(instance.type_ref) {
      exposed.push(instance)
    }
  }
  exposed
}
