# moonreflect：MoonBit 反射框架

后续目录与产品边界重构见 [v2 重构方案](docs/refactoring-v2/README.md)。方案将库与用户生成 CLI 独立分发，并分层维护者工具、消费者测试、API 文档和原生证明；当前尚未迁移，下文命令仍描述已有实现。

moonreflect 提供显式类型元数据、注册表、typed `Adapter[T]`、递归隔离的只读 `Value` 快照，以及 MoonBit native schema 生成器和验收工具。TypeKey 表示 schema 身份，不是类型强转证明。PY-GATE 历史结果已记录，DIR-01 可执行矩阵已通过；原生工具和已集成的公共 API 文档测试均有交付记录。M6-W/C 目前只有 DRAFT ADR，尚未实现；正式发布为 **NOT RUN**，M5 状态为 **NOT READY**。

首版建议采用：**显式 schema 身份与类型描述符 + 保留类型参数的适配器 + 只读值快照 + 开发期代码生成**。通过同一套元数据遍历结构体、枚举与容器，为校验器、调试工具、表单和序列化适配提供基础。原对象写入、动态调用和运行时对象句柄属于后续扩展。

当前锁定工具链为 `moon 0.1.20261207`、`moonc v1.0.0-rc2+ca74ebe6d`，详见[工具链记录](docs/delivery/toolchain.md)。研究文档中的旧版只代表历史探针。仓库源码和执行链不依赖 Python；本轮实测宿主为 macOS，Windows/Linux 实机认证仍待执行。阶段证据见 [PY-GATE](docs/delivery/py-gate.md)、[DIR-GATE](docs/delivery/dir-gate.md)、[公共 API 集成](docs/delivery/public-api-integration.md) 和 [M5 状态](docs/delivery/m5-status.md)。

仓库根 `moon.work` 只登记 `runtime/` 和 `tools/moonreflect-dev/`。两成员均设置 `source = "src"`；runtime 模块保持 `moonreflect/moonreflect`，唯一 native 工具为 `moonreflect/dev`；schema、编译负例与消费者模板在源码根之外的 `tests/fixtures/`，保留原 milestone 分组。

从仓库根运行：

```sh
moon fmt --check
moon -C runtime check src/core src/registry src/access src/conformance src/benchmarks --target native --deny-warn
moon -C runtime test src/core src/registry src/access src/conformance src/benchmarks --target native --deny-warn
moon -C tools/moonreflect-dev test src --target native --deny-warn
moon -C tools/moonreflect-dev run src --target native -- gen --schema ../../tests/fixtures/m4-schema/minimal.json --validate
moon -C tools/moonreflect-dev run src --target native -- schema
moon -C tools/moonreflect-dev run src --target native -- generator
moon -C tools/moonreflect-dev run src --target native -- release
moon -C tools/moonreflect-dev run src --target native -- clean-clone
```

`moon -C` 改变程序工作目录；`gen` 的相对输入和输出以工具成员目录为基准。工具使用编译器返回的真实 artifact 路径，不假定文件名或后缀。suite 自动定位仓库，证据汇总在根 `_build/evidence/`；完整迁移结果见 [DIR-GATE](docs/delivery/dir-gate.md)。

推荐阅读顺序：

1. [目标、范围与架构总览](docs/architecture/01-overview.md)：决定做什么、为何采用这条路径，以及替代方案。
2. [主流语言研究](docs/research/01-mainstream-reflection.md)、[MoonBit 可行性研究](docs/research/02-moonbit-feasibility.md)：查看依据、探针与限制。
3. [规范契约](spec/contract.md)、[类型、值与注册表设计](docs/architecture/02-type-value-registry.md)：后续实现与测试的共同依据。
4. [生成器与后端设计](docs/architecture/03-generation-and-backends.md)、[schema 格式](spec/schema-format.md)：确定代码来源、输入契约、构建和可重复生成方式。
5. [多 agent 开发计划](docs/architecture/04-agent-delivery-plan.md)：按依赖和文件所有权领取任务。
6. [开发验收规范](docs/acceptance/01-development-acceptance.md)、[发布验收清单](docs/acceptance/02-release-checklist.md)：收集可复核证据。
7. [架构决策](docs/adr/0001-reflection-boundary.md)、[多 agent 讨论记录](docs/research/03-agent-discussion.md)：理解取舍及重新讨论的条件。

