///|
/// Pinned core builtin source digests for collection conversion verification.
pub fn pinned_builtins() -> Array[(String, String)] {
  [
    (
      "array", "047e1e112c88b6a3dcb49019ac4808777ed128482bc7f7101c82d4996b562e04",
    ),
    (
      "arrayview", "7aec4df35f1594960156694864ed50f3029d08f76f7fa0904fa00bcc5fb445b8",
    ),
    (
      "fixedarray", "38b394287ae4c81cb01c21ea6d98fa24dd85e00415379c93a5417d6b89f73433",
    ),
    (
      "readonlyarray", "25c2eae56968e1887e874990348cfc9954552061bd3d7384b62f36f0c9e11958",
    ),
  ]
}

///|
/// Parsed loop parameters for a collection conversion (`freeze_collection` or `copy_collection`).
pub(all) struct ConversionSpec {
  name : String
  source : String
  destination : String
  maker : String
  count : String
  read : String
  start : String
  write : String
  argument : String
  initial : String?
}

///|
/// Builds the SMT-LIB2 prelude for collection conversion VCs.
pub fn collection_prelude() -> String {
  "(set-logic ALL)\n(set-option :timeout 5000)\n(declare-sort Cell 0)\n(declare-const changed Cell)\n(declare-const heap (Array Int (Array Int Cell)))\n(declare-const buffer (Array Int Cell))\n(declare-const source Int)\n(declare-const frontier Int)\n(declare-const older Int)\n(declare-const probe Int)\n(declare-const base Int)\n(declare-const size Int)\n(declare-const i Int)\n"
}

///|
/// Generates all SMT-LIB2 verification conditions for a `ConversionSpec`.
pub fn conversion_goals(
  spec : ConversionSpec,
) -> Array[(String, Array[String], String)] {
  let count = if spec.count == "values.length()" { "size" } else { spec.count }
  let offset = if spec.source == "ArrayView" { "base" } else { "0" }
  let source = "(select heap source)"
  let read = fn(idx : String) -> String {
    if spec.read == "index" {
      idx
    } else {
      spec.read
    }
  }
  let cell = fn(idx : String) -> String {
    "(select " + source + " (+ " + offset + " " + idx + "))"
  }
  let in_bounds = fn(idx : String) -> String {
    "(and (<= 0 " +
    idx +
    ") (< " +
    idx +
    " size) (<= (+ " +
    offset +
    " " +
    idx +
    ") 2147483647))"
  }
  let prefix = fn(buf : String, end : String) -> String {
    "(=> (and (<= 0 probe) (< probe " +
    end +
    ")) (= (select " +
    buf +
    " probe) " +
    cell("probe") +
    "))"
  }
  let assumptions = [
    "(<= 0 " + offset + ")",
    "(<= 0 size)",
    "(<= (+ " + offset + " size) 2147483647)",
    "(<= 0 source)",
    "(< source frontier)",
    "(<= 0 older)",
    "(< older frontier)",
  ]
  let goals : Array[(String, Array[String], String)] = []
  goals.push(
    (
      "length",
      assumptions,
      "(= (ite (<= " + count + " 0) 0 " + count + ") size)",
    ),
  )
  let positive : Array[String] = []
  for a in assumptions {
    positive.push(a)
  }
  positive.push("(> " + count + " 0)")
  let init = match spec.initial {
    Some(init_idx) => {
      let first = read(init_idx)
      goals.push(("first_read", positive, in_bounds(first)))
      "((as const (Array Int Cell)) " + cell(first) + ")"
    }
    None => "(select heap frontier)"
  }
  goals.push(
    (
      "prefix_base",
      positive,
      "(and (<= 0 " +
      spec.start +
      ") (<= " +
      spec.start +
      " " +
      count +
      ") " +
      prefix(init, spec.start) +
      ")",
    ),
  )
  let induction : Array[String] = []
  for a in positive {
    induction.push(a)
  }
  induction.push("(<= " + spec.start + " i)")
  induction.push("(<= i " + count + ")")
  induction.push(prefix("buffer", "i"))
  let step : Array[String] = []
  for a in induction {
    step.push(a)
  }
  step.push("(< i " + count + ")")
  let access = read(spec.argument)
  let after = "(store buffer " + spec.write + " " + cell(access) + ")"
  goals.push(
    (
      "range",
      step,
      "(and " +
      in_bounds(access) +
      " (<= 0 " +
      spec.write +
      ") (< " +
      spec.write +
      " " +
      count +
      ") (<= (+ i 1) 2147483647))",
    ),
  )
  goals.push(
    (
      "prefix_step",
      step,
      "(and (<= (+ i 1) " + count + ") " + prefix(after, "(+ i 1)") + ")",
    ),
  )
  let exit_assump : Array[String] = []
  for a in induction {
    exit_assump.push(a)
  }
  exit_assump.push("(>= i " + count + ")")
  goals.push(("exit", exit_assump, prefix("buffer", "size")))
  let allocated = "(store heap frontier buffer)"
  goals.push(
    (
      "allocation_frame",
      assumptions,
      "(= (select " + allocated + " older) (select heap older))",
    ),
  )
  let older_write = "(store " +
    allocated +
    " older (store (select " +
    allocated +
    " older) probe changed))"
  goals.push(
    ("old_write", positive, "(= (select " + older_write + " frontier) buffer)"),
  )
  if spec.destination == "Array" {
    let result_write = "(store " +
      allocated +
      " frontier (store buffer probe changed))"
    goals.push(
      (
        "result_write",
        positive,
        "(= (select " + result_write + " older) (select heap older))",
      ),
    )
  }
  goals
}

