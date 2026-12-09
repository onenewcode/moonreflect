# moonreflect：MoonBit 反射框架

本仓库正在按 M1 → M5 分批实现 MoonBit 反射框架。当前已有 `core` 的结构化 TypeKey/TypeRef、错误类型、不可变描述符和 opaque Value（标量 + 结构体/枚举/Array/Option/Result 的受控构造与查询），`registry` 的原子注册、预算约束和冻结查询，以及 `access` 的 typed `Adapter[T]`、会话预算快照、冻结 registry 逐节点验证和通用 Value walker；完整 M1 接口、生成器和完整 M3/M5 验收尚未完成，也尚未发布反射库。设计规范与实际验收状态必须分开阅读。

首版建议采用：**显式 schema 身份与类型描述符 + 保留类型参数的适配器 + 只读值快照 + 开发期代码生成**。通过同一套元数据遍历结构体、枚举与容器，为校验器、调试工具、表单和序列化适配提供基础。原对象写入、动态调用和运行时对象句柄属于后续扩展。

调研日期：2026-12-08。现场工具链：`moon 0.1.20261126 (ccd306a 2026-11-26)`，`moonc v1.0.0-rc1+3c0520448 (2026-11-26)`。这个版本是调研基线；发布时支持的版本须由实际 CI 结果确认。

推荐阅读顺序：

1. [目标、范围与架构总览](docs/architecture/01-overview.md)：决定做什么、为何采用这条路径，以及替代方案。
2. [主流语言研究](docs/research/01-mainstream-reflection.md)、[MoonBit 可行性研究](docs/research/02-moonbit-feasibility.md)：查看依据、探针与限制。
3. [规范契约](spec/contract.md)、[类型、值与注册表设计](docs/architecture/02-type-value-registry.md)：后续实现与测试的共同依据。
4. [生成器与后端设计](docs/architecture/03-generation-and-backends.md)、[schema 格式](spec/schema-format.md)：确定代码来源、输入契约、构建和可重复生成方式。
5. [多 agent 开发计划](docs/architecture/04-agent-delivery-plan.md)：按依赖和文件所有权领取任务。
6. [开发验收规范](docs/acceptance/01-development-acceptance.md)、[发布验收清单](docs/acceptance/02-release-checklist.md)：收集可复核证据。
7. [架构决策](docs/adr/0001-reflection-boundary.md)、[多 agent 讨论记录](docs/research/03-agent-discussion.md)：理解取舍及重新讨论的条件。

后续开发 agent 的启动约定见 [AGENTS.md](AGENTS.md)。当前分工、接口边界与未完成门见 [M1 任务单](docs/delivery/m1-plan.md)，实际版本见[工具链记录](docs/delivery/toolchain.md)，独立审核见[审查记录](docs/delivery/m1-review.md)。

身份子集的验收入口为 `python3 scripts/verify_identity.py`；身份加描述符子集使用 `python3 scripts/verify_metadata.py`；包含注册表和通用 metadata inspector 的当前子集使用 `python3 scripts/verify_registry.py`。它们逐个执行 wasm-gc/js/native 的 check、debug/release test、release build 和隔离编译负例，日志分别写入 `_build/evidence/identity/`、`_build/evidence/metadata/`、`_build/evidence/registry/`。它们不代表完整框架符合性验收。注册表精简证据见 [handoff](spec/fixtures/m2-registry/handoff.md)。

规范优先级为：`spec/contract.md` 的 MUST/MUST NOT → 已接受 ADR → 架构说明 → 任务计划与示例。研究文档描述语言事实与证据，不自动构成框架承诺。冲突必须先修订规范，再同步实现和验收。

Value 标量边界的验收入口为 `python3 scripts/verify_value.py`，包含现有身份/描述符/注册表测试及封装负例；证据写入 `_build/evidence/value-scalar/`，精简结果见 [Value handoff](spec/fixtures/m3-value/handoff.md)。本批保存 Unit/Bool/Int/Int64/Double/String，保留数值语义并限制字符串 UTF-8 预算；不代表可变业务对象的快照隔离已通过验收。

