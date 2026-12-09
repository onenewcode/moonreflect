# M5 发布验收状态

状态：**NOT READY**。可执行测试套件全部 PASS，但独立审查、干净目录复现、API/schema/generator 审阅和性能基线仍未完成。本文件不是发布签收；签收模板见 [发布验收清单](../acceptance/02-release-checklist.md)。

## 候选标识

| 项目 | 当前值 |
| --- | --- |
| 源代码提交 | `01188ad6103502877923053fbc260cdb74000250` |
| 契约 SHA256 | `9c7bdd6d98ce07f6606c973fef42cf5f735500caae475792189bd8923752174c` |
| 工具链 | `moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d` |
| 平台 | `macOS-27.2.1-arm64-arm-64bit-Mach-O` |
| 聚合报告 | `_build/evidence/release/report.json` |
| 聚合报告 SHA256 | `2719df09945466b0c34c77d6ddedddcd67765f7903f97d53891fb57e3d4ad42c` |

## 执行

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_release.py
```

默认在可执行套件全部通过时 exit 0，即使发布状态为 NOT READY；CI 发布门应使用 `--strict-release`，在 NOT READY 时 exit 1。

## 套件结果

| 套件 | 状态 | 运行测试 | 场景 | 报告 SHA256 |
| --- | --- | --- | --- | --- |
| snapshot | PASS | 606 | 82 | `6e18e09450490229ce0d578a905dee7695cc4d31f7142e5c7fad859cd444eba2` |
| schema | PASS | — | 11 | `e0b84db24550ff095a8f3d9df57d362afa49cb6fa588e2efe2ecbac9b2bd2160` |
| generator | PASS | 24 | 32 | `42165d9f2e689590012132ea772b77342dff317646ea0ee9a470de08ea28ccac` |

## 支持矩阵

三后端均通过 runtime 与生成消费者的 check、debug test、release test、release build；每后端 21/21 隔离编译负例实测拒绝。

| 后端 | runtime check | runtime debug/release | runtime release build | 生成消费者 debug/release | 生成消费者 release build | 编译负例 |
| --- | --- | --- | --- | --- | --- | --- |
| wasm-gc | PASS | PASS | PASS | PASS | PASS | 21/21 |
| js | PASS | PASS | PASS | PASS | PASS | 21/21 |
| native | PASS | PASS | PASS | PASS | PASS | 21/21 |

## 清单状态

已通过的可执行项：M1 API 基线、RF-META-01/RF-ID-01、RF-REG-01、RF-VAL-01、RF-VIS-01、RF-ERR-01、RF-GEN-01、RF-SAFE-01、RF-BE-01、通用 walker 消费者、限制与未支持范围文档。

阻断发布状态的事项：

- `RF-AGENT-01` 独立实现审查 NOT RUN。
- 干净目录复现 NOT RUN；当前证据来自本工作区。
- API/schema/generator 变更审阅 NOT RUN。
- 性能与资源基线 NOT RUN。

M6 写入/调用未启用，属于 MVP 可选扩展，不阻断首版只读能力；不得把本状态误读为 M6 已实现。
