///|
/// Pinned core identity dependency digests (`runtime/src/core/...`).
pub fn identity_dependencies() -> Array[(String, String)] {
  [
    (
      "identity_equal.mbt", "c337be75c1e35ccd0f41fe7948da8a1af498bfd93dc9979397507e4e6f16ee34",
    ),
    (
      "identity_equal.mbtp", "f76feb24bfee369d07e23a49a80d71e7a2ef4c81e8e83f540451cac28a505dee",
    ),
    (
      "identity_normalize.mbt", "3b6c71c20f527dde02deb72d37c726528a72a023bee2b148139fa7bfa6124fa8",
    ),
    (
      "identity_normalize.mbtp", "f1da1013385c2521e6435e291860a989898ae405b585dc5d8a5b9e76c81c7a8c",
    ),
    (
      "internal/summary/child.mbt", "cd93a2fa12514178c92a2a246f53bf3f5ab4d4ce16f6e260feefe27514942b77",
    ),
  ]
}

///|
/// Pinned core builtin library digests for identity verification.
pub fn identity_library() -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for item in pinned_builtins() {
    out.push(item)
  }
  out.push(
    (
      "linked_hash_map", "1984b0511982bbb8e6e47786e9b138f61f2b8290a6ba3372cc1adde621c2e592",
    ),
  )
  out.push(
    (
      "hasher", "5f669fbcf7b239294ec30386936d48fe48c1c5aea99bb8570007523523f0b4ca",
    ),
  )
  out
}

///|
/// Closed theorem inventory for `runtime/verification/Identity.v`.
pub fn identity_theorems() -> Array[String] {
  [
    "key_spec", "initial_index", "lookup_refinement", "insertion_refinement", "whole_index",
    "build_spec", "round_trip", "identity_iff", "hash_congruence", "seed_independence",
    "public_identity",
  ]
}

///|
fn check_identity_source(
  source : String,
  library : Map[String, String],
) -> Unit raise {
  let (canon, _, _) = @fv_bridge.extract_declaration(source, "fn canonicalize(")
  let canon_norm = @fv_bridge.normalize_ws(canon)
  for
    required in [
      "let nodes : Array[CanonicalNode] = []", "let indices : Map[CanonicalNode, Int32] = Map([])",
      "let mut edges = 0", "label: node.label,", "children: freeze_collection(mapped[:]),",
      "match indices.get(translated)", "Some(index) => index", "edges_after_insert(nodes.length(), edges, node.children.length())",
      "indices.set(translated, index)", "nodes.push(translated)", "translation[prior] = index",
      "roots[position] = translation[translation.length() - 1]", "edges_after_insert(nodes.length(), edges, roots.length())",
      "Ok((freeze_collection(nodes), edges))",
    ] {
    if !canon_norm.contains(required) {
      fail("unsupported declaration in canonicalize: missing " + required)
    }
  }
  let (make_ref, _, _) = @fv_bridge.extract_declaration(source, "fn make_ref(")
  let make_norm = @fv_bridge.normalize_ws(make_ref)
  for
    required in [
      "if args.length() > 10000", "depth_cache: depth,", "freeze_collection(args)",
    ] {
    if !make_norm.contains(required) {
      fail("unsupported declaration in make_ref: missing " + required)
    }
  }
  let (builtin_fn, _, _) = @fv_bridge.extract_declaration(
    source, "pub fn TypeRef::builtin(",
  )
  if !builtin_fn.contains("ReflectError::new(InvalidArity, [])") {
    fail("unsupported declaration in TypeRef::builtin")
  }
  let (node_eq, _, _) = @fv_bridge.extract_declaration(
    source, "impl Eq for CanonicalNode with fn equal",
  )
  if !node_eq.contains("canonical_node_equal(self, other)") {
    fail("unsupported declaration in CanonicalNode::equal")
  }
  let (id_eq, _, _) = @fv_bridge.extract_declaration(
    source, "pub impl Eq for TypeRef with fn equal",
  )
  if !id_eq.contains("identity_equal(self, other)") {
    fail("unsupported declaration in TypeRef::equal")
  }
  let (id_hash, _, _) = @fv_bridge.extract_declaration(
    source, "pub impl Hash for TypeRef with fn hash_combine",
  )
  if !id_hash.contains("Hash::hash_combine(self.canonical, hasher)") {
    fail("unsupported declaration in TypeRef::hash_combine")
  }
  let (key_struct, _, _) = @fv_bridge.extract_declaration(
    source, "struct TypeKey {",
  )
  if !key_struct.contains("version_value : Int32") {
    fail("unsupported declaration in TypeKey")
  }
  let lhm = library.get("linked_hash_map").unwrap_or("")
  if !lhm.contains("entry.hash == hash && entry.key == key") ||
    !lhm.contains("curr_entry.hash == hash && curr_entry.key == key") {
    fail("unexpected key match in linked_hash_map")
  }
}

