///|
const EMPTY_MAP_EXPR : String = "Map::Map(([] : ReadOnlyArray)[:])"

///|
const QUEUE_COND : String = "(cursor < Array::length(queue)) && (cursor < 10000)"

///|
fn smt_operator(op : String) -> String? {
  match op {
    "==" => Some("=")
    "!=" => Some("distinct")
    ">" => Some(">")
    "<" => Some("<")
    ">=" => Some(">=")
    "<=" => Some("<=")
    _ => None
  }
}

///|
fn visibility_flag(token : String) -> String? {
  match token {
    "field.reflect" => Some("field_visible")
    "case_item.reflect" => Some("case_visible")
    "field#1.reflect" => Some("named_visible")
    _ => None
  }
}

///|
/// Translates a typed-tree visibility guard expression into a QF_LIA SMT-LIB2 Boolean term.
pub fn visibility_condition(
  tokens : Array[String],
  allow_cursor : Bool,
) -> String raise {
  if tokens.length() == 1 {
    match visibility_flag(tokens[0]) {
      Some(flag) => return flag
      None => ()
    }
  }
  if tokens.length() == 2 && tokens[0] == "!" {
    let inner = visibility_condition([tokens[1]], allow_cursor)
    return "(not " + inner + ")"
  }
  if allow_cursor &&
    tokens.length() == 7 &&
    (tokens[1] == "&&" || tokens[1] == "||") &&
    tokens[2] == "(" &&
    tokens[3] == "cursor" &&
    @host.decimal_text(tokens[5]) &&
    tokens[6] == ")" {
    match (visibility_flag(tokens[0]), smt_operator(tokens[4])) {
      (Some(flag), Some(op)) => {
        let conj = if tokens[1] == "&&" { "and" } else { "or" }
        return "(" +
          conj +
          " " +
          flag +
          " (" +
          op +
          " public_cursor " +
          tokens[5] +
          "))"
      }
      _ => ()
    }
  }
  fail("unsupported visibility condition " + tokens.join(" "))
}

///|
/// Recorded traversal access site with its enclosing scopes and guards.
pub struct TraversalSite {
  start : Int32
  end : Int32
  scopes : Array[String]
  access : Array[String]
  guards : Array[String]
}

///|
priv struct PathWalker {
  name : String
  body : Array[String]
  mut position : Int32
  scopes : Array[String]
  guards : Array[String]
  sites : Map[String, TraversalSite]
}

///|
fn PathWalker::new(
  name : String,
  graph : Map[String, GenGraphNode],
  sites : Map[String, TraversalSite],
) -> PathWalker raise {
  let node = match graph.get(name) {
    Some(n) => n
    None => fail("missing function in graph: " + name)
  }
  { name, body: node.body, position: 0, scopes: [], guards: [], sites, }
}

///|
fn PathWalker::consume(self : PathWalker, tokens : Array[String]) -> Unit raise {
  let start = self.position
  let end = start + tokens.length()
  if end > self.body.length() {
    fail(
      "unsupported traversal in " +
      self.name +
      " at token " +
      start.to_string() +
      ": unexpected end of body",
    )
  }
  for i = 0; i < tokens.length(); i = i + 1 {
    if self.body[start + i] != tokens[i] {
      fail(
        "unsupported traversal in " +
        self.name +
        " at token " +
        (start + i).to_string() +
        ": expected " +
        tokens[i] +
        ", got " +
        self.body[start + i],
      )
    }
  }
  self.position = end
}

///|
fn PathWalker::take(self : PathWalker, text : String) -> Unit raise {
  self.consume(tokenize_tast(text))
}

///|
fn PathWalker::block(
  self : PathWalker,
  header : String,
  body_fn : () -> Unit raise,
) -> Unit raise {
  let header_toks = tokenize_tast(header)
  header_toks.push("{")
  self.consume(header_toks)
  self.scopes.push(header)
  body_fn()
  self.consume(["}"])
  ignore(self.scopes.pop())
}

