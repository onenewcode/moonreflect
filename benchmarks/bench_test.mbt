///|
fn[T] bench_ok(result : Result[T, @core.ReflectError]) -> T {
  match result {
    Ok(value) => value
    Err(_) => abort("invalid benchmark setup")
  }
}

///|
fn bench_named(name : String) -> @core.TypeRef {
  bench_ok(
    @core.TypeRef::named(
      bench_ok(@core.TypeKey::new("bench.reflect", name, 1)),
      [],
    ),
  )
}

///|
fn bench_field(
  id : Int32,
  name : String,
  type_ref : @core.TypeRef,
) -> @core.FieldDesc {
  bench_ok(@core.FieldDesc::new(id, name, type_ref))
}

///|
fn bench_case(
  id : Int32,
  name : String,
  payload : @core.CasePayload,
) -> @core.CaseDesc {
  bench_ok(@core.CaseDesc::new(id, name, payload))
}

///|
fn bench_int_ref() -> @core.TypeRef {
  bench_ok(@core.TypeRef::builtin(@core.BuiltinTag::Int, []))
}

///|
fn bench_string_ref() -> @core.TypeRef {
  bench_ok(@core.TypeRef::builtin(@core.BuiltinTag::String, []))
}

///|
fn bench_array_ref(item : @core.TypeRef) -> @core.TypeRef {
  bench_ok(@core.TypeRef::builtin(@core.BuiltinTag::Array, [item]))
}

///|
fn bench_registry(descriptors : Array[@core.TypeDesc]) -> @registry.Registry {
  let builder = @registry.RegistryBuilder::new()
  bench_ok(builder.add_batch(descriptors))
  bench_ok(builder.freeze())
}

///|
fn bench_registry_descriptors(count : Int32) -> Array[@core.TypeDesc] {
  let int_ref = bench_int_ref()
  Array::makei(count, fn(index) {
    let name = "BenchType" + index.to_string()
    bench_ok(
      @core.TypeDesc::structure(bench_named(name), 0, [
        bench_field(1, "value", int_ref),
      ]),
    )
  })
}

///|
priv struct BenchRecord {
  values : Array[Int32]
  name : String
}

///|
fn bench_record_schema() -> (
  @registry.Registry,
  @core.TypeRef,
  @core.TypeDesc,
  @core.TypeRef,
) {
  let int_ref = bench_int_ref()
  let values_ref = bench_array_ref(int_ref)
  let ref_value = bench_named("Record")
  let desc = bench_ok(
    @core.TypeDesc::structure(ref_value, 0, [
      bench_field(1, "values", values_ref),
      bench_field(2, "name", bench_string_ref()),
    ]),
  )
  (bench_registry([desc]), ref_value, desc, values_ref)
}

///|
fn bench_record_adapter(
  ref_value : @core.TypeRef,
  desc : @core.TypeDesc,
  values_ref : @core.TypeRef,
) -> @access.Adapter[BenchRecord] {
  @access.Adapter::new(ref_value, fn(
    value : BenchRecord,
    session : @access.SnapshotSession,
  ) {
    let items : Array[@core.Value] = []
    for i, item in value.values {
      let child = match session.field(1).descend(@core.PathSegment::Index(i)) {
        Ok(child) => child
        Err(error) => return Err(error)
      }
      let encoded = match child.int(item) {
        Ok(encoded) => encoded
        Err(error) => return Err(error)
      }
      items.push(encoded)
    }
    let values = match session.field(1).array(values_ref, items) {
      Ok(values) => values
      Err(error) => return Err(error)
    }
    let name = match session.field(2).string(value.name) {
      Ok(name) => name
      Err(error) => return Err(error)
    }
    session.structure(desc, [(1, values), (2, name)])
  })
}

///|
priv enum BenchTree {
  Leaf(Int32)
  Branch(Array[BenchTree])
}

///|
fn bench_tree_schema() -> (
  @registry.Registry,
  @core.TypeRef,
  @core.TypeDesc,
  @core.TypeRef,
) {
  let ref_value = bench_named("Tree")
  let children_ref = bench_array_ref(ref_value)
  let desc = bench_ok(
    @core.TypeDesc::enumeration(ref_value, 0, [
      bench_case(
        1,
        "Leaf",
        bench_ok(@core.CasePayload::tuple([bench_int_ref()])),
      ),
      bench_case(
        2,
        "Branch",
        bench_ok(@core.CasePayload::tuple([children_ref])),
      ),
    ]),
  )
  (bench_registry([desc]), ref_value, desc, children_ref)
}

