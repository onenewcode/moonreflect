# 独立公共消费者与测试资产

本模块 `moonreflect/tests@0.1.0` 显式依赖 runtime，源码根为 `src`。conformance 只通过 core/registry/access 公共接口断言行为；benchmarks 保留原 6 个基准。runtime 包级测试、白盒与 `mbt check` 示例留在 runtime。

工作区集成后执行 `moon -C tests test src/conformance src/benchmarks --target wasm-gc --deny-warn`，并分别替换 `js`、`native` 及 `--release`。三后端 check 与 release build 同样选择这两个包。完整矩阵和负例由 tools/dev 的 snapshot suite 执行。

`src/conformance/snapshot_test.mbt` 的 RF-VAL-01／RF-SAFE-01 公共用例显式断言：两个描述符可以拥有相等的 Named TypeRef，但字段类型不同；快照必须按冻结 registry 拒绝不同描述符产生的值，返回 `TypeMismatch` 和 `Field(1)` 路径。同一 adapter 与 registry 在该失败后可以重新创建合法快照，并按原字段类型读取结果。

`src/conformance/identity_test.mbt` 的 RF-ID-01 Named identity 用例分别改变 namespace、name、schema version，逐对断言 TypeRef 相等性，并从重新构造的相等 key 查询 Map，验证 Eq／Hash 对这些身份分量的一致行为。

`fixtures/compile-fail/manifest.json` 是唯一编译负例目录：23 个历史模板（旧 21 + 额外 2），28 个隔离拒绝点，其中 private-access-fields 六点逐项执行。每点有正对照、需求、诊断类别、imports/support 和三后端集合。模板数、拒绝点数和执行次数分别统计，不以编译任意失败当通过。fixture 均在源码根之外。

`fixtures/schema` 保存正负 schema，`fixtures/generator` 保存五类真实生成消费者（含单独的 `Array[Int]` 根）、所有权与漂移场景。历史 handoff 原文已归档到 docs/delivery/v2-fixture-history；旧 milestone 路径已由集成人按清单删除。执行证据、实际计数、限制与精确候选见 docs/delivery/v2-qa-integration.md。

冻结基线 `b6a0346` 叠加 GEN `ae7b637` 和 QA `704bf1e` 的阶段重验见 [QA 续任验证](../tools/dev/evidence/v2-qa-continuation.md)：独立 tests 三后端 debug/release 各 87/87，snapshot 含 runtime 共 798 次执行及 84 个拒绝／84 个正对照。报告保留 `draft-worktree` 状态；最终集成提交的严格 release／clean-clone 仍待执行。