///|
fn PathWalker::visibility(
  self : PathWalker,
  body_fn : () -> Unit raise,
) -> Unit raise {
  let start = self.position
  require(
    start < self.body.length() && self.body[start] == "if",
    "expected visibility check in " + self.name,
  )
  let mut stop = start
  while stop < self.body.length() && self.body[stop] != "{" {
    stop = stop + 1
  }
  require(
    stop < self.body.length(),
    "unterminated visibility check in " + self.name,
  )
  let cond : Array[String] = []
  for i = start + 1; i < stop; i = i + 1 {
    cond.push(self.body[i])
  }
  self.guards.push(
    visibility_condition(cond, self.name == "schema.public_instances"),
  )
  self.position = stop + 1
  body_fn()
  self.consume(["}"])
  ignore(self.guards.pop())
}

///|
fn PathWalker::extra_guards(
  self : PathWalker,
  body_fn : () -> Unit raise,
) -> Unit raise {
  let start = self.position
  if start >= self.body.length() || self.body[start] != "if" {
    body_fn()
    return
  }
  require(
    start + 4 < self.body.length(),
    "unsupported visit condition in " + self.name,
  )
  let variable = self.body[start + 1]
  let operator = self.body[start + 2]
  let literal = self.body[start + 3]
  let brace = self.body[start + 4]
  let smt_op = match smt_operator(operator) {
    Some(op) => op
    None => fail("unsupported visit condition in " + self.name)
  }
  require(
    self.scopes.contains("while " + QUEUE_COND) &&
    variable == "cursor" &&
    @host.decimal_text(literal) &&
    brace == "{",
    "unsupported visit condition in " +
    self.name +
    " at token " +
    start.to_string(),
  )
  self.position = start + 5
  self.guards.push("(" + smt_op + " cursor " + literal + ")")
  self.extra_guards(body_fn)
  self.consume(["}"])
  ignore(self.guards.pop())
}

///|
fn PathWalker::visit(
  self : PathWalker,
  label : String,
  expression : String,
) -> Unit raise {
  let site = self.name + "." + label
  require(!self.sites.contains(site), "duplicate traversal site " + site)
  let start = self.position
  self.take(expression)
  let access : Array[String] = []
  for i = start; i < self.position; i = i + 1 {
    access.push(self.body[i])
  }
  self.sites.set(site, {
    start,
    end: self.position,
    scopes: self.scopes.copy(),
    access,
    guards: self.guards.copy(),
  })
}

///|
fn PathWalker::finish(self : PathWalker) -> Unit raise {
  require(
    self.position == self.body.length() &&
    self.scopes.is_empty() &&
    self.guards.is_empty(),
    "unsupported trailing traversal in " +
    self.name +
    " at token " +
    self.position.to_string(),
  )
}