复合 Value 受控构造与查询的验收入口为 `python3 scripts/verify_value_composite.py`，在标量批次之上增加结构体、三种 enum payload、Array/Option/Result 的受控工厂、全部查询、错误优先级与结构化路径、输入/返回集合的深层隔离和固定兜底限额，并新增复合 Value 专用封装负例；证据写入 `_build/evidence/value-composite/`，精简结果见 [复合 Value handoff](spec/fixtures/m3-value-composite/handoff.md)。本批只建立不可变目标表示，不代表 snapshot、typed Adapter、会话预算或 walker 已实现。

typed Adapter 与只读快照的验收入口为 `python3 scripts/verify_snapshot.py`，覆盖 struct/enum unit/tuple/named、Array/Option/Result、泛型实例、合法递归、源数组与二维嵌套数组隔离、共享源数组、调用者限额、固定兜底限额、循环源预算终止、`ProjectionUnavailable`/`UnsupportedType`、冻结 registry 逐节点验证、walker enter/leave/提前停止/独立预算，以及 snapshot 专用封装与跨类型编译负例；证据写入 `_build/evidence/snapshot/`，精简结果见 [snapshot handoff](spec/fixtures/m3-snapshot/handoff.md)。实现已按 `spec/contract.md` 的 M3-SNAPSHOT 候选章节完成，独立实现复审仍待安排；不代表完整 M1/M2/M3/M4/M5 或 MVP 已通过。

M4 的严格 schema 解析入口为 `python3 scripts/verify_schema.py`；代码生成与生成包消费者入口为 `python3 scripts/verify_generator.py`；独立外部模块入口为 `python3 scripts/verify_external_module.py`。当前生成 struct/泛型 struct、enum/泛型 enum、递归类型的源类型、工厂、TypeRef/TypeDesc、adapter 和注册入口，支持 `--out`、`--check` 漂移比较与 `moon fmt` 规范化；生成包在 wasm-gc/js/native 的 debug/release 下通过同模块与独立 workspace consumer 测试。完整再生成依赖 Python 3.11+ 标准库；普通消费 `moon build` 不需要 Python。证据分别写入 `_build/evidence/schema/`、`_build/evidence/generator/` 与 `_build/evidence/external-module/`。崩溃一致性、完整跨版本历史迁移与发布签收仍未完成，详见 [M4 交付记录](docs/delivery/m4-plan.md)。

M5 聚合入口为 `python3 scripts/verify_release.py`，干净目录复现入口为 `python3 scripts/verify_clean_clone.py`，性能基线入口为 `python3 scripts/verify_bench.py`；前者汇总 snapshot/schema/generator 套件、三后端支持矩阵和阻断项，后者从当前提交克隆并重跑完整 release 聚合与 benchmark。当前发布状态为 **NOT READY**，剩余阻断是独立审查和 API/schema/generator 审阅；详见 [M5 状态记录](docs/delivery/m5-status.md)。

`core/pkg.generated.mbti`、`registry/pkg.generated.mbti` 与 `access/pkg.generated.mbti` 是当前实际公共 API；架构文档中其余 API 与目录仍是待实现的设计。MoonBit 模块使用根 `moon.mod`，各职责包使用 `moon.pkg`：`core/` 不依赖 registry，`registry/` 仅依赖 core，`access/` 依赖 core 与 registry，`conformance/` 是独立公共 API 消费者；白盒测试使用 `*_wbtest.mbt`，消费者测试使用 `*_test.mbt`，封装编译负例在主模块外隔离运行。`spec/fixtures/m1-identity/`、`spec/fixtures/m2-metadata/`、`spec/fixtures/m2-registry/`、`spec/fixtures/m3-value/`、`spec/fixtures/m3-value-composite/`、`spec/fixtures/m3-snapshot/`、`spec/fixtures/m4-schema/` 和 `conformance/` 覆盖当前子集，不能将其通过推论为后续里程碑通过。
