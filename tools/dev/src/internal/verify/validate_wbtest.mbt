///|
async test "validate_prove fails on failed, empty, missing, or unconfigured proofs" {
  let cases = [
    "failed", "failed-report", "missing", "zero", "no-targets", "missing-prelude",
  ]
  for case_name in cases {
    let dir = "/tmp/moonreflect-validate-prove-" +
      case_name +
      "-" +
      @async.now().to_string()
    @fs.mkdir(dir + "/bin", recursive=true, allow_existing=true)
    @fs.write_binary(dir + "/bin/moon", b"")
    if case_name != "missing-prelude" {
      @fs.mkdir(
        dir + "/lib/prelude_proof_machine_int",
        recursive=true,
        allow_existing=true,
      )
      @fs.write_binary(
        dir + "/lib/prelude_proof_machine_int/moonbit_builtin_prelude.mlw",
        b"",
      )
    }
    for member_name in ["runtime", "tools/gen"] {
      @fs.mkdir(
        dir + "/" + member_name + "/src/local",
        recursive=true,
        allow_existing=true,
      )
      @fs.write_binary(
        dir + "/" + member_name + "/src/local/moon.pkg",
        if case_name == "no-targets" {
          b""
        } else {
          b"proof_enabled = true\n"
        },
      )
    }
    let evidence = dir + "/evidence"
    @fs.mkdir(evidence, recursive=true, allow_existing=true)
    let moon = dir + "/bin/moon"
    let ctx = make_validate_context(
      dir,
      evidence,
      "prove",
      runner=async fn(argv, _cwd, _env_set, _env_unset) {
        if case_name == "zero" || case_name == "failed-report" {
          let mut target = ""
          for i = 0; i < argv.length() - 1; i = i + 1 {
            if argv[i] == "--target-dir" {
              target = argv[i + 1]
            }
          }
          @fs.mkdir(target, recursive=true, allow_existing=true)
          let report = @host.json_object([
            (
              "result",
              @host.json_string(
                if case_name == "zero" {
                  "success"
                } else {
                  "failure"
                },
              ),
            ),
            (
              "summary",
              @host.json_object([
                ("valid", @host.json_int(0)),
                (
                  "invalid",
                  @host.json_int(
                    if case_name == "failed-report" {
                      1
                    } else {
                      0
                    },
                  ),
                ),
                ("timeout", @host.json_int(0)),
                ("oom", @host.json_int(0)),
                ("step_limit", @host.json_int(0)),
                ("unknown", @host.json_int(0)),
                ("failure", @host.json_int(0)),
              ]),
            ),
          ])
          @fs.write_binary(
            target + "/local.proof.json",
            @utf8.encode(report.stringify()),
          )
        }
        {
          code: if case_name == "failed" {
            255
          } else {
            0
          },
          stdout: b"",
          stderr: b"",
        }
      },
      which_moon=fn() { Some(moon) },
    )
    let failed = try {
      validate_prove(ctx)
      false
    } catch {
      _ => true
    }
    @fs.remove(dir, recursive=true) catch {
      _ => ()
    }
    assert_true(failed)
  }
}

