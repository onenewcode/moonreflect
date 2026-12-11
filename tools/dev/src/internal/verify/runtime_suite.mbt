///|
async fn toolchain_suite(report : @evidence.Report) -> Unit {
  let moon = report.run("moon-version", ["moon", "version"])
  let moonc = report.run("moonc-version", ["moonc", "-v"])
  report.compare(
    "toolchain-locked",
    moon.output.trim() == "moon 0.1.20261207 (454d7df 2026-12-07)" &&
    moonc.output.trim() == "v1.0.0-rc2+ca74ebe6d (2026-12-04)",
    "must match locked moon and moonc versions",
  )
  for
    item in [
      ("moonrun-version", ["moonrun", "--version"]),
      ("node-version", ["node", "--version"]),
      ("cc-version", @host.compiler_version_command()),
    ] {
    ignore(report.run(item.0, item.1))
  }
}

///|
async fn runtime_suite(report : @evidence.Report, suite : String) -> Unit {
  toolchain_suite(report)
  let runtime_module = runtime_root(report.root())
  ignore(
    report.run(
      "format",
      [
        "moon", "fmt", "--check", "src/core", "src/core/internal/summary", "src/registry",
        "src/access", "src/access/internal/budget",
      ],
      cwd=runtime_module,
    ),
  )
  let source = runtime_source(report.root())
  let before : Map[String, String] = Map([])
  for pkg_name in ["core", "registry", "access"] {
    let path = source + "/" + pkg_name + "/pkg.generated.mbti"
    if @fs.exists(path) {
      before.set(pkg_name, @fs.read_text(path))
    }
  }
  ignore(
    report.run(
      "public-api",
      [
        "moon", "info", "src/core", "src/core/internal/summary", "src/registry",
        "src/access", "src/access/internal/budget",
      ],
      cwd=runtime_module,
    ),
  )
  let mut api_ok = !before.is_empty()
  for pkg_name, contents in before {
    api_ok = api_ok &&
      @fs.read_text(source + "/" + pkg_name + "/pkg.generated.mbti") == contents
  }
  report.compare(
    "api-baseline", api_ok, "all existing public interfaces must match after moon info",
  )
  let tests_module = report.root() + "/tests"
  ignore(
    report.run(
      "format-tests",
      ["moon", "fmt", "--check", "src/conformance", "src/benchmarks"],
      cwd=tests_module,
    ),
  )
  ignore(
    report.run(
      "public-api-tests",
      ["moon", "info", "src/conformance", "src/benchmarks"],
      cwd=tests_module,
    ),
  )
  let entries = negative_entries(report.root(), suite)
  for backend in ["wasm-gc", "js", "native"] {
    for mode in ["check", "test-debug", "test-release", "build-release"] {
      let verb = if mode.has_prefix("test") {
        "test"
      } else if mode == "check" {
        "check"
      } else {
        "build"
      }
      let args = [
        "moon", verb, "runtime/src/core", "runtime/src/registry", "runtime/src/access",
        "tests/src/conformance", "tests/src/benchmarks", "--target", backend, "--deny-warn",
      ]
      if @fs.exists(runtime_module + "/src/access/internal/budget/moon.pkg") {
        args.push("runtime/src/access/internal/budget")
      }
      if @fs.exists(runtime_module + "/src/core/internal/summary/moon.pkg") {
        args.push("runtime/src/core/internal/summary")
      }
      if mode.has_suffix("release") {
        args.push("--release")
      }
      ignore(
        report.run(
          backend + "-" + mode,
          args,
          cwd=report.root(),
          backend~,
          mode~,
          tests=verb == "test",
        ),
      )
    }
    for entry in entries {
      for point in @host.get_array(entry, "points") {
        let temporary = @fs.tmpdir(prefix="moonreflect-negative ")
        isolated_runtime(report.root(), temporary, [
          "core", "registry", "access",
        ])
        for support in @host.get_array(entry, "support") {
          match support {
            String(path) => {
              let names = path.split("/").collect()
              @host.copy_tree(
                report.root() + "/" + path,
                temporary + "/" + names[names.length() - 1].to_owned(),
                templates=true,
              )
            }
            _ => fail("support must be string")
          }
        }
        let consumer = temporary + "/consumer"
        @fs.mkdir(consumer)
        let lines : Array[String] = []
        for item in @host.get_array(entry, "imports") {
          match item {
            String(s) =>
              lines.push("  " + @host.json_string(s).stringify() + ",\n")
            _ => fail("import must be string")
          }
        }
        @fs.write_text(
          consumer + "/moon.pkg",
          "import {\n" + lines.join("") + "}\n",
        )
        let id = negative_id(backend, entry, point)
        let control = @host.get_string(point, "positive_control")
        @fs.write_text(
          consumer + "/control.mbt",
          @fs.read_text(report.root() + "/" + control),
        )
        ignore(
          report.run(
            id + "-control",
            ["moon", "check", "consumer", "--target", backend],
            cwd=temporary,
            backend~,
            mode="compile-control",
          ),
        )
        @fs.remove(consumer + "/control.mbt")
        @fs.write_text(
          consumer + "/negative.mbt",
          @fs.read_text(report.root() + "/" + @host.get_string(point, "source")),
        )
        ignore(
          report.run(
            id,
            ["moon", "check", "consumer", "--target", backend],
            cwd=temporary,
            backend~,
            mode="compile-fail",
            expected=1,
            diagnostic=@host.get_string(point, "diagnostic"),
          ),
        )
        @fs.remove(temporary, recursive=true)
      }
    }
  }
}