///|
fn walk_expansion(path : PathWalker) -> Unit raise {
  path.take(
    "let declarations : Map = declaration_map(schema.declarations) let slots : Map = " +
    EMPTY_MAP_EXPR +
    " let queue : Array = [] let trace : Array = [] let roots : Array = []",
  )
  path.block("for index, root in ReadOnlyArray::iter2(schema.roots)", () => {
    path.visit(
      "resolve_root",
      "match resolve_type_expr(root, " +
      EMPTY_MAP_EXPR +
      ", declarations, ReadOnlyArray::op_get(schema.root_paths,index), 1) { Ok(value) => Array::push(roots,value) Err(err) => return Err(SchemaError::with_source(err,ReadOnlyArray::op_get(schema.root_sources,index))) }",
    )
  })
  path.block("for index#1, root#1 in roots", () => {
    path.visit(
      "root", "match add_instance(root#1, ReadOnlyArray::op_get(schema.root_paths,index#1), declarations,slots,queue,trace,-1) { Ok => () Err(err#1) => return Err(SchemaError::with_source(err#1,ReadOnlyArray::op_get(schema.root_sources,index#1))) }",
    )
  })
  path.visit("roots_drained", "Array::push(trace,Drained(-1))")
  path.take("let mut cursor : Int = 0")
  fn walk_member(
    label : String,
    header : String,
    target : String,
    suffix : String,
    number : String,
  ) -> Unit raise {
    path.extra_guards(() => {
      path.block(header, () => {
        path.extra_guards(() => {
          path.visit(
            label,
            "match add_instance(" +
            target +
            ", \"\\{instance.declaration.path}" +
            suffix +
            "\", declarations,slots,queue,trace,cursor) { Ok => () Err(err#" +
            number +
            ") => return Err(SchemaError::with_source(err#" +
            number +
            ",instance.declaration.source)) }",
          )
        })
      })
    })
  }
  path.block("while " + QUEUE_COND, () => {
    path.take("let instance : Instance = Array::op_get(queue,cursor)")
    walk_member(
      "field", "for index#2, field in ReadOnlyArray::iter2(instance.fields)", "field.type_ref",
      ".fields[\\{index#2}].type", "2",
    )
    path.extra_guards(() => {
      path.block(
        "for case_index, case_item in ReadOnlyArray::iter2(instance.cases)",
        () => {
          path.extra_guards(() => {
            path.block("match case_item.payload", () => {
              path.take("ResolvedPayload::Unit => ()")
              walk_member(
                "tuple", "ResolvedPayload::Tuple(items) => for index#3, item in ReadOnlyArray::iter2(items)",
                "item", ".cases[\\{case_index}].payload.items[\\{index#3}]", "3",
              )
              walk_member(
                "named", "ResolvedPayload::Named(fields) => for index#4, field#1 in ReadOnlyArray::iter2(fields)",
                "field#1.type_ref", ".cases[\\{case_index}].payload.fields[\\{index#4}].type",
                "4",
              )
            })
          })
        },
      )
    })
    path.visit("drained", "Array::push(trace,Drained(cursor))")
    path.take(
      "cursor = measure.advance_instance_cursor(cursor,Array::length(queue))",
    )
  })
  path.take(
    "let keys : Array = Array::map(queue,fn(instance#1 : Instance) -> identity.TypeRef { instance#1.type_ref },) " +
    "if !closed_worklist(ReadOnlyArray::from_array(keys[:]),ReadOnlyArray::from_array(trace[:])) " +
    "{ return Err(error(\"InvalidSchema\",\"roots\",\"inconsistent instance closure\")) } " +
    "let requested : ReadOnlyArray = ReadOnlyArray::from_array(roots[:]) " +
    "Ok({ declarations:schema.declarations, roots:requested, ordered_roots:distinct_roots(requested), " +
    "instances:ReadOnlyArray::from_array(queue[:]) })",
  )
}

///|
fn walk_declaration_lookup(
  path : PathWalker,
  value : String,
  bound : String,
  length_expr : String,
) -> Unit raise {
  let tmpl = "let key : String = \"\\{VALUE.ns}:\\{VALUE.name}:\\{Int::to_string(VALUE.schema_version)}\" " +
    "let declaration : DeclarationExpr = match Map::get(declarations,key) { Some(BOUND) => BOUND " +
    "None => return Err(error(\"UnresolvedType\",path,\"unresolved named type \\{VALUE.name}\")) } " +
    "if LENGTH != ReadOnlyArray::length(declaration.parameters) { " +
    "return Err(error(\"InvalidArity\",path,\"named arity mismatch\")) }"
  path.take(
    tmpl
    .replace_all(old="VALUE", new=value)
    .replace_all(old="BOUND", new=bound)
    .replace_all(old="LENGTH", new=length_expr),
  )
}

