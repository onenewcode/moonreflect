# moonreflect：MoonBit 反射框架

moonreflect 提供显式类型元数据、注册表、typed `Adapter[T]` 和递归隔离的只读 `Value` 快照。TypeKey 表示 schema 身份，不是类型强转证明。框架采用显式接入与开发期生成，不发现任意对象的字段，不依赖布局、FFI 或后端属性扫描。

四个 workspace 成员共 25 个源码包，分别为 runtime 8、gen 9、dev 4、tests 4。库和生成 CLI 是两个对外产品。`2ae0ea0` 的七项形式化验证义务均在[证明台账](spec/verification.md)所列假设下通过。该候选的包清单、执行结果和发布条件见 [v2 验收表](docs/refactoring-v2/09-acceptance-status.md)。后续注册表和取样预算变更见[运行时验证记录](docs/delivery/runtime-current.md)。

| 成员 | 角色与导航 | 对外分发 |
| --- | --- | --- |
| `runtime/` | `moonreflect/moonreflect`；[库使用指南](runtime/README.md)、[公共 API](docs/api/README.md) | 依赖库产品；发布验收另行完成 |
| `tools/gen/` | `moonreflect/gen`；[用户 schema 生成 CLI](tools/gen/README.md) | native CLI 产品；安装与发布以实际验证为准 |
| `tools/dev/` | `moonreflect/dev`；[维护者验收与证据工具](tools/dev/README.md) | 否 |
| `tests/` | `moonreflect/tests`；[独立公共消费者与基准](tests/README.md) | 否 |

四成员均使用 `source = "src"`。库的五个公共包位于 `moonreflect/moonreflect/` 下。`core` 定义身份、元数据与值，`registry` 导入 core，`access` 导入两者。两个可选扩展分别导入这三个包，使用方可独立选择。

- [mutation](docs/api/mutation.md) 由业务包签发 `WriteGrant[T]`，校验一批 `Edit` 后重建递归隔离的新 `T`。授权和原子性见 [ADR-0002](docs/adr/0002-m6-w-typed-rebuild.md)。
- [callable](docs/api/callable.md) 通过 `CallRegistry` 显式登记同步函数或绑定接收者，`Invoker` 按授权调用并报告业务函数是否已进入。取消和副作用边界见 [ADR-0003](docs/adr/0003-m6-c-typed-callable.md)。

锁定工具链为 `moon 0.1.20261207`、`moonc v1.0.0-rc2+ca74ebe6d`，详见[工具链记录](docs/delivery/toolchain.md)。从仓库根执行 `moon -C runtime doc` 构建声明文档。许可证尚待权利人授权，公开发布 **NOT READY**。Windows 宿主认证、registry/moonx 安装和实际发布保持 **NOT RUN**。

当前四成员 workspace 从仓库根执行以下入口；逐次结果以对应候选报告为准：

```sh
moon fmt --check
moon -C runtime check src/core src/core/internal/summary src/registry src/registry/internal/transition src/access src/access/internal/budget src/mutation src/callable --target native --deny-warn
moon -C runtime test src/core src/core/internal/summary src/registry src/registry/internal/transition src/access src/access/internal/budget src/mutation src/callable --target native --deny-warn
moon -C tests test src/conformance src/benchmarks src/mutation src/callable --target native --deny-warn
moon -C tools/gen check src/cmd/main src/internal/codegen src/internal/codegen/internal/render src/internal/host src/internal/output src/internal/proof src/internal/schema src/internal/schema/identity src/internal/schema/internal/measure --target native --deny-warn
moon -C tools/dev test src/internal/host src/internal/evidence src/internal/verify src/cmd/main --target native --deny-warn
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/dev run src/cmd/main --target native -- snapshot
moon -C tools/dev run src/cmd/main --target native -- schema
moon -C tools/dev run src/cmd/main --target native -- generator
```