///|
fn bench_tree_adapter(
  ref_value : @core.TypeRef,
  desc : @core.TypeDesc,
  children_ref : @core.TypeRef,
) -> @access.Adapter[BenchTree] {
  fn encode(
    value : BenchTree,
    session : @access.SnapshotSession,
  ) -> Result[@core.Value, @core.ReflectError] {
    match value {
      BenchTree::Leaf(number) => {
        let child = match session.case(1).descend(@core.PathSegment::Index(0)) {
          Ok(child) => child
          Err(error) => return Err(error)
        }
        let number = match child.int(number) {
          Ok(number) => number
          Err(error) => return Err(error)
        }
        session.enum_tuple(desc, 1, [number])
      }
      BenchTree::Branch(children) => {
        let array_session = match
          session.case(2).descend(@core.PathSegment::Index(0)) {
          Ok(child) => child
          Err(error) => return Err(error)
        }
        let items : Array[@core.Value] = []
        for i, child in children {
          let child_session = match
            array_session.descend(@core.PathSegment::Index(i)) {
            Ok(child) => child
            Err(error) => return Err(error)
          }
          let encoded = match encode(child, child_session) {
            Ok(encoded) => encoded
            Err(error) => return Err(error)
          }
          items.push(encoded)
        }
        let array = match array_session.array(children_ref, items) {
          Ok(array) => array
          Err(error) => return Err(error)
        }
        session.enum_tuple(desc, 2, [array])
      }
    }
  }

  @access.Adapter::new(ref_value, encode)
}

///|
fn bench_deep_tree(depth : Int32) -> BenchTree {
  let mut tree = BenchTree::Leaf(1)
  for _ in 0..<depth {
    tree = BenchTree::Branch([tree])
  }
  tree
}

///|
test "bench registry build and freeze 32 descriptors" (b : @bench.T) {
  let descriptors = bench_registry_descriptors(32)
  b.bench(fn() { b.keep(bench_registry(descriptors)) })
}

///|
test "bench registry lookup" (b : @bench.T) {
  let registry = bench_registry(bench_registry_descriptors(32))
  let target = bench_named("BenchType31")
  b.bench(fn() { b.keep(bench_ok(registry.lookup(target))) })
}

///|
test "bench snapshot record with 64-element array" (b : @bench.T) {
  let (registry, ref_value, desc, values_ref) = bench_record_schema()
  let adapter = bench_record_adapter(ref_value, desc, values_ref)
  let record = BenchRecord::{ values: Array::make(64, 7), name: "bench", }
  b.bench(fn() {
    b.keep(
      bench_ok(
        @access.snapshot(
          adapter,
          record,
          registry,
          @access.SnapshotLimits::default(),
        ),
      ),
    )
  })
}

///|
test "bench snapshot field query" (b : @bench.T) {
  let (registry, ref_value, desc, values_ref) = bench_record_schema()
  let adapter = bench_record_adapter(ref_value, desc, values_ref)
  let snapshot = bench_ok(
    @access.snapshot(
      adapter,
      BenchRecord::{ values: Array::make(64, 7), name: "bench", },
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  b.bench(fn() { b.keep(bench_ok(snapshot.get_field(1))) })
}

///|
test "bench walker over record snapshot" (b : @bench.T) {
  let (registry, ref_value, desc, values_ref) = bench_record_schema()
  let adapter = bench_record_adapter(ref_value, desc, values_ref)
  let snapshot = bench_ok(
    @access.snapshot(
      adapter,
      BenchRecord::{ values: Array::make(64, 7), name: "bench", },
      registry,
      @access.SnapshotLimits::default(),
    ),
  )
  let visitor = @access.ValueVisitor::new(
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
    fn(_value, _type_ref, _path, _depth) { Ok(()) },
  )
  b.bench(fn() {
    b.keep(@access.walk(snapshot, visitor, @access.WalkLimits::default()))
  })
}

///|
test "bench deep snapshot budget rejection" (b : @bench.T) {
  let (registry, ref_value, desc, children_ref) = bench_tree_schema()
  let adapter = bench_tree_adapter(ref_value, desc, children_ref)
  let tree = bench_deep_tree(40)
  b.bench(fn() {
    b.keep(
      @access.snapshot(
        adapter,
        tree,
        registry,
        @access.SnapshotLimits::default(),
      ),
    )
  })
}
