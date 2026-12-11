# M4 生成器 QA 交接

任务：M4 代码生成检查点。需求：RF-GEN-01、RF-BE-01、RF-ERR-01、RF-AGENT-01，并回归生成包对 access snapshot/registry 的集成。

实际验证命令：

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_generator.py
```

整体 exit 0。工具链匹配 `moon 0.1.20261207 (454d7df 2026-12-07)` 与 `moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`，`toolchain_status` PASS。最终 clean-clone 报告 `_build/evidence/clean-clone/report.json`，SHA256 `9513e07a22c7a5e13812af8f038fed907862b6e8623ddec6f19b900750647164`。

| 项目 | 结果 |
| --- | --- |
| Python 单元测试 | 26/26 PASS |
| 生成包 | minimal、enum、generic-enum、recursive 共 4 套 |
| `moon fmt --check` | 4 套生成包 PASS |
| 生成包 check | wasm-gc/js/native 各 PASS |
| consumer debug test | 三后端各 4/4 |
| consumer release test | 三后端各 4/4 |
| release build | 三后端各 PASS |
| 运行测试实例 | 24 |
| `--check` 漂移 | 内容变化/缺文件/额外 `*.generated.mbt` 均 exit 1 |
| 事务重生成 | 保留用户文件、清理 stale 生成文件 |
| 确定性 | enum 两次生成逐字节一致 |
| 验收场景 | 32/32 PASS |

生成文件为 `moon.pkg`、`types.generated.mbt`、`reflect.generated.mbt`、`moonreflect-manifest.json`。`--out` 先经临时包 `moon fmt` 再逐文件原子替换，manifest 最后写入；`--check` 不写文件。

关键源摘要：

| 文件 | SHA256 |
| --- | --- |
| `tools/moonreflect-gen/schema_model.py` | `810adf0d3e30d02f93c670b8905ad2c513168496ac81bfaa95900631ac39ebbe` |
| `tools/moonreflect-gen/codegen.py` | `0947e1ea5e1e7cfa7ae9a79229d92c27a75a86cf0e0b48d1658b1c9ac14193ec` |
| `tools/moonreflect-gen/tests/test_codegen.py` | `926347f2aed25000f1d6618c8e81e66d9407a6e8ca1f92fdc951d0ad38b90aac` |
| `tools/moonreflect-gen/tests/test_schema_model.py` | `d0de7a0644520e6694334312d92030a511e90f0d49469f52d0faec845a489662` |
| `tools/moonreflect-gen/main.py` | `38a174501f1ff352f3830e4f0ea506039524a70da830792109019961f3b25e97` |
| `scripts/verify_generator.py` | `cd7a75a00be565be4276beb9a61513c31036f6825ed2834de56233f3f6b92dd5` |

自引用说明：本文件在报告生成后写入了最终报告哈希，因此报告 `source_sha256` 中的 `spec/fixtures/m4-generator/handoff.md` 对应上一版本；其余源摘要与当前工具/fixture 一致。

NOT RUN：进程崩溃/断电一致性、完整跨版本历史迁移与更多故障注入、真正独立发布模块、输入/实例/声明精确边界压力、独立实现 review、完整 M4/M5 与发布验收。