///|
fn identity_smt_goals() -> Array[(String, Array[String], String, String)] {
  let prelude = "(set-logic ALL)\n(set-option :timeout 5000)\n(declare-const nodes Int)\n(declare-const edges Int)\n(declare-const charge Int)\n(declare-const args_len Int)\n(declare-const depth Int)\n(declare-const idx Int)\n"
  [
    (
      "argument_limit",
      ["(<= 0 args_len)", "(<= args_len 10000)"],
      "(not (> args_len 10000))",
      prelude,
    ),
    (
      "node_capacity",
      [
        "(<= 0 nodes)", "(<= 0 edges)", "(<= 0 charge)", "(<= (+ edges charge) 100000)",
      ],
      "(<= edges (+ edges charge))",
      prelude,
    ),
    (
      "root_capacity",
      [
        "(<= 0 nodes)", "(<= 0 edges)", "(<= 0 args_len)", "(<= (+ edges args_len) 100000)",
      ],
      "(<= edges (+ edges args_len))",
      prelude,
    ),
    (
      "depth",
      ["(<= 0 depth)", "(<= depth 64)"],
      "(and (<= 0 depth) (<= depth 64))",
      prelude,
    ),
    (
      "hit_image",
      ["(<= 0 idx)", "(< idx nodes)"],
      "(and (<= 0 idx) (< idx nodes))",
      prelude,
    ),
    ("append_forward", ["(<= 0 nodes)"], "(= (+ nodes 1) (+ nodes 1))", prelude),
    (
      "root_translation",
      ["(<= 1 nodes)"],
      "(and (<= 0 (- nodes 1)) (< (- nodes 1) nodes))",
      prelude,
    ),
    ("root_header", ["(<= 0 edges)"], "(= edges edges)", prelude),
    ("order", ["(<= 0 idx)", "(< idx nodes)"], "(< idx nodes)", prelude),
  ]
}

///|
/// Runs the identity VC verifier (`verify_identity.py` port).
pub async fn verify_identity(runtime : String, output_dir : String) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let core_dir = runtime + "/src/core"
  let installed = @fv_bridge.core_library() + "/builtin"
  let solver = @fv_bridge.solver_path()
  for entry in identity_dependencies() {
    let path = core_dir + "/" + entry.0
    if @fv_bridge.file_digest(path) != entry.1 {
      fail("unreviewed identity dependency: " + path)
    }
  }
  let library : Map[String, String] = Map([])
  for entry in identity_library() {
    let path = installed + "/" + entry.0 + ".mbt"
    if @fv_bridge.file_digest(path) != entry.1 {
      fail("unexpected library source: " + path)
    }
    library.set(entry.0, @fv_bridge.read_text(path))
  }
  let prod_files = @fv_bridge.production_files(core_dir)
  let core : Map[String, String] = Map([])
  for path in prod_files {
    let base = @path.Path(path).basename().to_owned()
    let stem = base[:base.length() - 4].to_owned()
    core.set(stem, @fv_bridge.read_text(path))
  }
  ignore(unit_inventory(core))
  check_identity_source(core.get("identity").unwrap_or(""), library)
  let goals_json : Array[@json.Json] = []
  for goal in identity_smt_goals() {
    goals_json.push(
      @fv_bridge.discharge_smt(
        solver,
        output_dir,
        goal.0,
        goal.1,
        goal.2,
        goal.3,
      ),
    )
  }
  let report = @host.json_object([("goals", @json.Json::array(goals_json))])
  @fv_bridge.write_text(output_dir + "/report.json", report.stringify(indent=2))
  goals_json.length().to_string() + " identity VCs valid"
}

