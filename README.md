# moonreflect：MoonBit 反射框架

`moonreflect` 提供显式类型元数据、原子注册表、typed `Adapter[T]`、递归隔离的只读 `Value` 快照，以及可选的授权重建（`mutation`）与同步调用（`callable`）扩展。`TypeKey` 仅表示 schema 身份，不是类型强转证明；框架不依赖任意对象字段发现、内存布局、FFI 或后端属性扫描。

## Workspace 结构

| 成员 | 模块名 | 角色 |
| --- | --- | --- |
| `runtime/` | `onenewcode/moonreflect` | 核心反射库（[使用指南](runtime/README.md)） |
| `tools/gen/` | `onenewcode/moonreflect_gen` | 原生 schema 代码生成 CLI（[使用指南](tools/gen/README.md)） |
| `tools/dev/` | `moonreflect/dev` | 维护者验收与矩阵工具（[说明](tools/dev/README.md)，不发布） |
| `tests/` | `moonreflect/tests` | 独立公共消费者测试与基准（[说明](tests/README.md)，不发布） |

`runtime/` 导出五个公共包（全部使用 `source = "src"`）：
- `onenewcode/moonreflect/core`：身份（`TypeKey` / `TypeRef`）、元数据描述符、错误与不可变 `Value`
- `onenewcode/moonreflect/registry`：批量原子注册、修复与冻结
- `onenewcode/moonreflect/access`：typed `Adapter[T]`、隔离快照与通用遍历
- `onenewcode/moonreflect/mutation`（可选）：由业务包签发 `WriteGrant[T]`，校验 `Edit` 批次后重建隔离的新对象
- `onenewcode/moonreflect/callable`（可选）：显式登记同步函数或绑定接收者，通过 `Invoker` 按授权调用并返回执行收据

## API 文档

公共 API 文档直接维护在源码 `///` 注释与 `pkg.generated.mbti` 中，由 MoonBit 自动生成：

```sh
moon -C runtime doc
moon -C runtime doc --serve
```

## 常用命令

当前锁定工具链基线：`moon 0.1.20261207`、`moonc v1.0.0-rc2+ca74ebe6d`。

```sh
moon fmt --check
moon -C runtime test --target native --deny-warn
moon -C tests test --target native --deny-warn
moon -C tools/gen test --target native --deny-warn
moon -C tools/dev test --target native --deny-warn
```

跨后端完整矩阵（`runtime` + `tests` 覆盖 `wasm-gc`、`js`、`native` 的 `check` / `test` / `test --release` / `build --release`，以及两个工具的 `native` 矩阵）：

```sh
moon -C tools/dev run src/cmd/main --target native -- matrix
```

使用独立生成器校验、生成与检查漂移：

```sh
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example --check
```

`moon -C` 会切换工作目录到 `tools/gen/`，因此示例中的相对路径以 `tools/gen/` 为基准。生成器支持 `--validate`、`--emit-ir`、`--out` 和只读 `--check`；成功退出 `0`，漂移退出 `1`，输入或输出错误退出 `2`。

## 开发约定与许可

- 协作约定：[AGENTS.md](AGENTS.md)
- Git 工作流：[docs/development/vcs-workflow.md](docs/development/vcs-workflow.md)
- 公共 API 文档与测试规则：[docs/development/public-api-docs-and-tests.md](docs/development/public-api-docs-and-tests.md)
- 许可证：[MIT](LICENSE)