///|
fn walk_admission(path : PathWalker) -> Unit raise {
  fn walk_arg(label : String, suffix : String) -> Unit raise {
    path.block(
      "for index" +
      suffix +
      ", arg" +
      suffix +
      " in ReadOnlyArray::iter2(value.args)",
      () => {
        let tmpl = "match add_instance(argSUFFIX,\"\\{path}.args[\\{indexSUFFIX}]\",declarations,slots,queue,trace,owner) { Ok => () Err(errSUFFIX) => return Err(errSUFFIX) }"
        path.visit(label, tmpl.replace_all(old="SUFFIX", new=suffix))
      },
    )
  }
  path.take(
    "if !identity.is_within_depth_limit(value) { return Err(error(\"LimitExceeded\",path,\"type depth exceeds 64\")) }",
  )
  path.block("if value.form == \"builtin\"", () => {
    walk_arg("builtin_argument", "")
    path.take("return Ok(())")
  })
  walk_declaration_lookup(
    path, "value", "value#1", "ReadOnlyArray::length(value.args)",
  )
  walk_arg("named_argument", "#1")
  path.block(
    "let slot : Int = match instance_action(Array::length(queue),Map::get(slots,value))",
    () => {
      path.block("Reuse(previous) =>", () => {
        path.visit(
          "reuse", "Array::push(trace,Reference(owner,previous,value))",
        )
        path.take("return Ok(())")
      })
      path.take(
        "Append(slot#1) => slot#1 Exhausted => return Err(error(\"LimitExceeded\",path,\"instance budget exceeded\"))",
      )
    },
  )
  path.take("let environment : Map = " + EMPTY_MAP_EXPR)
  path.block(
    "for index#2, parameter in ReadOnlyArray::iter2(declaration.parameters)",
    () => {
      path.visit(
        "parameter", "Map::set(environment,parameter,ReadOnlyArray::op_get(value.args,index#2))",
      )
    },
  )
  for
    spec in [
      ("fields", "field", "resolve_field", "type", "3", "value#2", "err#2"),
      ("cases", "case_item", "resolve_case", "payload", "4", "value#3", "err#3"),
    ] {
    let (collection, item, operation, suffix, number, val_name, err_name) = spec
    path.take("let " + collection + " : Array = []")
    path.block(
      "for index#" +
      number +
      ", " +
      item +
      " in ReadOnlyArray::iter2(declaration." +
      collection +
      ")",
      () => {
        let source = "\"\\{declaration.path}." +
          collection +
          "[\\{index#" +
          number +
          "}]." +
          suffix +
          "\""
        path.visit(
          collection,
          "match " +
          operation +
          "(" +
          item +
          ",environment,declarations," +
          source +
          ") { Ok(" +
          val_name +
          ") => Array::push(" +
          collection +
          "," +
          val_name +
          ") Err(" +
          err_name +
          ") => return Err(" +
          err_name +
          ") }",
        )
      },
    )
  }
  path.visit(
    "admit",
    "Map::set(slots,value,slot) Array::push(queue,{ type_ref:value, declaration:declaration, " +
    "fields:ReadOnlyArray::from_array(fields[:]),cases:ReadOnlyArray::from_array(cases[:]) }) " +
    "Array::push(trace,Reference(owner,slot,value))",
  )
  path.take("Ok(())")
}

///|
fn walk_substitution(path : PathWalker) -> Unit raise {
  path.take(
    "if depth > 64 { return Err(error(\"LimitExceeded\",path,\"type depth exceeds 64\")) } " +
    "if expr.form == \"param\" { return match Map::get(environment,expr.parameter) { Some(value) => Ok(value) " +
    "None => Err(error(\"InvalidSchema\",path,\"unbound parameter \\{expr.parameter}\")) } } let args : Array = []",
  )
  path.block("for index, arg in ReadOnlyArray::iter2(expr.args)", () => {
    path.visit(
      "argument", "match resolve_type_expr(arg,environment,declarations,\"\\{path}.args[\\{index}]\",measure.advance_type_depth(depth)) { Ok(value#1) => Array::push(args,value#1) Err(err) => return Err(err) }",
    )
  })
  path.take(
    "if expr.form == \"builtin\" { return Ok(identity.builtin(expr.tag,args)) }",
  )
  walk_declaration_lookup(path, "expr", "value#2", "Array::length(args)")
  path.take("Ok(identity.named(expr.ns,expr.name,expr.schema_version,args))")
}

