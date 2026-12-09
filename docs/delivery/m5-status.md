# M5 发布验收状态

状态：**NOT READY**。可执行测试套件全部 PASS，但独立审查、干净目录复现、API/schema/generator 审阅和性能基线仍未完成。本文件不是发布签收；签收模板见 [发布验收清单](../acceptance/02-release-checklist.md)。

## 候选标识

| 项目 | 当前值 |
| --- | --- |
| 源代码提交 | `b2effc5dc29dcadf5d43d5a7224543b06ccced95` |
| 契约 SHA256 | `9c7bdd6d98ce07f6606c973fef42cf5f735500caae475792189bd8923752174c` |
| 工具链 | `moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d` |
| 平台 | `macOS-27.2.1-arm64-arm-64bit-Mach-O` |
| 干净克隆报告 | `_build/evidence/clean-clone/report.json` |
| 干净克隆报告 SHA256 | `e9d2e28087c49fe7ecada4b1e17a0b6f57475a59ffa353d258295a667d3c8507` |
| 克隆内 release 报告 SHA256 | `81e2495f93025a432949b5690ba86c7dcee31ec9497f61f7c67f2cf05d7e302e` |

## 执行

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_release.py

MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_clean_clone.py
```

默认在可执行套件全部通过时 exit 0，即使发布状态为 NOT READY；CI 发布门应使用 `--strict-release`，在 NOT READY 时 exit 1。

当前工作区可能包含其他 agent 的并发未跟踪测试；发布证据以 `verify_clean_clone.py` 从当前提交克隆出的干净模块为准，不把未跟踪文件计入提交状态。

## 套件结果

| 套件 | 状态 | 运行测试 | 场景 |
| --- | --- | --- | --- |
| snapshot | PASS | 606 | 82 |
| schema | PASS | — | 11 |
| generator | PASS | 24 | 32 |

干净克隆的 `clone_clean_before` / `clone_clean_after` 均为 true，克隆 HEAD 与源 HEAD 相同，release exit code 0。

## 支持矩阵

三后端均通过 runtime 与生成消费者的 check、debug test、release test、release build；每后端 21/21 隔离编译负例实测拒绝。

| 后端 | runtime check | runtime debug/release | runtime release build | 生成消费者 debug/release | 生成消费者 release build | 编译负例 |
| --- | --- | --- | --- | --- | --- | --- |
| wasm-gc | PASS | PASS | PASS | PASS | PASS | 21/21 |
| js | PASS | PASS | PASS | PASS | PASS | 21/21 |
| native | PASS | PASS | PASS | PASS | PASS | 21/21 |

## 清单状态

已通过的可执行项：M1 API 基线、RF-META-01/RF-ID-01、RF-REG-01、RF-VAL-01、RF-VIS-01、RF-ERR-01、RF-GEN-01、RF-SAFE-01、RF-BE-01、通用 walker 消费者、干净目录复现、限制与未支持范围文档。

阻断发布状态的事项：

- `RF-AGENT-01` 独立实现审查 NOT RUN。
- API/schema/generator 变更审阅 NOT RUN。
- 性能与资源基线 NOT RUN。

M6 写入/调用未启用，属于 MVP 可选扩展，不阻断首版只读能力；不得把本状态误读为 M6 已实现。
