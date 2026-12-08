# moonreflect：MoonBit 反射框架设计包

本仓库当前交付的是**架构、研究与开发验收规范**，供后续多 agent 开发 MoonBit 反射框架。尚未实现或发布反射库，也未完成整库的跨后端验收。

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

后续开发 agent 的启动约定见 [AGENTS.md](AGENTS.md)。

规范优先级为：`spec/contract.md` 的 MUST/MUST NOT → 已接受 ADR → 架构说明 → 任务计划与示例。研究文档描述语言事实与证据，不自动构成框架承诺。冲突必须先修订规范，再同步实现和验收。

所有 API 名称和目录拆分都是**待实现的设计**；除明确标注的语言探针外，示例不表示当前仓库已有可运行功能。`spec/fixtures/` 和 `scripts/` 为后续开发预留，本次没有放置伪实现或无实际检查的“通过”脚本。