锁定 workspace 的命令应显式选择包。上面的 native 命令是入口示例。`moon -C tools/dev run src/cmd/main --target native -- matrix` 动态选择四个成员的全部源码包，执行 runtime/tests 的 `wasm-gc/js/native` 矩阵和两个工具的 native 矩阵。验证要求见[开发验收规范](docs/acceptance/01-development-acceptance.md)。

用户再生成直接调用 gen，参数前没有 `gen` 子命令：

```sh
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example --check
```

`moon -C` 改变程序工作目录，故这些路径以 `tools/gen/` 为基准。生成器支持 `--validate`、`--emit-ir`、`--out` 和只读 `--check`；成功退出 0、漂移退出 1、输入或生成错误退出 2。提交 schema 与生成结果，普通消费者 `moon build` 不隐式执行生成器。dev 中的 `gen` 仅为兼容转发，保留至至少 0.2.0 通知期；新用法以独立 gen 为准。

维护者统一入口为 `moon -C tools/dev run src/cmd/main --target native -- <suite>`。suite 包括 `identity`、`metadata`、`registry`、`value`、`value-composite`、`snapshot`、`schema`、`generator`、`external-module`、`bench`、`release` 与 `clean-clone`。报告默认写入 `_build/evidence/<suite>/`，包含真实命令、退出码、测试数、日志摘要和候选绑定。`release` 聚合子报告，`clean-clone` 复制精确 HEAD 后重跑；两者都不能代替独立审查、形式化证明或发布签收。

独立消费者在 `tests/src/{conformance,mutation,callable}/`，基准在 `tests/src/benchmarks/`。包级黑盒、白盒与声明 `mbt check` 示例留在 runtime。编译负例统一由 `tests/fixtures/compile-fail/manifest.json` 登记，schema 与生成消费者位于 `tests/fixtures/{schema,generator}/`。历史 handoff 保存在 [v2 fixture 历史索引](docs/delivery/v2-fixture-history/README.md)，其中原命令与计数只属于历史候选。

推荐阅读顺序：

1. [库使用指南](runtime/README.md)和[公共 API 导航](docs/api/README.md)：身份与 Value、注册冻结、typed 取样和遍历。
2. [生成 CLI](tools/gen/README.md)和[schema 格式](spec/schema-format.md)：显式生成、输出所有权和漂移检查。
3. [架构总览](docs/architecture/01-overview.md)、[类型、值与注册表](docs/architecture/02-type-value-registry.md)、[生成器与后端](docs/architecture/03-generation-and-backends.md)：实现边界与设计依据。
4. [v2 方案](docs/refactoring-v2/README.md)、[一致性审计](docs/refactoring-v2/08-alignment-audit.md)、[实施台账](docs/refactoring-v2/07-implementation-status.md)和[集成记录](docs/delivery/v2-integration.md)：当前状态、精确候选、已执行证据与剩余完成门。
5. [多 agent 协作计划](docs/architecture/04-agent-delivery-plan.md)、[开发验收](docs/acceptance/01-development-acceptance.md)和[发布签收模板](docs/acceptance/02-release-checklist.md)：所有权、验证与签收。
6. [MoonBit 可行性研究](docs/research/02-moonbit-feasibility.md)、[主流语言研究](docs/research/01-mainstream-reflection.md)和[ADR-0001](docs/adr/0001-reflection-boundary.md)：语言事实、探针与架构取舍。

参与开发须遵循 [AGENTS.md](AGENTS.md)、[Git 工作流](docs/development/vcs-workflow.md)和[公共 API 文档与测试规则](docs/development/public-api-docs-and-tests.md)。规范优先级为 [spec/contract.md](spec/contract.md) 的 MUST/MUST NOT → 已接受 ADR → 架构说明 → 任务计划与示例。

[PY-GATE](docs/delivery/py-gate.md)、[DIR-GATE](docs/delivery/dir-gate.md)、[公共 API 集成](docs/delivery/public-api-integration.md)及[M5 状态](docs/delivery/m5-status.md)保留各自历史候选的结果；不得据此填满当前发布矩阵。[证明台账](spec/verification.md)单独记录性质、假设与实现对应，局部预算转移证明不等于整个框架已证明。
