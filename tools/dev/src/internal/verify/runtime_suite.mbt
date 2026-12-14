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
async fn check_interfaces(
  report : @evidence.Report,
  directory : String,
  packages : Array[String],
  suffix~ : String = "",
) -> Bool {
  ignore(
    report.run(
      "format" + suffix,
      ["moon", "fmt", "--check"] + packages,
      cwd=directory,
    ),
  )
  let before : Map[String, String] = Map([])
  for package_path in packages {
    let path = directory + "/" + package_path + "/pkg.generated.mbti"
    if @fs.exists(path) {
      before.set(path, @fs.read_text(path))
    }
  }
  ignore(
    report.run(
      "public-api" + suffix,
      ["moon", "info"] +
      packages +
      ["--target", "wasm-gc", "--target", "js", "--target", "native"],
      cwd=directory,
    ),
  )
  if before.length() != packages.length() {
    return false
  }
  for path, contents in before {
    if !@fs.exists(path) || @fs.read_text(path) != contents {
      return false
    }
  }
  true
}

///|
async fn runtime_suite(report : @evidence.Report, suite : String) -> Unit {
  toolchain_suite(report)
  let packages = member_packages(report.root(), "runtime")
  let tests_packages = member_packages(report.root(), "tests")
  let runtime_ok = check_interfaces(
    report,
    runtime_root(report.root()),
    packages,
  )
  let tests_ok = check_interfaces(
    report,
    report.root() + "/tests",
    tests_packages,
    suffix="-tests",
  )
  report.compare(
    "api-baseline",
    runtime_ok && tests_ok,
    "every selected runtime and test interface must exist and match after moon info",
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
      let args = ["moon", verb] +
        packages.map(fn(pkg_path) { "runtime/" + pkg_path }) +
        tests_packages.map(fn(pkg_path) { "tests/" + pkg_path }) +
        ["--target", backend, "--deny-warn"]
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
        let dependencies = ["core", "registry", "access"]
        match @host.get_string(entry, "legacy_group") {
          "m6-w" => dependencies.push("mutation")
          "m6-c" => dependencies.push("callable")
          _ => ()
        }
        isolated_runtime(report.root(), temporary, dependencies)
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
