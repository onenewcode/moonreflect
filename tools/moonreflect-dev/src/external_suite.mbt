///|
async fn external_suite(report : Report) -> Unit {
  toolchain_suite(report)
  ensure_generator(report)
  let workspace = @fs.tmpdir(prefix="moonreflect-external ")
  let runtime = workspace + "/runtime"
  generated_workspace(report, runtime)
  // The consumer package must live in the other module, never alongside runtime.
  @fs.remove(runtime + "/consumer", recursive=true, allow_missing=true)
  let consumer = workspace + "/consumer"
  @fs.mkdir(consumer)
  @fs.write_text(
    consumer + "/moon.mod",
    "name = \"example/consumer\"\nversion = \"0.1.0\"\nimport {\n  \"moonreflect/moonreflect@0.1.0\",\n}\n",
  )
  copy_tree(
    fixture_root(report.root) + "/m4-generator/consumer",
    consumer + "/consumer",
    templates=true,
  )
  ignore(
    report.run(
      "workspace-init",
      ["moon", "work", "init", "runtime", "consumer"],
      cwd=workspace,
    ),
  )
  ignore(report.run("workspace-sync", ["moon", "work", "sync"], cwd=workspace))
  ignore(
    report.run(
      "format-consumer",
      ["moon", "fmt", "consumer/consumer"],
      cwd=workspace,
    ),
  )
  generated_matrix(
    report,
    workspace,
    "consumer/consumer",
    path="consumer/consumer",
  )
  @fs.remove(workspace, recursive=true)
}