///|
fn walk_payload(path : PathWalker) -> Unit raise {
  path.block("let payload : Result = match case_item.payload", () => {
    path.take("PayloadExpr::Unit => Ok(ResolvedPayload::Unit)")
    for
      spec in [
        ("Tuple", "", "items", "item", "resolve_type_expr", "]\",1"),
        ("Named", "#1", "fields", "field", "resolve_payload_field", "].type\""),
      ] {
      let (kind, suffix, collection, item, operation, tail) = spec
      path.block("PayloadExpr::" + kind + "(" + collection + ") =>", () => {
        path.take("let resolved" + suffix + " : Array = []")
        path.block(
          "for index" +
          suffix +
          ", " +
          item +
          " in ReadOnlyArray::iter2(" +
          collection +
          ")",
          () => {
            let source = "\"\\{path}." +
              collection +
              "[\\{index" +
              suffix +
              "}" +
              tail
            path.visit(
              kind,
              "match " +
              operation +
              "(" +
              item +
              ",environment,declarations," +
              source +
              ") { Ok(value" +
              suffix +
              ") => Array::push(resolved" +
              suffix +
              ",value" +
              suffix +
              ") Err(err" +
              suffix +
              ") => return Err(err" +
              suffix +
              ") }",
            )
          },
        )
        path.take(
          "Ok(ResolvedPayload::" +
          kind +
          "(ReadOnlyArray::from_array(resolved" +
          suffix +
          "[:])))",
        )
      })
    }
  })
  path.take(
    "match payload { Ok(value#2) => Ok({ id:case_item.id, name:case_item.name, payload:value#2, reflect:case_item.reflect }) Err(err#2) => Err(err#2) }",
  )
}

///|
fn walk_projected_members(
  path : PathWalker,
  instance : String,
  target : String,
  prefix : String,
) -> Unit raise {
  path.block("for field in ReadOnlyArray::iter(" + instance + ".fields)", () => {
    path.visibility(() => {
      path.visit("field", "Array::push(" + target + ",field.type_ref)")
    })
  })
  path.block("for case_item in ReadOnlyArray::iter(" + instance + ".cases)", () => {
    path.visibility(() => {
      path.block("match case_item.payload", () => {
        path.take(prefix + "ResolvedPayload::Unit => ()")
        path.block(
          prefix +
          "ResolvedPayload::Tuple(items) => for item in ReadOnlyArray::iter(items)",
          () => path.visit("tuple", "Array::push(" + target + ",item)"),
        )
        path.block(
          prefix +
          "ResolvedPayload::Named(fields) => for field#1 in ReadOnlyArray::iter(fields)",
          () => {
            path.visibility(() => {
              path.visit(
                "named",
                "Array::push(" + target + ",field#1.type_ref)",
              )
            })
          },
        )
      })
    })
  })
}

///|
fn walk_projection(path : PathWalker) -> Unit raise {
  path.take(
    "let ordered : ReadOnlyArray = sorted_instances(schema) let all : Map = " +
    EMPTY_MAP_EXPR,
  )
  path.block("for instance in ReadOnlyArray::iter(ordered)", () => {
    path.visit("index", "Map::set(all,instance.type_ref,instance)")
  })
  path.take(
    "let exposed_keys : Map = " + EMPTY_MAP_EXPR + " let frontier : Array = []",
  )
  path.block("for root in ReadOnlyArray::iter(schema.ordered_roots)", () => {
    path.visit("root", "Array::push(frontier,root)")
  })
  path.take("let mut cursor : Int = 0")
  path.block("while cursor < Array::length(frontier)", () => {
    path.take(
      "let value : identity.TypeRef = Array::op_get(frontier,cursor) cursor = cursor + 1 " +
      "let stack : Array = [] Array::push(stack,value) let mut walk : Int = 0",
    )
    path.block("while walk < Array::length(stack)", () => {
      path.take(
        "let current : identity.TypeRef = Array::op_get(stack,walk) walk = walk + 1",
      )
      path.block("if current.form == \"named\"", () => {
        path.block(
          "if Map::contains(all,current) && (!Map::contains(exposed_keys,current))",
          () => {
            path.visit(
              "discover", "Map::set(exposed_keys,current,()) let instance#1 : Instance = Option::unwrap(Map::get(all,current))",
            )
            walk_projected_members(path, "instance#1", "frontier", "")
          },
        )
      })
      path.block("for arg in ReadOnlyArray::iter(current.args)", () => {
        path.visit("argument", "Array::push(stack,arg)")
      })
    })
  })
  path.take("let exposed : Array = []")
  path.block("for instance#2 in ReadOnlyArray::iter(ordered)", () => {
    path.block("if Map::contains(exposed_keys,instance#2.type_ref)", () => {
      path.visit("emit", "Array::push(exposed,instance#2)")
    })
  })
  path.take("exposed")
}

