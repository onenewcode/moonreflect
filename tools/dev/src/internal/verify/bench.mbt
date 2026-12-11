///|
fn benchmark_samples(output : String) -> Array[@json.Json] {
  let result : Array[@json.Json] = []
  let mut pending = ""
  let mut timing = false
  for view in output.split("\n") {
    let line = view.to_owned()
    if line.contains("bench ") &&
      line.contains("(\"") &&
      line.contains("\") ok") {
      let parts = line.split("\"").collect()
      if parts.length() >= 3 {
        pending = parts[1].to_owned()
        timing = false
      }
    } else if pending != "" && line.contains("time (mean") {
      timing = true
    } else if timing {
      let trimmed = line.trim()
      let parts = trimmed
        .to_owned()
        .split(" ")
        .filter(fn(s) { s != "" })
        .collect()
      if parts.length() >= 4 &&
        parts[2] == "±" &&
        (
          parts[1] == "ns" ||
          parts[1] == "µs" ||
          parts[1] == "ms" ||
          parts[1] == "s"
        ) {
        result.push(
          @host.json_object([
            ("name", @host.json_string(pending)),
            ("mean", @host.json_string(parts[0].to_owned())),
            ("unit", @host.json_string(parts[1].to_owned())),
            ("raw", @host.json_string(trimmed.to_owned())),
          ]),
        )
        pending = ""
        timing = false
      }
    }
  }
  result
}

///|
async fn bench_suite(report : @evidence.Report) -> Unit {
  toolchain_suite(report)
  ensure_generator(report)
  let module_root = report.root() + "/tests"
  for backend in ["wasm-gc", "js", "native"] {
    let output = report.run(
      "bench-" + backend,
      [
        "moon", "bench", "src/benchmarks", "--target", backend, "--release", "--deny-warn",
      ],
      cwd=module_root,
      backend~,
      mode="benchmark",
      tests=true,
    )
    let (total, counts_ok) = @host.test_counts(output.output)
    let samples = benchmark_samples(output.output)
    report.compare(
      backend + "-benchmark-samples",
      counts_ok && samples.length() == total,
      @json.Json::array(samples).stringify(indent=2),
    )
  }
  let temporary = @fs.tmpdir(prefix="moonreflect-timing ")
  let fixtures = fixture_root(report.root())
  for mode in ["validate-minimal", "generate-minimal"] {
    let samples : Array[@json.Json] = []
    for iteration = 0; iteration < 5; iteration = iteration + 1 {
      let arguments = ["--schema", fixtures + "/schema/minimal.json"]
      if mode == "validate-minimal" {
        arguments.push("--validate")
      } else {
        arguments.append(["--out", temporary + "/generated"])
      }
      let start = @env.now()
      let result = report.run(
        "tool-" + mode + "-" + iteration.to_string(),
        generator_command(report, arguments),
        mode="tool-timing",
      )
      let elapsed = @env.now() - start
      samples.push(@json.Json::number(elapsed.to_double() / 1000.0))
      if result.code != 0 {
        break
      }
    }
    report.compare(
      "tool-timing-" + mode,
      samples.length() == 5,
      @host.json_object([
        ("runs", @host.json_int(samples.length())),
        ("samples_s", @json.Json::array(samples)),
      ]).stringify(),
    )
  }
  @fs.remove(temporary, recursive=true)
}
