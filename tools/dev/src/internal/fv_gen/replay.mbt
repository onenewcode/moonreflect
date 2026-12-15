///|
/// Production SMT suite names and their expected query counts.
pub fn replay_suite_counts() -> Array[(String, Int32)] {
  [
    ("effects", 15),
    ("reads", 14),
    ("control", 9),
    ("bindings", 6),
    ("serialization", 11),
  ]
}

///|
/// Splits a combined SMT-LIB2 file into per-query SMT-LIB2 snippets.
pub fn split_queries(
  smt_text : String,
  suite : String,
  query_names : Array[String],
  identifiers : Map[String, String],
) -> Array[(String, Array[String])] raise {
  let lines : Array[String] = []
  for line in smt_text.split("\n") {
    let s = line.to_owned()
    if s != "" {
      lines.push(s)
    }
  }
  if suite == "effects" || suite == "reads" {
    let mut first_query = -1
    for i = 0; i < lines.length(); i = i + 1 {
      if lines[i].has_prefix("(query ") {
        first_query = i
        break
      }
    }
    require(first_query >= 0, "missing query in " + suite)
    let sym_to_name : Map[String, String] = Map([])
    for name, sym in identifiers {
      sym_to_name.set(sym, name)
    }
    let header = slice_tokens(lines, 0, first_query)
    let out : Array[(String, Array[String])] = []
    for i = first_query; i < lines.length(); i = i + 1 {
      let line = lines[i]
      require(
        line.has_prefix("(query ") && line.has_suffix(")"),
        "malformed query line in " + suite,
      )
      let sym = line[7:line.length() - 1].to_owned()
      let name = match sym_to_name.get(sym) {
        Some(n) => n
        None => fail("unknown query symbol " + sym)
      }
      let q_lines = header.copy()
      q_lines.push(line)
      out.push((name, q_lines))
    }
    require(
      out.length() == query_names.length(),
      "wrong query list for " + suite,
    )
    return out
  }
  let mut first_push = -1
  for i = 0; i < lines.length(); i = i + 1 {
    if lines[i] == "(push)" {
      first_push = i
      break
    }
  }
  require(first_push >= 0, "missing (push) in " + suite)
  let header = slice_tokens(lines, 0, first_push)
  let out : Array[(String, Array[String])] = []
  let mut pos = first_push
  let mut idx = 0
  while pos < lines.length() {
    require(
      pos + 3 < lines.length() &&
      lines[pos] == "(push)" &&
      lines[pos + 1].has_prefix("(assert ") &&
      lines[pos + 2] == "(check-sat)" &&
      lines[pos + 3] == "(pop)",
      "unsupported SMT in " + suite,
    )
    require(idx < query_names.length(), "wrong query block count in " + suite)
    let q_lines = header.copy()
    q_lines.push(lines[pos])
    q_lines.push(lines[pos + 1])
    q_lines.push(lines[pos + 2])
    q_lines.push(lines[pos + 3])
    out.push((query_names[idx], q_lines))
    pos = pos + 4
    idx = idx + 1
  }
  require(idx == query_names.length(), "wrong query block count in " + suite)
  out
}

///|
async fn solve_smt_expect(smt_path : String, expected : Array[String]) -> Unit {
  let (_, solver) = lock_gen_tools()
  let res = @host.command(".", [solver, "-T:20", smt_path])
  require(res.code == 0, "z3 replay failed on " + smt_path + ": " + res.output)
  let answers : Array[String] = []
  for line in res.output.split("\n") {
    let s = line.to_owned().trim().to_owned()
    if s != "" {
      answers.push(s)
    }
  }
  require(answers == expected, "unexpected replay of " + smt_path)
}

///|
/// Rebuilds compiler evidence, replays all 55 production SMT queries, and checks Coq induction.
pub async fn run_replay(repository : String, destination : String) -> String {
  @fs.mkdir(destination, recursive=true, allow_existing=true)
  let module_dir = repository + "/tools/gen"
  let typed_dir = destination + "/typed"
  let trees = compile_gen_modes(module_dir, typed_dir)
  let graph = verify_effects(trees, typed_dir)
  verify_serialization(graph, typed_dir)
  let mut total_queries = 0
  for entry in replay_suite_counts() {
    let suite = entry.0
    let count = entry.1
    let smt_path = typed_dir + "/" + suite + ".smt2"
    let expected = Array::make(count, "unsat")
    solve_smt_expect(smt_path, expected)
    total_queries = total_queries + count
  }
  verify_coq_induction(repository, destination + "/coq")
  let report = @host.json_object([
    ("roots", @host.json_int(gen_roots().length())),
    ("production_queries", @host.json_int(total_queries)),
    ("theorems", @host.strings_json(gen_coq_theorems())),
  ])
  @fv_bridge.write_text(
    destination + "/results.json",
    report.stringify(indent=2) + "\n",
  )
  "Replayed " +
  gen_roots().length().to_string() +
  " roots, " +
  total_queries.to_string() +
  " production queries and 4 Coq theorems"
}