///|
fn walk_discovery(path : PathWalker) -> Unit raise {
  path.take("let queue : Array = []")
  path.block("for root in ReadOnlyArray::iter(roots)", () => {
    path.visit("root", "Array::push(queue,root)")
  })
  path.block("for instance in ReadOnlyArray::iter(instances)", () => {
    path.visit("instance", "Array::push(queue,instance.type_ref)")
    walk_projected_members(path, "instance", "queue", "schema.")
  })
  path.take(
    "let references : Array = [] let seen : Map = " +
    EMPTY_MAP_EXPR +
    " let mut cursor : Int = 0",
  )
  path.block("while cursor < Array::length(queue)", () => {
    path.take(
      "let value : identity.TypeRef = Array::op_get(queue,cursor) " +
      "cursor = render.advance_render_cursor(cursor,Array::length(queue)) " +
      "if Map::contains(seen,value) { continue }",
    )
    path.visit(
      "discover", "Map::set(seen,value,()) Array::push(references,value)",
    )
    path.block("for arg in ReadOnlyArray::iter(value.args)", () => {
      path.visit("argument", "Array::push(queue,arg)")
    })
  })
  path.take("ReadOnlyArray::from_array(references[:])")
}

///|
/// Walks all 18 resolver, projection, discovery, and helper typed bodies,
/// returning `(sites, checked_function_names)`.
pub fn control_paths(
  graph : Map[String, GenGraphNode],
) -> (Map[String, TraversalSite], Array[String]) raise {
  let sites : Map[String, TraversalSite] = Map([])
  let checked : Array[String] = []
  let readers : Array[(String, (PathWalker) -> Unit raise)] = [
    ("schema.resolve_schema", walk_expansion),
    ("schema.add_instance", walk_admission),
    ("schema.resolve_type_expr", walk_substitution),
    ("schema.resolve_case", walk_payload),
    ("schema.public_instances", walk_projection),
    ("codegen.render_references", walk_discovery),
  ]
  for entry in readers {
    let path = PathWalker::new(entry.0, graph, sites)
    (entry.1)(path)
    path.finish()
    checked.push(entry.0)
  }
  let field_body = "match resolve_type_expr(field.type_expr,environment,declarations,path,1) { Ok(value) => " +
    "Ok({ id:field.id, name:field.name, type_ref:value, reflect:field.reflect }) Err(err) => Err(err) }"
  let exact : Array[(String, String)] = [
    ("schema.resolve_field", field_body),
    ("schema.resolve_payload_field", field_body),
    (
      "schema.declaration_map",
      "let result : Map = " +
      EMPTY_MAP_EXPR +
      " for declaration in ReadOnlyArray::iter(declarations) { Map::set(result,declaration_key(declaration),declaration) } result",
    ),
    (
      "schema.declaration_key", "\"\\{declaration.ns}:\\{declaration.name}:\\{Int::to_string(declaration.schema_version)}\"",
    ),
    (
      "schema.instance_action", "match existing { Some(slot) => Reuse(slot) None => if measure.admit_instance(count,10000) < 0 { Exhausted } else { Append(count) } }",
    ),
    (
      "identity.builtin", "{ form:\"builtin\", tag:tag, ns:\"\", name:\"\", schema_version:0, args:ReadOnlyArray::from_array(args[:]) }",
    ),
    (
      "identity.named", "{ form:\"named\", tag:\"\", ns:ns, name:name, schema_version:schema_version, args:ReadOnlyArray::from_array(args[:]) }",
    ),
    ("identity.is_within_depth_limit", "fits_depth(value,depth_fuel(64))"),
    ("measure.advance_instance_cursor", "cursor + 1"),
    ("measure.advance_type_depth", "depth + 1"),
    ("render.advance_render_cursor", "cursor + 1"),
    (
      "codegen.public_graph", "ReadOnlyArray::from_array(schema.public_instances(schema)[:])",
    ),
  ]
  for entry in exact {
    let path = PathWalker::new(entry.0, graph, sites)
    path.take(entry.1)
    path.finish()
    checked.push(entry.0)
  }
  checked.sort()
  (sites, checked)
}

