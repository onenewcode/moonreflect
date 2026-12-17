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
async fn runtime_suite(report : @evidence.Report) -> Unit {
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
  }
}
