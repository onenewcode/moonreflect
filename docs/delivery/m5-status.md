# M5 发布验收状态

状态：**NOT READY**。可执行测试套件、干净目录复现和性能基线均已 PASS，但独立审查与 API/schema/generator 审阅仍未完成。本文件不是发布签收；签收模板见 [发布验收清单](../acceptance/02-release-checklist.md)。

## 候选标识

| 项目 | 当前值 |
| --- | --- |
| 代码/证据提交 | `4237785ecee663f139076086a4d45c84749fd73a`（实现与 clean-clone）；`406f798`（证据状态文档） |
| 契约 SHA256 | `9c7bdd6d98ce07f6606c973fef42cf5f735500caae475792189bd8923752174c` |
| 工具链 | `moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d` |
| 平台 | `macOS-27.2.1-arm64-arm-64bit-Mach-O` |
| 干净克隆报告 | `_build/evidence/clean-clone/report.json` |
| 干净克隆报告 SHA256 | `171ae229b9bc5b5690066560f75a4de0db863168ebd2d658e0760dad56a9c6ef` |
| 克隆内 bench 报告 SHA256 | `b03f59f12d9a743b0ba4c41e05897f2aebf34bee27e743e97945d332be8e20b9` |
| 克隆内外部模块报告 SHA256 | `9692cc374a158e9af466b13d38d423b565b746c9e2c04a7a7f986c9321b74c76` |
| 主工作区 bench 明细 SHA256 | `3089bb23a2a769e1f41873993e62dca569e2f632c72b216b6333d672b0b020a8` |

## 执行

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_release.py

MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_clean_clone.py

MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_bench.py
```

默认在可执行套件全部通过时 exit 0，即使发布状态为 NOT READY；CI 发布门应使用 `--strict-release`，在 NOT READY 时 exit 1。

当前工作区可能包含其他 agent 的并发未跟踪测试；发布证据以 `verify_clean_clone.py` 从当前提交克隆出的干净模块为准，不把未跟踪文件计入提交状态。

## 套件结果

| 套件 | 状态 | 运行测试 | 场景 |
| --- | --- | --- | --- |
| snapshot | PASS | 612 | 82 |
| schema | PASS | — | 11 |
| generator | PASS | 24 | 32 |
| bench（每后端） | PASS | 6 | — |

干净克隆的 `clone_clean_before` / `clone_clean_after` 均为 true，克隆 HEAD 与源 HEAD 相同，release exit code 0。

Python 生成器单元测试当前为 26 个，覆盖解析、边界、事务、Unicode/跨版本标识符冲突与生成器所有权清理。

外部 consumer 证据来自独立 MoonBit 模块 `example/consumer@0.1.0`，通过 workspace 声明 `moonreflect/moonreflect@0.1.0` 依赖并 import 四套生成包；wasm-gc/js/native 的 debug/release 各 4/4 测试通过，release build 通过。

## 性能基线

仅记录基线，不设发布阈值，也不做跨语言比较。`moon bench --target <backend> --release` 每后端 6 个基准；数值为本机一次运行的均值，用于后续回归对比，不构成性能承诺。

| 基准 | wasm-gc | js | native |
| --- | --- | --- | --- |
| registry build/freeze 32 descriptors | 88.47 µs | 126.13 µs | 94.75 µs |
| registry lookup | 65.15 ns | 80.45 ns | 64.32 ns |
| snapshot record + 64-element array | 10.76 µs | 14.28 µs | 25.12 µs |
| snapshot field query | 7.94 ns | 5.35 ns | 12.99 ns |
| walker over record snapshot | 1.60 µs | 2.22 µs | 5.58 µs |
| deep snapshot budget rejection | 10.57 µs | 27.39 µs | 23.63 µs |

Python 开发工具：schema validate 中位数约 37.9 ms；minimal schema 生成（含 `moon fmt`）中位数约 57.1 ms。机器、工具链和采样方法记录在 `_build/evidence/bench/report.json`。

## 支持矩阵

三后端均通过 runtime 与生成消费者的 check、debug test、release test、release build；每后端 21/21 隔离编译负例实测拒绝。

| 后端 | runtime check | runtime debug/release | runtime release build | 生成消费者 debug/release | 生成消费者 release build | 编译负例 |
| --- | --- | --- | --- | --- | --- | --- |
| wasm-gc | PASS | PASS | PASS | PASS | PASS | 21/21 |
| js | PASS | PASS | PASS | PASS | PASS | 21/21 |
| native | PASS | PASS | PASS | PASS | PASS | 21/21 |

## 清单状态

已通过的可执行项：M1 API 基线、RF-META-01/RF-ID-01、RF-REG-01、RF-VAL-01、RF-VIS-01、RF-ERR-01、RF-GEN-01、RF-SAFE-01、RF-BE-01、通用 walker 消费者、外部 consumer 模块、干净目录复现、性能基线、限制与未支持范围文档。

阻断发布状态的事项：

- API/schema/generator 变更审阅 NOT RUN。

该门首轮由独立 agent 审阅并于 `944ece9` 给出 REJECT；实现方在 `4237785` 修复源路径诊断、输出文件 symlink、发布门 review evidence、Python 3.11+ 说明与过期文档，随后 clean-clone PASS。新的独立复审 agent 未产出可签收结论并被关闭，因此不得把该门写成 PASS。

独立实现复审已由独立 review agent 在 `63cb421` 上执行，结论 `APPROVE WITH FOLLOW-UPS`，首轮 REJECT 的 P1/P2 均已清除，详见 [审查记录](m1-review.md)。该结论清除“独立实现审查”阻断，但不替代 API/schema/generator 跨角色审阅。

M6 写入/调用未启用，属于 MVP 可选扩展，不阻断首版只读能力；不得把本状态误读为 M6 已实现。