///|
fn member_condition(site : TraversalSite) -> String raise {
  let conditions : Array[String] = []
  for scope in site.scopes {
    let tokens = tokenize_tast(scope)
    if scope == "while " + QUEUE_COND {
      conditions.push("(< cursor size)")
      conditions.push("(< cursor " + tokens[tokens.length() - 2] + ")")
    } else if scope == "while cursor < Array::length(frontier)" {
      conditions.push("(< frontier_slot frontier_size)")
    } else if scope == "while walk < Array::length(stack)" {
      conditions.push("(< stack_slot stack_size)")
    } else if scope == "if current.form == \"named\"" {
      conditions.push("is_named")
    } else if scope ==
      "if Map::contains(all,current) && (!Map::contains(exposed_keys,current))" {
      conditions.push("present")
      conditions.push("(not seen)")
    } else if tokens == ["match", "case_item.payload"] {
      continue
    } else {
      let mut rest = tokens
      let mut arrow_idx = -1
      for i = 0; i < rest.length(); i = i + 1 {
        if rest[i] == "=>" {
          arrow_idx = i
          break
        }
      }
      if arrow_idx >= 0 {
        let ctor_raw = rest[0]
        let ctor = if ctor_raw.has_prefix("schema.") {
          ctor_raw[7:].to_owned()
        } else {
          ctor_raw
        }
        let code = match ctor {
          "ResolvedPayload::Tuple" => "1"
          "ResolvedPayload::Named" => "2"
          _ => fail("unsupported payload constructor " + ctor)
        }
        conditions.push("(= payload " + code + ")")
        let next : Array[String] = []
        for i = arrow_idx + 1; i < rest.length(); i = i + 1 {
          next.push(rest[i])
        }
        rest = next
      }
      let mut in_idx = -1
      for i = 0; i < rest.length(); i = i + 1 {
        if rest[i] == "in" {
          in_idx = i
          break
        }
      }
      require(
        in_idx >= 0 &&
        rest[0] == "for" &&
        rest.length() - (in_idx + 1) == 4 &&
        (
          rest[in_idx + 1] == "ReadOnlyArray::iter" ||
          rest[in_idx + 1] == "ReadOnlyArray::iter2"
        ) &&
        rest[in_idx + 2] == "(" &&
        rest[in_idx + 4] == ")",
        "unsupported member loop " + scope,
      )
      let src_name = rest[in_idx + 3].replace_all(
        old="instance#1.",
        new="instance.",
      )
      let pair = match src_name {
        "instances" => ("instance_index", "instance_count")
        "instance.fields" => ("field_index", "field_count")
        "instance.cases" => ("case_index", "case_count")
        "items" => ("item_index", "item_count")
        "fields" => ("named_index", "named_count")
        _ => fail("unsupported member loop source " + src_name)
      }
      conditions.push("(< " + pair.0 + " " + pair.1 + ")")
    }
  }
  for g in site.guards {
    conditions.push(g)
  }
  require(!conditions.is_empty(), "missing member path")
  "(and " + conditions.join(" ") + ")"
}