后续开发 agent 的启动约定见 [AGENTS.md](AGENTS.md)。当前分工、接口边界与未完成门见 [M1 任务单](docs/delivery/m1-plan.md)，实际版本见[工具链记录](docs/delivery/toolchain.md)，独立审核见[审查记录](docs/delivery/m1-review.md)。

统一原生验收入口为 `moon -C tools/moonreflect-dev run src --target native -- <suite>`。当前 suite 包括 `identity`、`metadata`、`registry`、`value`、`value-composite`、`snapshot`、`schema`、`generator`、`external-module`、`bench`、`release` 与 `clean-clone`；每个 suite 逐个执行适用后端的 check、debug/release test、release build 和隔离编译负例，并把命令、退出码、测试数与证据写入 `_build/evidence/<suite>/`。这些 suite 是可执行证据，不等于发布签收。

规范优先级为：`spec/contract.md` 的 MUST/MUST NOT → 已接受 ADR → 架构说明 → 任务计划与示例。研究文档描述语言事实与证据，不自动构成框架承诺。冲突必须先修订规范，再同步实现和验收。

Value 标量边界由 `value` suite 覆盖，保存 Unit/Bool/Int/Int64/Double/String，保留数值语义并限制 UTF-8 预算；历史记录见 [Value handoff](tests/fixtures/m3-value/handoff.md)。

复合 Value 受控构造与查询由 `value-composite` suite 覆盖，包括 struct、三种 enum payload、Array/Option/Result、错误优先级与结构化路径，以及输入/返回集合的深层隔离；历史记录见 [复合 Value handoff](tests/fixtures/m3-value-composite/handoff.md)。

typed Adapter 与只读快照由 `snapshot` suite 覆盖，包括源数组和二维数组隔离、共享源状态、预算终止、冻结 registry 验证、walker 及封装/跨类型负例；历史记录见 [snapshot handoff](tests/fixtures/m3-snapshot/handoff.md)。本轮目录调整不改变这些 API 和行为。

M4 的严格 schema 解析、代码生成、生成包消费者和独立外部模块分别由 `schema`、`generator`、`external-module` suite 覆盖。再生成入口为 `moon -C tools/moonreflect-dev run src --target native -- gen --schema ... --out ...`，支持 `--validate`、`--emit-ir`、`--check` 漂移比较与锁定 `moon fmt`；普通消费 `moon build` 不运行生成器。证据写入 `_build/evidence/schema/`、`_build/evidence/generator/` 与 `_build/evidence/external-module/`。崩溃/断电一致性、完整跨版本历史迁移与发布签收仍未完成，详见 [M4 交付记录](docs/delivery/m4-plan.md)。

M5 聚合入口为 `moon -C tools/moonreflect-dev run src --target native -- release`，干净目录复现入口为 `... -- clean-clone`，性能基线入口为 `... -- bench`。前者汇总全部可执行套件，后者从当前提交克隆并重跑关键链。当前发布状态为 **NOT READY**，剩余阻断是最终候选的独立审查与正式签收回执；详见 [M5 状态记录](docs/delivery/m5-status.md)。

实际公共 API 由 `runtime/src/{core,registry,access}/pkg.generated.mbti` 与源码共同定义。`core` 不依赖 registry，`registry` 仅依赖 core，`access` 依赖二者；公共消费者位于 `runtime/src/conformance/`，基准位于 `runtime/src/benchmarks/`。封装负例从 `tests/fixtures/` 物化到隔离模块。参与开发须遵循 [Git 工作流](docs/development/vcs-workflow.md)及[公共 API 文档与测试规则](docs/development/public-api-docs-and-tests.md)。