///|
/// Builds the top-level declaration inventory for `runtime/src/core`, rejecting
/// duplicates, unhandled annotations, and shadowed core type names.
pub fn unit_inventory(core : Map[String, String]) -> Map[String, String] raise {
  let declarations : Map[String, String] = Map([])
  let allowed_derives = [
    "#derive(Eq)", "#derive(Eq, Debug)", "#derive(Eq, Hash, Debug)", "#derive(Hash)",
    "#proof_pure",
  ]
  let forbidden_owners = [
    "Array", "ArrayView", "FixedArray", "ReadOnlyArray", "String", "Int32", "Int64",
    "Bool", "Double", "Mutable",
  ]
  for filename, source in core {
    for block_view in source.split("///|") {
      let block = block_view.to_owned()
      if block.trim().to_owned() == "" {
        continue
      }
      let lines : Array[String] = []
      for line_view in block.split("\n") {
        let line = line_view.to_owned()
        if !line.has_prefix("///") && line.trim().to_owned() != "" {
          lines.push(line)
        }
      }
      while !lines.is_empty() && allowed_derives.contains(lines[0]) {
        ignore(lines.remove(0))
      }
      let mut closing_count = 0
      for l in lines {
        if l == "}" {
          closing_count = closing_count + 1
        }
      }
      if lines.is_empty() ||
        lines[lines.length() - 1] != "}" ||
        closing_count != 1 {
        fail("unsupported block in " + filename)
      }
      for l in lines {
        if l.trim_start().to_owned().has_prefix("#") {
          fail("unhandled annotation in " + filename)
        }
      }
      let header = lines[0]
      if header.contains("impl Eq for ") || header.contains("impl Hash for ") {
        continue
      }
      let name = extract_decl_name(header)
      if name == "" {
        fail("unsupported top-level declaration in " + filename + ": " + header)
      }
      if declarations.contains(name) {
        fail("duplicate declaration " + name)
      }
      let owner = match name.find("::") {
        Some(idx) => name[:idx].to_owned()
        None => name
      }
      if forbidden_owners.contains(owner) {
        fail("shadowed type " + name)
      }
      declarations.set(name, filename)
    }
  }
  declarations
}

