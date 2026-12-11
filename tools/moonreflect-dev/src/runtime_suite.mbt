///|
async fn toolchain_suite(report : Report) -> Unit {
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
      ("cc-version", compiler_version_command()),
    ] {
    ignore(report.run(item.0, item.1))
  }
}

///|
async fn runtime_suite(report : Report, suite : String) -> Unit {
  toolchain_suite(report)
  let runtime_module = runtime_root(report.root)
  ignore(
    report.run(
      "format",
      [
        "moon", "fmt", "--check", "src/core", "src/registry", "src/access", "src/conformance",
        "src/benchmarks",
      ],
      cwd=runtime_module,
    ),
  )
  let source = runtime_source(report.root)
  let before : Map[String, String] = Map([])
  for pkg_name in ["core", "registry", "access", "conformance", "benchmarks"] {
    let path = source + "/" + pkg_name + "/pkg.generated.mbti"
    if @fs.exists(path) {
      before.set(pkg_name, @fs.read_text(path))
    }
  }
  ignore(
    report.run(
      "public-api",
      [
        "moon", "info", "src/core", "src/registry", "src/access", "src/conformance",
        "src/benchmarks",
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
  let folders = [
    "m1-identity", "m2-metadata", "m2-registry", "m3-value", "m3-value-composite",
    "m3-snapshot",
  ]
  let limit = match suite {
    "identity" => 1
    "metadata" => 2
    "registry" => 3
    "value" => 4
    "value-composite" => 5
    _ => 6
  }
  let packages = if limit <= 2 {
    ["core"]
  } else if limit <= 5 {
    ["core", "registry"]
  } else {
    ["core", "registry", "access"]
  }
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
        "moon", verb, "src/core", "src/registry", "src/access", "src/conformance",
        "src/benchmarks", "--target", backend, "--deny-warn",
      ]
      if mode.has_suffix("release") {
        args.push("--release")
      }
      ignore(
        report.run(
          backend + "-" + mode,
          args,
          cwd=runtime_module,
          backend~,
          mode~,
          tests=verb == "test",
        ),
      )
    }
    for index = 0; index < limit; index = index + 1 {
      let folder = folders[index]
      let fixture = fixture_root(report.root) + "/" + folder
      let entries = match
        @json.parse(@fs.read_text(fixture + "/compile-fail.json")) {
        Array(items) => items
        _ => fail("compile-fail manifest must be array")
      }
      for entry in entries {
        let id = get_string(entry, "id")
        let temporary = @fs.tmpdir(prefix="moonreflect-negative ")
        isolated_runtime(report.root, temporary, packages)
        for support in get_array(entry, "support") {
          match support {
            String(path) => {
              let names = path.split("/").collect()
              copy_tree(
                report.root + "/" + path,
                temporary + "/" + names[names.length() - 1].to_owned(),
                templates=true,
              )
            }
            _ => fail("support must be string")
          }
        }
        let consumer = temporary + "/consumer"
        @fs.mkdir(consumer)
        let imports = get_array(entry, "imports")
        let lines : Array[String] = []
        if imports.is_empty() {
          lines.push("  \"moonreflect/moonreflect/core\",\n")
        } else {
          for item in imports {
            match item {
              String(s) => lines.push("  " + json_string(s).stringify() + ",\n")
              _ => fail("import must be string")
            }
          }
        }
        @fs.write_text(
          consumer + "/moon.pkg",
          "import {\n" + lines.join("") + "}\n",
        )
        // First establish that every import/support dependency actually resolves.
        @fs.write_text(
          consumer + "/control.mbt",
          "fn positive_control() -> Int { 1 }\n",
        )
        ignore(
          report.run(
            backend + "-" + folder + "-" + id + "-control",
            ["moon", "check", "consumer", "--target", backend],
            cwd=temporary,
            backend~,
            mode="compile-control",
          ),
        )
        @fs.remove(consumer + "/control.mbt")
        let path = get_string(entry, "source")
        @fs.write_text(
          consumer + "/negative.mbt",
          @fs.read_text(report.root + "/" + path),
        )
        ignore(
          report.run(
            backend + "-" + folder + "-" + id,
            ["moon", "check", "consumer", "--target", backend],
            cwd=temporary,
            backend~,
            mode="compile-fail",
            expected=1,
            diagnostic=get_string(entry, "diagnostic"),
          ),
        )
        @fs.remove(temporary, recursive=true)
      }
    }
  }
}
