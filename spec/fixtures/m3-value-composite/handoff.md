# M1-VAL-COMPOSITE QA 交接

任务：M1-VAL-COMPOSITE。本轮为独立复审（APPROVE WITH FOLLOW-UPS）后的 QA follow-up 补齐与重跑验收。需求：RF-VAL-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01、RF-AGENT-01，并回归先前已测子集。输入契约：`spec/contract.md`“复合 Value 受控构造与查询”，含 TypeRef 不匹配返回 `TypeMismatch`、然后逐 child 检查 depth/node 预算的审定勘误。契约 SHA256（本次运行报告 `contract_revision`）：`c379e2dbfb2045a8a583fddd9e925d329882aa003905bab0621ef7d8aeafd530`。

QA 写入范围：`conformance/value_composite_test.mbt`、本目录及 `scripts/verify_value_composite.py`。runtime 由独立负责人实现；QA 未修改 runtime、契约、旧 fixture 或旧预期，未删除或弱化任何既有断言。实现/API 在验收前冻结；未提交 Git，未执行 checkout/stash/reset。

实际验证命令：

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_value_composite.py
```

整体 exit 0。运行时间（报告 `started_utc`／`finished_utc`）：2026-12-09T05:31:55.500288+00:00 至 2026-12-09T05:32:34.513757+00:00。源码基线 `source_revision`：`41f9f3c4a1c085c65356820af75bfe6fe202f2b5`。平台：`macOS-27.2.1-arm64-arm-64bit-Mach-O`。

工具链实际匹配 `moon 0.1.20261207 (454d7df 2026-12-07)`、`moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`，`toolchain_status` 为 PASS。Node 版本取 `_build/evidence/value-composite/node-version.log`：`v24.14.1`；本机 `cc` 版本记录于同目录 `cc-version.log`。标准库 module/interface SHA256（报告 `standard_library`）分别为 `530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd` / `2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc`。

| 后端 | check | debug test | release test | release build | 隔离编译负例 |
| --- | --- | --- | --- | --- | --- |
| wasm-gc | exit 0 | exit 0，87/87 | exit 0，87/87 | exit 0 | 17/17，全部实测 exit 1 |
| js | exit 0 | exit 0，87/87 | exit 0，87/87 | exit 0 | 17/17，全部实测 exit 1 |
| native | exit 0 | exit 0，87/87 | exit 0，87/87 | exit 0 | 17/17，全部实测 exit 1 |

共 522 个实际运行测试实例（每后端测试数 87 × 3 后端 × debug/release），与报告 `executed_tests` = 522 一致。`conformance/value_composite_test.mbt` 现有 12 个测试；每轮 87 项还包括既有 identity、metadata、registry inspector、scalar Value 和 core white-box 回归。

隔离编译负例共 51 次实测拒绝（17 条 × 3 后端），全部匹配预期诊断：既有 10 项（身份 2、metadata 4、registry 3、标量 Value opaque 1）+ 本批新增 7 项（复合 Value 专用 opaque 负例）。`moon fmt --check`、`moon info` 及 API baseline 检查均 exit 0，`api_baseline_status` 为 PASS，公共接口无未审差异。报告共 70 条命令记录（`len(results)` = 70），全部 PASS；运行脚本本身 exit 0。

本批新增的 7 条复合 Value opaque 负例（`spec/fixtures/m3-value-composite/compile-fail.json`，均先在锁定工具链实际执行 `moon check` 观察诊断后写入正则，三后端一致，实测退出码均为 1）：

| id | 负例意图 | 锁定工具链实际诊断 |
| --- | --- | --- |
| `opaque-composite-payload` | 外部包读取真实复合 `Value` 的私有 `payload` | `[4028]` `This expression has type @moonreflect/moonreflect/core.Value, which is a abstract type and not a struct.` |
| `opaque-composite-counters` | 外部包读取私有 `node_count_value`／`depth_value` | 两条 `[4028]`，分别指向 `node_count_value` 与 `depth_value`，均为 abstract type and not a struct |
| `opaque-composite-struct-literal` | 外部包用结构体字面量伪造 `Value` 节点 | `[4033]` `There is no record definition with the fields: type_ref_value, payload, node_count_value, depth_value.` + `[4028]` abstract type + `[4024]` `The type/trait @core.ValuePayload is not found.` |
| `opaque-composite-payload-match` | 外部包对私有 `payload` 做模式匹配 | `[4028]` abstract type and not a struct + `[4024]` `The type/trait @core.ValuePayload is not found.` |
| `opaque-payload-type` | 外部包引用/构造私有 `ValuePayload` | `[4032]` `The type @core.ValuePayload is undefined.` + `[4024]` `The type/trait @core.ValuePayload is not found.` |
| `opaque-enum-value-payload` | 外部包引用/构造私有 `EnumValuePayload` | `[4032]` `The type @core.EnumValuePayload is undefined.` + `[4024]` `The type/trait @core.EnumValuePayload is not found.` |
| `opaque-scalar-payload` | 外部包引用/构造私有 `ScalarPayload` | `[4032]` `The type @core.ScalarPayload is undefined.` + `[4024]` `The type/trait @core.ScalarPayload is not found.` |

如实说明：私有 payload enum 在外部包**根本不可见**，锁定工具链不会给出“私有类型不可访问”诊断，而是报 `[4032]` 类型未定义 + `[4024]` 类型/特征未找到；本表按实际诊断记录，未伪造为可见性诊断。

新增消费者断言覆盖（不改动既有测试）：`test "RF-VAL-01 empty struct and empty array keep single root node and zero depth"` —— 零字段 struct `TypeDesc::structure(ref, 0, [])` + `Value::structure(desc, [])` 成功，`node_count()==1`、`depth()==0`、`kind()==Struct`、`fields()` 返回空数组（另加 `get_field(1)` 为 `UnknownField` 且路径 `[Field(1)]`）；空 Array `Value::array(<Array[Int] 的 TypeRef>, [])` 成功，`node_count()==1`、`depth()==0`、`kind()==Array`、`items()` 返回空数组、`get_index(0)` 返回 `IndexOutOfBounds` 且路径 `[Index(0)]`；并在该测试内复核 `Value::none` 的 `node_count()==1`、`depth()==0`（既有容器测试已含同等断言）。空 named payload 正例保持不变。

既有覆盖保持：struct、enum unit/tuple/named、空公开 enum、unit 与空 named 区别、Array/Option/Result 与完整泛型 TypeRef；factory 形状、顺序、ID 和值类型拒绝；错误优先级、错误码及结构路径；字段/索引/case 查询和不适用 kind 错误；输入与查询返回数组的嵌套隔离；共享 Value 的逻辑节点重复计数；depth 64/65、node 100000/超限、collection 10000/10001 和递归二叉共享树提前超限。本交接仅记录最终通过的一次验收；在此之前执行过一次中间矩阵（同样 exit 0、87×6 测试、522 实例、70 条命令），该次运行早于本目录 README 的事实同步，因此其报告与本交接记录的 README 摘要有差异，现已被本次最终运行完全覆盖。

机器证据和日志：`_build/evidence/value-composite/report.json`。最终报告 SHA256（对最终 report.json 实际计算）：`096d6cecfbb520b81497ac7e34395d71b3d3aa0e418a6740dc00c3088424608f`。报告含 61 个被测源文件摘要；关键文件摘要在执行后复核与当前源码一致。

关键被测文件摘要（`shasum -a 256` 实际计算，均为 64 位十六进制）：

| 文件 | SHA256 |
| --- | --- |
| `core/value.mbt` | `76f6faa700ed67ff94f873a22c2efea91cea436466881886a0161a0b0f44d6aa` |
| `core/value_composite.mbt` | `9ef0484b89b52faa533c6fd985abfcf09b0f844d64495c081b1027799540dd8e` |
| `core/value_composite_wbtest.mbt` | `0e82bc3372ccdea1b638675fafe54b63084d026991d4f99187ba2c2209bad21e` |
| `core/pkg.generated.mbti` | `4516e8c313d07aaf024094454b8ff1d1b6ffe3aecf3d06b2dfa1fd435a46d224` |
| `conformance/value_composite_test.mbt` | `53696863dbab4bc99beb23028fb46eb381e52ada0dd70d2afa0c9877b3d18458` |
| `scripts/verify_value_composite.py` | `99d608ada450332f404f7ee8da623e34a4ac7540d2952890d116c5f26874ac50` |

自引用说明：本交接文档在最终报告生成**之后**写入，因此报告 `source_sha256` 中 `spec/fixtures/m3-value-composite/handoff.md` 一项对应的是本次编辑前的内容（`b00fbaf3acc51196aff755cf77bc7c683e2b22995a0e89050db38690a58a4ae5`），不包含本最终版本；其余 60 项与当前源码一致。该自引用关系按“执行后复核”表述处理，不声称报告生成时已包含最终 handoff。

与上一版 handoff 的差异：

- 契约 SHA256 由 `d91e4a8aaa83e125078ad77cb5259fa8fe111220c9404962cd46edbb8472340c` 变为 `c379e2dbfb2045a8a583fddd9e925d329882aa003905bab0621ef7d8aeafd530`（`spec/contract.md` 由其他负责人更新，QA 未改动）。
- Node 版本由 `v24.20.0` 变为 `v24.14.1`（取自本次 `node-version.log`）。
- 运行时间由 `2026-12-09T04:23:56Z–04:24:27Z` 变为 `2026-12-09T05:31:55.500288+00:00–05:32:34.513757+00:00`。
- 每后端测试数由 86 变为 87；实际运行测试实例由 516 变为 522；`conformance/value_composite_test.mbt` 测试数由 11 变为 12。
- 隔离编译负例由每后端 10 条变为 17 条（既有 10 + 新增 7），总拒绝次数由 30 变为 51。
- 命令记录由 49 条变为 70 条；被测源文件摘要由 53 项变为 61 项。
- `conformance/value_composite_test.mbt` 与 `scripts/verify_value_composite.py` 的 SHA256 随本批新增断言与 `fixture_directories` 更新而变化；`core/value.mbt`、`core/value_composite.mbt`、`core/value_composite_wbtest.mbt`、`core/pkg.generated.mbti` 摘要与上一版一致（runtime 未改）。
- 旧 handoff 中关于“最初一次矩阵因未格式化新增测试并使用保留字 `ref` 失败”的历史记录不再复述；本批唯一中间矩阵为通过，失败记录不适用。

剩余未运行/未证明（NOT RUN）：snapshot、typed Adapter、调用者更严格的 snapshot session budget、Value 对冻结 registry 的最终结构验证、walker、schema 生成器和独立生成可见性消费者、完整 M1/M2/M3/M4/M5 发布验收。测试确认复合 Value 目标表示与其查询边界，不代表从 MoonBit 业务对象取样已实现；M6 未启用。最终实现独立 review 尚待协调者安排。