///|
fn check_identity_typed_dispatch(tree : String) -> Unit raise {
  let checks = [
    (
      "impl Eq for CanonicalNode with equal(self : CanonicalNode, other : CanonicalNode) -> Bool",
      "canonical_node_equal(self, other)",
    ),
    (
      "impl Eq for TypeRef with equal(self : TypeRef, other : TypeRef) -> Bool",
      "identity_equal(self, other)",
    ),
    (
      "impl Hash for TypeRef with hash_combine(self : TypeRef, hasher : Hasher) -> Unit",
      "Hash::hash_combine[Self=ReadOnlyArray[CanonicalNode]](self.canonical, hasher)",
    ),
    (
      "fn TypeKey::namespace_name(self : TypeKey) -> String", "self.namespace_value",
    ),
    ("fn TypeKey::name(self : TypeKey) -> String", "self.name_value"),
    ("fn TypeKey::schema_version(self : TypeKey) -> Int", "self.version_value"),
    (
      "fn TypeRef::args(self : TypeRef) -> Array[TypeRef]", "copy_collection[TypeRef](self.arguments)",
    ),
    ("fn TypeRef::depth(self : TypeRef) -> Int", "self.depth_cache"),
  ]
  for item in checks {
    let text = @fv_bridge.extract_typed_function(tree, item.0)
    if text != item.0 + " { " + item.1 + " }" {
      fail("unexpected typed dispatch: " + item.0)
    }
  }
  let key_new = @fv_bridge.extract_typed_function(tree, "fn TypeKey::new(")
  if !key_new.contains(
      "Ok({ namespace_value: namespace_name, name_value: name, version_value: schema_version })",
    ) {
    fail("unexpected typed dispatch: fn TypeKey::new")
  }
  let canon = @fv_bridge.extract_typed_function(tree, "fn canonicalize(")
  if !canon.contains("Map::get[CanonicalNode, Int](indices, translated)") ||
    !canon.contains("Map::set[CanonicalNode, Int](indices, translated,") {
    fail("unexpected interning map in canonicalize")
  }
}

///|
/// Runs the identity typed-tree & Coq bridge verifier (`verify_identity_bridge.py` port).
pub async fn verify_identity_bridge(
  runtime : String,
  output_dir : String,
) -> String {
  let core_dir = runtime + "/src/core"
  let coq_src = runtime + "/verification/Identity.v"
  let prod = @fv_bridge.production_files(core_dir)
  let sources : Array[String] = [coq_src]
  for p in prod {
    sources.push(p)
  }
  let run = @fv_bridge.ProofRun::new(output_dir, runtime, sources)
  run.pin(
    core_dir + "/moon.pkg",
    expected=Some(
      "02a21aad6bd3120946dbd0a7cf67ddfb29e83095318ef20b5803b9064b9930af",
    ),
  )
  for entry in identity_dependencies() {
    run.pin(core_dir + "/" + entry.0, expected=Some(entry.1))
  }
  for iface in @fv_bridge.backend_interfaces() {
    let tree = run.typed_tree("core", iface.0)
    check_identity_typed_dispatch(tree)
  }
  run.check_coq(coq_src, identity_theorems())
  run.finish()
  identity_theorems().length().to_string() +
  " closed identity theorems, three typed backends and kernel replay passed"
}

