# 复合 Value 构造与查询验收

任务 M1-VAL-COMPOSITE。输入为 `spec/contract.md` 中经独立审核的“复合 Value 受控构造与查询”编译边界；本目录保存独立消费者证据，不代表 snapshot、Adapter、walker 或完整 M3 已通过。

从仓库根执行 `moon -C tools/moonreflect-dev run src --target native -- value-composite`。继承 runtime 三后端 debug/release 矩阵及隔离负例，在 `runtime/src/conformance/value_composite_test.mbt` 经公共 API 检查 struct、三种 enum payload、Array/Option/Result、错误路径、深层隔离及预算。下列旧数量与 handoff 是历史批次数据，当前数量以报告为准。

本目录 `compile-fail.json` 含 7 条复合 Value 专用 opaque 负例：外部包读取 `Value` 的私有 `payload`（经公开工厂构造的真实复合值）、读取私有 `node_count_value`／`depth_value`、用结构体字面量伪造 `Value` 节点、匹配私有 `payload`，以及引用／构造 core 私有 payload enum `ValuePayload`、`EnumValuePayload`、`ScalarPayload`。连同既有身份 2 项、metadata 4 项、registry 3 项、标量 Value opaque 1 项，每个后端共 17 条隔离编译负例；全部预期 `moon check` 非零退出，并按锁定工具链实际诊断（`[4028]` abstract type、`[4033]` no record definition、`[4032]` undefined type、`[4024]` type/trait not found）逐条匹配。

`conformance/value_composite_test.mbt` 现有 12 个测试，含零字段 struct 与空 Array 的空集合正例；每轮 `moon test` 共 87 项（含既有 identity、metadata、registry inspector、标量 Value 与 core 白盒回归），三后端 debug/release 合计 522 个实际运行测试实例。

工具链必须是 `moon 0.1.20261207 (454d7df 2026-12-07)` 与 `moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`。机器证据和所有被测源码摘要写入 `_build/evidence/value-composite/report.json` 及同目录日志。

源值适配、调用者更严格的 snapshot 会话预算、registry 对 snapshot 的最终一致性校验、通用 walker、schema 生成、完整 M1/M2/M3/M4/M5 验收仍不在本批范围内，应明确保持 NOT RUN。