///|
/// Verifies all 9 member coverage obligations via Z3 QF_LIA and writes `control.smt2` and `control.json`.
pub async fn verify_traversal(
  graph : Map[String, GenGraphNode],
  destination : String,
) -> Unit {
  let report_path = destination + "/control.json"
  let (sites, functions) = control_paths(graph) catch {
    err => {
      let obj = @host.json_object([
        ("status", @host.json_string("unsupported")),
        ("error", @host.json_string(err.to_string())),
      ])
      @fv_bridge.write_text(report_path, obj.stringify(indent=2) + "\n")
      fail(err.to_string())
    }
  }
  let variables = [
    "cursor", "size", "payload", "field_index", "field_count", "case_index", "case_count",
    "item_index", "item_count", "named_index", "named_count", "frontier_slot", "frontier_size",
    "public_cursor", "stack_slot", "stack_size", "instance_index", "instance_count",
  ]
  let flags = [
    "is_named", "present", "seen", "field_visible", "case_visible", "named_visible",
  ]
  let base : Array[String] = ["(set-logic QF_LIA)"]
  for v in variables {
    base.push("(declare-const " + v + " Int)")
  }
  for f in flags {
    base.push("(declare-const " + f + " Bool)")
  }
  for v in variables {
    base.push("(assert (<= 0 " + v + "))")
  }
  base.push("(assert (and (< cursor size) (<= size 10000) (<= payload 2)))")
  base.push("(assert (= public_cursor (+ frontier_slot 1)))")
  let expected : Array[(String, String)] = [
    ("schema.resolve_schema.field", "(< field_index field_count)"),
    (
      "schema.resolve_schema.tuple", "(and (< case_index case_count) (= payload 1) (< item_index item_count))",
    ),
    (
      "schema.resolve_schema.named", "(and (< case_index case_count) (= payload 2) (< named_index named_count))",
    ),
  ]
  let public_active = "(< frontier_slot frontier_size) (< stack_slot stack_size) is_named present (not seen)"
  for
    fn_pair in [
      ("schema.public_instances", public_active),
      ("codegen.render_references", "(< instance_index instance_count)"),
    ] {
    for
      mem_pair in [
        ("field", "(< field_index field_count)", "field_visible"),
        (
          "tuple", "(and (< case_index case_count) (= payload 1) (< item_index item_count))",
          "case_visible",
        ),
        (
          "named", "(and (< case_index case_count) (= payload 2) (< named_index named_count))",
          "case_visible named_visible",
        ),
      ] {
      expected.push(
        (
          fn_pair.0 + "." + mem_pair.0,
          "(and " + fn_pair.1 + " " + mem_pair.1 + " " + mem_pair.2 + ")",
        ),
      )
    }
  }
  let commands : Array[String] = base.copy()
  let checks_by_site : Map[String, String] = Map([])
  for entry in expected {
    let site = match sites.get(entry.0) {
      Some(s) => s
      None => fail("missing traversal site " + entry.0)
    }
    let reached = member_condition(site)
    let assertion = "(assert (distinct " + entry.1 + " " + reached + "))"
    checks_by_site.set(entry.0, assertion)
    commands.push("(push)")
    commands.push(assertion)
    commands.push("(check-sat)")
    commands.push("(pop)")
  }
  let smt_path = destination + "/control.smt2"
  @fv_bridge.write_text(smt_path, commands.join("\n") + "\n")
  let (_, solver) = lock_gen_tools()
  let res = @host.command(".", [solver, "-T:10", smt_path])
  require(res.code == 0, "z3 failed on control.smt2: " + res.output)
  let answers : Array[String] = []
  for line in res.output.split("\n") {
    let s = line.to_owned().trim().to_owned()
    if s != "" {
      answers.push(s)
    }
  }
  require(
    answers.length() == expected.length() &&
    answers.iter().all(fn(a) { a == "sat" || a == "unsat" }),
    "incomplete control obligations",
  )
  let query_entries : Array[(String, @json.Json)] = []
  let witness_entries : Array[(String, @json.Json)] = []
  let failed_names : Array[String] = []
  for i = 0; i < expected.length(); i = i + 1 {
    let name = expected[i].0
    let ans = answers[i]
    query_entries.push((name, @host.json_string(ans)))
    if ans == "sat" {
      failed_names.push(name)
      let model_path = destination + "/" + name + ".smt2"
      let model_cmds = base.copy()
      model_cmds.push(checks_by_site.get(name).unwrap())
      model_cmds.push("(check-sat)")
      let all_vars = variables.copy()
      for f in flags {
        all_vars.push(f)
      }
      model_cmds.push("(get-value (" + all_vars.join(" ") + "))")
      @fv_bridge.write_text(model_path, model_cmds.join("\n") + "\n")
      let w_res = @host.command(".", [solver, "-T:10", model_path])
      require(
        w_res.code == 0 && w_res.output.has_prefix("sat\n"),
        "missing traversal counterexample",
      )
      witness_entries.push((name, @host.json_string(w_res.output)))
    }
  }
  let report = @host.json_object([
    (
      "status",
      @host.json_string(
        if witness_entries.is_empty() {
          "checked"
        } else {
          "counterexample"
        },
      ),
    ),
    ("functions", @host.strings_json(functions)),
    ("obligations", map_string_json(checks_by_site)),
    ("queries", @host.json_object(query_entries)),
    ("witnesses", @host.json_object(witness_entries)),
  ])
  @fv_bridge.write_text(report_path, report.stringify(indent=2) + "\n")
  require(
    witness_entries.is_empty(),
    "traversal counterexample " + failed_names.join(", "),
  )
}