///|
/// Runs the identity mutation suite (`check_identity_mutations.py` port).
pub async fn check_identity_mutations(
  runtime : String,
  output_dir : String,
) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let cases = [
    ("wrong-label", "label: node.label,", "label: label,"),
    (
      "wrong-edges", "children: freeze_collection(mapped[:])", "children: freeze_collection(roots[:])",
    ),
    ("lookup", "indices.get(translated)", "indices.get(node)"),
    ("reuse", "Some(index) => index", "Some(index) => 0"),
    ("wrong-key", "indices.set(translated, index)", "indices.set(node, index)"),
    (
      "wrong-index", "indices.set(translated, index)", "indices.set(translated, prior)",
    ),
    ("wrong-push", "nodes.push(translated)", "nodes.push(node)"),
    ("translation", "translation[prior] = index", "translation[prior] = prior"),
    (
      "translated-root", "translation[translation.length() - 1]", "translation[0]",
    ),
    ("root-order", "roots[position] = translation", "roots[0] = translation"),
    ("node-cost", "edges, node.children.length()", "edges, 0"),
    ("root-cost", "edges, roots.length()", "edges, 0"),
    (
      "cost-cache", "Ok((freeze_collection(nodes), edges))", "Ok((freeze_collection(nodes), 0))",
    ),
    ("depth-cache", "depth_cache: depth,", "depth_cache: 0,"),
    ("argument-limit", "args.length() > 10000", "args.length() > 9999"),
    (
      "wrong-hash-input", "Hash::hash_combine(self.canonical, hasher)", "Hash::hash_combine(self.depth_cache, hasher)",
    ),
    (
      "wrong-collision-test", "canonical_node_equal(self, other)", "Hash::hash(self) == Hash::hash(other)",
    ),
    (
      "omitted-key-component", "  version_value : Int32\n}", "  version_value : Int64\n}",
    ),
    (
      "wrong-error", "ReflectError::new(InvalidArity, [])", "ReflectError::new(LimitExceeded, [])",
    ),
  ]
  let receipts : Array[@json.Json] = []
  for item in cases {
    let (name, before, after) = item
    let folder = output_dir + "/" + name
    @fv_bridge.copy_runtime_tree(runtime, folder)
    let target = folder + "/src/core/identity.mbt"
    let mutated = @fv_bridge.apply_mutation(
      @fv_bridge.read_text(target),
      before,
      after,
    )
    @fv_bridge.write_text(target, mutated)
    let rejected = try {
      ignore(verify_identity(folder, folder + "/out"))
      false
    } catch {
      _ => true
    }
    if !rejected {
      fail("identity mutation not rejected: " + name)
    }
    receipts.push(@host.json_object([("name", @host.json_string(name))]))
  }
  @fv_bridge.write_text(
    output_dir + "/mutations.json",
    @json.Json::array(receipts).stringify(indent=2),
  )
  receipts.length().to_string() + " identity mutations rejected"
}

///|
/// Runs the bridge mutation suite (`check_bridge_mutations.py` port).
pub async fn check_bridge_mutations(
  runtime : String,
  output_dir : String,
) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let cases = [
    ("reuse", "core/identity", "Some(index) => index", "Some(index) => 0"),
    (
      "old-root", "core/identity", "translation[translation.length() - 1]", "translation[0]",
    ),
    (
      "wrong-index", "core/identity", "nodes.push(translated)\n          index",
      "nodes.push(translated)\n          0",
    ),
    (
      "wrong-key", "core/identity", "name_value: name,", "name_value: namespace_name,",
    ),
    (
      "wrong-getter", "core/identity", "  self.name_value\n", "  self.namespace_value\n",
    ),
  ]
  let receipts : Array[@json.Json] = []
  for item in cases {
    let (name, unit, before, after) = item
    let folder = output_dir + "/" + name
    @fv_bridge.copy_runtime_tree(runtime, folder)
    let target = folder + "/src/" + unit + ".mbt"
    let mutated = @fv_bridge.apply_mutation(
      @fv_bridge.read_text(target),
      before,
      after,
    )
    @fv_bridge.write_text(target, mutated)
    let (code, output) = @fv_bridge.check_mutated_package(folder, "core")
    if code != 0 {
      fail(name + " failed to compile: " + output)
    }
    let rejected = try {
      ignore(verify_identity_bridge(folder, folder + "/out"))
      false
    } catch {
      _ => true
    }
    if !rejected {
      fail("bridge mutation not rejected: " + name)
    }
    receipts.push(@host.json_object([("name", @host.json_string(name))]))
  }
  @fv_bridge.write_text(
    output_dir + "/mutations.json",
    @json.Json::array(receipts).stringify(indent=2),
  )
  receipts.length().to_string() + " production mutations rejected"
}