///|
fn extract_decl_name(header : String) -> String {
  let mut rest = header
  for prefix in ["pub(all) ", "pub ", "priv "] {
    if rest.has_prefix(prefix) {
      rest = rest[prefix.length():].to_owned()
      break
    }
  }
  if rest.has_prefix("fn[") {
    match rest.find("] ") {
      Some(idx) => rest = rest[idx + 2:].to_owned()
      None => return ""
    }
  } else if rest.has_prefix("fn ") {
    rest = rest[3:].to_owned()
  } else if rest.has_prefix("enum ") {
    rest = rest[5:].to_owned()
  } else if rest.has_prefix("struct ") {
    rest = rest[7:].to_owned()
  } else {
    return ""
  }
  let out = StringBuilder()
  for c in rest {
    if c == '(' || c == ' ' || c == '[' || c == '{' {
      break
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
/// Verifies all 8 public collection getter bindings in `runtime/src/core`.
pub fn check_getter_bindings(
  core : Map[String, String],
  inventory : Map[String, String],
) -> Unit raise {
  let specs : Array[(String, String, String?, String)] = [
    ("TypeRef", "args", None, "self.arguments"),
    ("ReflectError", "path", None, "self.path_value"),
    ("CasePayload", "items", Some("TuplePayload"), "items"),
    ("CasePayload", "fields", Some("NamedPayload"), "fields"),
    ("TypeDesc", "fields", Some("Structure"), "fields"),
    ("TypeDesc", "cases", Some("Enumeration"), "cases"),
    ("Value", "fields", Some("Some"), "fields"),
    ("Value", "items", Some("Some"), "items"),
  ]
  for spec in specs {
    let (owner, meth, pat, field) = spec
    let name = owner + "::" + meth
    let filename = match inventory.get(name) {
      Some(f) => f
      None => fail("missing getter " + name)
    }
    let content = core.get(filename).unwrap_or("")
    let (src, _, _) = @fv_bridge.extract_declaration(
      content,
      "pub fn " + name + "(",
    )
    let norm = @fv_bridge.normalize_ws(src)
    let body = match norm.find(" { ") {
      Some(idx) => norm[idx + 3:].to_owned()
      None => fail("unsupported query body for " + name)
    }
    let base_expected = "copy_collection(" + field + ")"
    let expected = match pat {
      Some(p) => {
        let proj = if owner == "Value" {
          "projected_" + meth + "(self)"
        } else {
          "self.repr"
        }
        let failure = if owner == "Value" {
          "None => Err(composite_error(KindMismatch, []))"
        } else {
          "_ => Err(ReflectError::new(KindMismatch, []))"
        }
        "match " +
        proj +
        " { " +
        p +
        "(" +
        field +
        ") => Ok(" +
        base_expected +
        ") " +
        failure +
        " } }"
      }
      None => base_expected + " }"
    }
    if body != expected {
      fail("unsupported query body for " + name)
    }
  }
}

///|
/// Verifies composite Value factory dispatches and preflight freeze callbacks.
pub fn check_factory_bindings(core : Map[String, String]) -> Unit raise {
  let composite = core.get("value_composite").unwrap_or("")
  let calls = [
    ("Value::structure", "project_fields(desc, None, fields)"),
    ("Value::enum_named", "project_fields(desc, Some(case_id), fields)"),
    ("Value::enum_tuple", "project_items(TupleInput(desc, case_id), items)"),
    ("Value::array", "project_items(ArrayInput(type_ref), items)"),
  ]
  for entry in calls {
    let (name, call) = entry
    let (src, _, _) = @fv_bridge.extract_declaration(
      composite,
      "pub fn " + name + "(",
    )
    let norm = @fv_bridge.normalize_ws(src)
    let body = match norm.find(" { ") {
      Some(idx) => norm[idx + 3:].to_owned()
      None => fail("unsupported factory dispatch for " + name)
    }
    if body != call + " }" {
      fail("unsupported factory dispatch for " + name)
    }
  }
  let preflight = core.get("value_preflight").unwrap_or("")
  for name in ["project_fields", "project_items"] {
    let (src, _, _) = @fv_bridge.extract_declaration(
      preflight,
      "fn " + name + "(",
    )
    let norm = @fv_bridge.normalize_ws(src)
    if !norm.contains("freeze_collection(values)") ||
      !norm.contains("= build_projection,") {
      fail("unsupported preflight callback in " + name)
    }
  }
}

///|
/// Extracts `freeze_collection` and `copy_collection` specs from `error.mbt` and pinned builtins.
pub fn extract_conversions(
  core : Map[String, String],
  builtin : Map[String, String],
) -> Array[ConversionSpec] raise {
  let error_src = core.get("error").unwrap_or("")
  let specs : Array[ConversionSpec] = []
  let configs = [
    ("freeze_collection", "ArrayView", "ReadOnlyArray", "FixedArray"),
    ("copy_collection", "ReadOnlyArray", "Array", "Array"),
  ]
  for cfg in configs {
    let (name, src_ty, dst_ty, maker) = cfg
    let (text, _, _) = @fv_bridge.extract_declaration(
      error_src,
      "fn[T] " + name + "(",
    )
    let norm = @fv_bridge.normalize_ws(text)
    let expected_prefix = "fn[T] " +
      name +
      "(values : " +
      src_ty +
      "[T]) -> " +
      dst_ty +
      "[T] { " +
      dst_ty +
      "::makei("
    if !norm.has_prefix(expected_prefix) || !norm.has_suffix("]) }") {
      fail("unsupported declaration: " + norm)
    }
    let inner = norm[expected_prefix.length():norm.length() - 4].to_owned()
    let comma = match inner.find(", ") {
      Some(idx) => idx
      None => fail("unsupported declaration: " + norm)
    }
    let count = inner[:comma].to_owned()
    let lambda = inner[comma + 2:].to_owned()
    let read = if lambda == "index => values[index" {
      "index"
    } else if lambda.has_prefix("index => values[") {
      lambda[16:].to_owned()
    } else if lambda.has_prefix("_index => values[") {
      lambda[17:].to_owned()
    } else {
      fail("unsupported declaration: " + norm)
    }
    if dst_ty == "ReadOnlyArray" {
      let ro_src = builtin.get("readonlyarray").unwrap_or("")
      let (wrap, _, _) = @fv_bridge.extract_declaration(
        ro_src, "pub fn[T] ReadOnlyArray::makei(",
      )
      let wrap_norm = @fv_bridge.normalize_ws(wrap)
      if !wrap_norm.contains(
          "unsafe_reinterpret_from_fixed_array(FixedArray::makei(length, value))",
        ) {
        fail("unsupported ReadOnlyArray::makei wrapper")
      }
    }
    let maker_key = if maker == "FixedArray" { "fixedarray" } else { "array" }
    let maker_src = builtin.get(maker_key).unwrap_or("")
    let (impl_text, _, _) = @fv_bridge.extract_declaration(
      maker_src,
      "pub fn[T] " + maker + "::makei(",
    )
    let impl_norm = @fv_bridge.normalize_ws(impl_text)
    if maker == "FixedArray" {
      if !impl_norm.contains("FixedArray::make(length, value(0))") ||
        !impl_norm.contains("for i in 1..<length { array[i] = value(i) }") {
        fail("unsupported FixedArray::makei implementation")
      }
      specs.push({
        name,
        source: src_ty,
        destination: dst_ty,
        maker,
        count,
        read,
        start: "1",
        write: "i",
        argument: "i",
        initial: Some("0"),
      })
    } else {
      let write_idx = if impl_norm.contains("array.unsafe_set(i, f(i))") {
        "i"
      } else if impl_norm.contains("array.unsafe_set(0, f(i))") {
        "0"
      } else {
        fail("unsupported Array::makei implementation")
      }
      specs.push({
        name,
        source: src_ty,
        destination: dst_ty,
        maker,
        count,
        read,
        start: "0",
        write: write_idx,
        argument: "i",
        initial: None,
      })
    }
  }
  specs
}

///|
/// Computes the reachable nominal type graph from the 5 core root types and
/// generates SMT-LIB2 reachability goals proving no `Mutable` storage is reachable.
pub fn reachable_types(
  core : Map[String, String],
) -> (Array[String], Map[String, Array[String]]) raise {
  let roots = ["Value", "TypeRef", "TypeDesc", "CasePayload", "ReflectError"]
  let primitives = ["Int32", "Int64", "Bool", "Double", "String"]
  let all_src_parts : Array[String] = []
  for _, content in core {
    all_src_parts.push(content)
  }
  let combined = all_src_parts.join("\n")
  let pending : Array[String] = []
  for r in roots {
    pending.push(r)
  }
  let edges : Map[String, Array[String]] = Map([])
  while !pending.is_empty() {
    let owner = pending.pop().unwrap()
    if edges.contains(owner) || owner == "Mutable" {
      continue
    }
    let children : Array[String] = []
    edges.set(owner, children)
    if primitives.contains(owner) {
      continue
    }
    let text = find_type_decl(combined, owner)
    let lines = text.split("\n").map(fn(s) { s.to_owned() }).collect()
    let is_enum = lines[0].contains("enum ")
    for i = 1; i < lines.length() - 1; i = i + 1 {
      let line = lines[i]
      if is_enum {
        match line.find("(") {
          Some(open) => {
            if !line.has_suffix(")") {
              fail("unsupported variant: " + line)
            }
            let inner = line[open + 1:line.length() - 1].to_owned()
            for item in split_top_level_commas(inner) {
              for r in parse_type_refs(item.trim().to_owned()) {
                children.push(r)
                pending.push(r)
              }
            }
          }
          None => ()
        }
      } else {
        let trimmed = line.trim().to_owned()
        if trimmed.has_prefix("mut ") {
          children.push("Mutable")
        }
        match trimmed.find(" : ") {
          Some(colon) => {
            let ty = trimmed[colon + 3:].to_owned()
            for r in parse_type_refs(ty) {
              children.push(r)
              pending.push(r)
            }
          }
          None => fail("unsupported field: " + line)
        }
      }
    }
  }
  (roots, edges)
}

///|
fn find_type_decl(source : String, owner : String) -> String raise {
  let prefixes = [
    "pub(all) enum " + owner + " {",
    "priv enum " + owner + " {",
    "enum " + owner + " {",
    "pub(all) struct " + owner + " {",
    "priv struct " + owner + " {",
    "struct " + owner + " {",
  ]
  for prefix in prefixes {
    let found = try {
      let (t, _, _) = @fv_bridge.extract_declaration(source, prefix)
      Some(t)
    } catch {
      _ => None
    }
    match found {
      Some(t) => return t
      None => ()
    }
  }
  fail("missing type declaration " + owner)
}

///|
fn split_top_level_commas(text : String) -> Array[String] {
  let out : Array[String] = []
  let cur = StringBuilder()
  let mut depth = 0
  for c in text {
    if c == '(' || c == '[' {
      depth = depth + 1
      cur.write_char(c)
    } else if c == ')' || c == ']' {
      depth = depth - 1
      cur.write_char(c)
    } else if c == ',' && depth == 0 {
      out.push(cur.to_string())
      cur.reset()
    } else {
      cur.write_char(c)
    }
  }
  let tail = cur.to_string()
  if tail != "" {
    out.push(tail)
  }
  out
}

///|
fn parse_type_refs(raw : String) -> Array[String] raise {
  if raw.has_prefix("ReadOnlyArray[") && raw.has_suffix("]") {
    return parse_type_refs(raw[14:raw.length() - 1].to_owned())
  }
  for mut_prefix in ["Array[", "FixedArray[", "Map[", "Ref[", "ArrayView["] {
    if raw.has_prefix(mut_prefix) && raw.has_suffix("]") {
      return ["Mutable"]
    }
  }
  if raw.has_prefix("(") && raw.has_suffix(")") {
    let inner = raw[1:raw.length() - 1].to_owned()
    let out : Array[String] = []
    for part in split_top_level_commas(inner) {
      for r in parse_type_refs(part.trim().to_owned()) {
        out.push(r)
      }
    }
    return out
  }
  if raw != "" {
    return [raw]
  }
  fail("unsupported payload type " + raw)
}

///|
/// Builds SMT-LIB2 reachability goals for `payload_roots` and `payload_step`.
pub fn reachability_goals(
  roots : Array[String],
  edges : Map[String, Array[String]],
) -> Array[(String, Array[String], String, String)] {
  let names : Array[String] = []
  for owner, _ in edges {
    names.push(owner)
  }
  names.sort()
  let tags = names.join(" ") + " Mutable"
  let prelude = "(set-logic ALL)\n(declare-datatype Tag (" +
    tags +
    "))\n(declare-const parent Tag)\n(declare-const child Tag)\n"
  let start_parts : Array[String] = []
  for r in roots {
    start_parts.push("(= parent " + r + ")")
  }
  let start = "(or " + start_parts.join(" ") + ")"
  let trans_parts : Array[String] = []
  for owner, children in edges {
    for child in children {
      trans_parts.push("(and (= parent " + owner + ") (= child " + child + "))")
    }
  }
  let step = "(or " + trans_parts.join(" ") + ")"
  [
    ("payload_roots", [start], "(distinct parent Mutable)", prelude),
    (
      "payload_step",
      ["(distinct parent Mutable)", step],
      "(distinct child Mutable)",
      prelude,
    ),
  ]
}

///|
/// Runs the collection conversion and reachability verifier (`verify_collections.py` port).
pub async fn verify_collections(
  runtime : String,
  output_dir : String,
) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let prod_dir = runtime + "/src/core"
  let installed = @fv_bridge.core_library() + "/builtin"
  let solver = @fv_bridge.solver_path()
  let prod_files = @fv_bridge.production_files(prod_dir)
  let core : Map[String, String] = Map([])
  for path in prod_files {
    let base = @path.Path(path).basename().to_owned()
    let stem = base[:base.length() - 4].to_owned()
    core.set(stem, @fv_bridge.read_text(path))
  }
  let manifest_text = @fv_bridge.normalize_ws(
    @fv_bridge.read_text(prod_dir + "/moon.pkg"),
  )
  if manifest_text !=
    "import { \"moonreflect/moonreflect/core/internal/summary\", } proof_enabled = true" {
    fail("unexpected core package configuration")
  }
  let builtin : Map[String, String] = Map([])
  for entry in pinned_builtins() {
    let path = installed + "/" + entry.0 + ".mbt"
    if @fv_bridge.file_digest(path) != entry.1 {
      fail("unexpected library source: " + path)
    }
    builtin.set(entry.0, @fv_bridge.read_text(path))
  }
  let inventory = unit_inventory(core)
  check_getter_bindings(core, inventory)
  check_factory_bindings(core)
  let conversions = extract_conversions(core, builtin)
  let (roots, edges) = reachable_types(core)
  let goals_json : Array[@json.Json] = []
  let prelude = collection_prelude()
  for spec in conversions {
    for goal in conversion_goals(spec) {
      goals_json.push(
        @fv_bridge.discharge_smt(
          solver,
          output_dir,
          spec.name + "." + goal.0,
          goal.1,
          goal.2,
          prelude,
        ),
      )
    }
  }
  for goal in reachability_goals(roots, edges) {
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
  goals_json.length().to_string() + " collection VCs valid"
}

///|
/// Runs the 10 isolated collection mutation checks (`check_collection_mutations.py` port).
pub async fn check_collection_mutations(
  runtime : String,
  output_dir : String,
) -> String {
  @fs.mkdir(output_dir, recursive=true, allow_existing=true)
  let cases = [
    (
      "read", "error", "ReadOnlyArray::makei(values.length(), index => values[index])",
      "ReadOnlyArray::makei(values.length(), index => values[0])", "freeze_collection.prefix_step",
    ),
    (
      "length", "error", "  Array::makei(values.length(),", "  Array::makei(0,",
      "copy_collection.length",
    ),
    (
      "mutable", "value", "  depth_value : Int32", "  mut depth_value : Int32", "payload_step",
    ),
    (
      "escape", "value", "  ArrayItems(ReadOnlyArray[Value])", "  ArrayItems(Array[Value])",
      "payload_step",
    ),
    (
      "getter", "identity", "  copy_collection(self.arguments)", "  []", "unsupported query body for TypeRef::args",
    ),
    (
      "dispatch", "value_composite", "  project_items(ArrayInput(type_ref), items)",
      "  project_items(ArrayInput(type_ref), [])", "unsupported factory dispatch",
    ),
    (
      "unknown", "error", "fn[T] freeze_collection(", "#cfg(debug)\nfn[T] freeze_collection(",
      "unhandled annotation",
    ),
    (
      "extra", "error", "  Array::makei(values.length(),", "  ignore(values)\n  Array::makei(values.length(),",
      "unsupported declaration",
    ),
    (
      "shadow", "error", "fn[T] freeze_collection(", "fn freeze_collection() -> Unit {\n  ()\n}\n\n///|\nfn[T] freeze_collection(",
      "duplicate declaration",
    ),
  ]
  let receipts : Array[@json.Json] = []
  for item in cases {
    let (name, filename, before, after, expected) = item
    let folder = output_dir + "/" + name
    @fv_bridge.copy_runtime_tree(runtime, folder)
    let target = folder + "/src/core/" + filename + ".mbt"
    let mutated = @fv_bridge.apply_mutation(
      @fv_bridge.read_text(target),
      before,
      after,
    )
    @fv_bridge.write_text(target, mutated)
    let rejected = try {
      ignore(verify_collections(folder, folder + "/out"))
      ""
    } catch {
      err => err.to_string()
    }
    if !rejected.contains(expected) {
      fail("mutation " + name + " unexpected result: " + rejected)
    }
    receipts.push(
      @host.json_object([
        ("name", @host.json_string(name)),
        ("rejected_by", @host.json_string(expected)),
      ]),
    )
  }
  // 10th mutation: mutate pinned Array::makei in-memory and verify prefix_step fails
  let write_dir = output_dir + "/write"
  @fs.mkdir(write_dir, recursive=true, allow_existing=true)
  let installed = @fv_bridge.core_library() + "/builtin"
  let builtin : Map[String, String] = Map([])
  for entry in pinned_builtins() {
    builtin.set(
      entry.0,
      @fv_bridge.read_text(installed + "/" + entry.0 + ".mbt"),
    )
  }
  builtin.set(
    "array",
    @fv_bridge.apply_mutation(
      builtin.get("array").unwrap_or(""),
      "array.unsafe_set(i, f(i))",
      "array.unsafe_set(0, f(i))",
    ),
  )
  let core : Map[String, String] = Map([])
  core.set("error", @fv_bridge.read_text(runtime + "/src/core/error.mbt"))
  let specs = extract_conversions(core, builtin)
  let solver = @fv_bridge.solver_path()
  let mut write_rejected = false
  for spec in specs {
    if spec.name == "copy_collection" {
      for goal in conversion_goals(spec) {
        if goal.0 == "prefix_step" {
          let failed = try {
            ignore(
              @fv_bridge.discharge_smt(
                solver,
                write_dir,
                goal.0,
                goal.1,
                goal.2,
                collection_prelude(),
              ),
            )
            false
          } catch {
            _ => true
          }
          if failed {
            write_rejected = true
          }
        }
      }
    }
  }
  if !write_rejected {
    fail("write mutation was not rejected")
  }
  receipts.push(
    @host.json_object([
      ("name", @host.json_string("write")),
      ("rejected_by", @host.json_string("prefix_step")),
    ]),
  )
  @fv_bridge.write_text(
    output_dir + "/mutations.json",
    @json.Json::array(receipts).stringify(indent=2),
  )
  receipts.length().to_string() + " isolated mutations rejected"
}