///|
async test "validate_forward rejects CLI protocol errors even when both processes agree" {
  let cases = [
    "valid", "error-channel", "error-category", "success-channel", "success-keyword",
    "success-stderr", "ir-noise", "drift-channel", "wrong-exit",
  ]
  let choose : Bytes = b"choose exactly one of --validate, --emit-ir or --out; --check requires --out\n"
  for case_name in cases {
    let dir = "/tmp/moonreflect-validate-forward-" +
      case_name +
      "-" +
      @async.now().to_string()
    @fs.mkdir(
      dir + "/tests/fixtures/schema",
      recursive=true,
      allow_existing=true,
    )
    @fs.write_binary(dir + "/tests/fixtures/schema/minimal.json", b"{}")
    let artifact = dir + "/artifact"
    @fs.write_binary(artifact, b"fake artifact")
    let ctx = make_validate_context(
      dir,
      dir,
      "forward",
      build_override=Some(fn(_m, _id) { artifact }),
      runner=async fn(argv, cwd, _env_set, _env_unset) {
        let mut args = argv[1:].to_owned()
        if !args.is_empty() && args[0] == "gen" {
          args = args[1:].to_owned()
        }
        let mut stdout : Bytes = b""
        let mut stderr : Bytes = b""
        let mut expected : Int32 = 0
        if args.is_empty() {
          stderr = b"at least one --schema is required\n"
          expected = 2
        } else if args == ["--schema"] {
          stderr = b"missing --schema value\n"
          expected = 2
        } else if args == ["--wat"] {
          stderr = b"unknown argument --wat\n"
          expected = 2
        } else if args == ["--out"] {
          stderr = b"missing --out value\n"
          expected = 2
        } else if args == ["--emit-ir"] {
          stderr = b"missing --emit-ir value\n"
          expected = 2
        } else if args.contains("missing.json") {
          stderr = b"InvalidSchema in missing.json at : cannot stat schema input\n"
          expected = 2
        } else if args == ["--schema", "schema input.json"] ||
          (
            args.contains("--validate") &&
            (
              args.contains("--out") ||
              args.contains("--emit-ir") ||
              args.contains("--check")
            )
          ) {
          stderr = choose
          expected = 2
        } else if args.contains("blocked") {
          stderr = b"cannot write output: InvalidSchema at output: refusing to overwrite unowned file: types.generated.mbt\n"
          expected = 2
        } else if args.contains("--validate") {
          stdout = b"schema: PASS declarations=2 roots=2 instances=2\n"
          expected = 0
        } else if args.contains("--out") {
          let out = cwd + "/out"
          if args.contains("--check") {
            let content = @utf8.decode_lossy(
              @fs.read_binary(out + "/types.generated.mbt")[:],
            )
            if content == "drift" {
              stderr = b"drift: types.generated.mbt\n"
              expected = 1
            } else {
              stdout = b"check: PASS\n"
              expected = 0
            }
          } else {
            @fs.mkdir(out, recursive=true, allow_existing=true)
            @fs.write_binary(out + "/types.generated.mbt", b"generated")
            stdout = b"generate: PASS\n"
            expected = 0
          }
        }
        let mut code = expected
        if case_name == "error-channel" && !stderr.is_empty() {
          let tmp = stderr
          stdout = tmp
          stderr = b""
        } else if case_name == "error-category" && !stderr.is_empty() {
          stderr = b"wrong error\n"
        } else if case_name == "success-channel" && !stdout.is_empty() {
          let tmp = stdout
          stdout = b""
          stderr = tmp
        } else if case_name == "success-keyword" && !stdout.is_empty() {
          stdout = b"PASS\n"
        } else if case_name == "success-stderr" && !stdout.is_empty() {
          stderr = b"unexpected warning\n"
        } else if case_name == "ir-noise" &&
          args.contains("--emit-ir") &&
          expected == 0 {
          stdout = b"IR: PASS\n"
        } else if case_name == "drift-channel" && expected == 1 {
          let tmp = stderr
          stdout = tmp
          stderr = b""
        } else if case_name == "wrong-exit" {
          code = 0
        }
        { code, stdout, stderr, }
      },
    )
    let err_msg : String? = try {
      validate_forward(ctx)
      None
    } catch {
      e => Some(e.to_string())
    }
    @fs.remove(dir, recursive=true) catch {
      _ => ()
    }
    if case_name == "valid" {
      assert_true(err_msg is None)
    } else {
      match err_msg {
        Some(msg) =>
          assert_true(
            msg.contains("CLI protocol") || msg.contains("Command exited with"),
          )
        None => fail("expected failure for case " + case_name)
      }
    }
  }
}

///|
async test "run_cmd requires executed moon tests and rejects malformed summaries" {
  let cases : Array[(String, String, Bool, Int32)] = [
    ("valid", "Total tests: 1, passed: 1, failed: 0.\n", true, 1),
    (
      "multiple", "Total tests: 0, passed: 0, failed: 0.\nTotal tests: 2, passed: 2, failed: 0.\n",
      true, 2,
    ),
    ("missing", "successful process without test execution\n", false, 0),
    ("zero", "Total tests: 0, passed: 0, failed: 0.\n", false, 0),
    ("inconsistent", "Total tests: 2, passed: 1, failed: 0.\n", false, 0),
    ("failed", "Total tests: 2, passed: 1, failed: 1.\n", false, 0),
    ("malformed", "Total tests: one, passed: 1, failed: 0.\n", false, 0),
    (
      "partly-malformed", "Total tests: 1, passed: 1, failed: 0.\nTotal tests: unknown\n",
      false, 0,
    ),
    ("silent-check", "", true, 0),
    ("other-tool", "", true, 0),
  ]
  for c in cases {
    let (case_name, output, accepted, expected_tests) = c
    let dir = "/tmp/moonreflect-validate-summary-" +
      case_name +
      "-" +
      @async.now().to_string()
    @fs.mkdir(dir, recursive=true, allow_existing=true)
    let tool = if case_name == "other-tool" {
      dir + "/runner"
    } else {
      dir + "/moon"
    }
    let subcmd = if case_name == "silent-check" { "check" } else { "test" }
    let argv = [tool, "-C", dir, subcmd, "src", "--target", "native"]
    let ctx = make_validate_context(dir, dir, "summary-test", runner=fn(
      _argv,
      _cwd,
      _env_set,
      _env_unset,
    ) {
      { code: 0, stdout: @utf8.encode(output), stderr: b"", }
    })
    let err_msg : String? = try {
      ignore(run_cmd(ctx, argv, cwd=dir))
      None
    } catch {
      e => Some(e.to_string())
    }
    @fs.remove(dir, recursive=true) catch {
      _ => ()
    }
    if accepted {
      assert_true(err_msg is None)
      let row = ctx.records[ctx.records.length() - 1]
      assert_eq(@host.get_int(row, "tests"), Some(expected_tests))
    } else {
      match err_msg {
        Some(msg) =>
          assert_true(msg.contains("Invalid test execution evidence"))
        None => fail("expected failure for summary case " + case_name)
      }
    }
  }
}
