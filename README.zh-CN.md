<div align="center">
  <img src="assets/logo.svg" width="128" height="128" alt="moonreflect logo" />
  <h1>moonreflect</h1>
  <p><strong>面向 MoonBit 的显式、类型安全结构反射框架</strong></p>
  <p>
    <a href="https://mooncakes.io/docs/onenewcode/moonreflect"><img src="https://img.shields.io/badge/mooncakes.io-onenewcode%2Fmoonreflect-blue" alt="mooncakes.io" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg" alt="License: MIT" /></a>
    <a href="#公共包一览"><img src="https://img.shields.io/badge/targets-wasm--gc%20%7C%20js%20%7C%20native-informational" alt="Targets" /></a>
  </p>
  <p><a href="README.md">English</a> | 简体中文</p>
</div>

提供不可变类型元数据、原子注册表、typed `Adapter[T]`、递归隔离的只读 `Value` 快照，以及可选的授权重建（`mutation`）、同步调用（`callable`）和独立 schema 代码生成工具（`moonreflect_gen`）。

## 核心特性

- **显式与类型安全**：`TypeKey` / `TypeRef` 仅表达 schema 身份，绝不作为任意类型强转证明；不依赖 FFI、内存布局探测或后端属性扫描。
- **递归隔离快照**：采样完成的 `Value` 不保留源对象、编码闭包或会话引用；后续修改源数据或查询返回的集合，都不会影响快照内容。
- **有界预算保护**：内建深度（`64`）、逻辑节点数（`100000`）、单节点子项数（`10000`）和 UTF-8 字节数（`1048576`）上限，超限时返回带相对路径的结构化错误。
- **按需扩展**：`mutation`（能力授权的隔离重建）与 `callable`（带执行收据的同步函数/方法调用）均作为可选包独立引入。
- **确定性代码生成**：通过 `onenewcode/moonreflect_gen` 从 JSON schema 显式生成类型、描述符和适配器，并支持 CI 只读 `--check` 漂移检查。
- **零 FFI、全后端一致**：纯 MoonBit 实现，覆盖 `wasm-gc`、`js` 与 `native` 三后端验证。

## 安装

从 [mooncakes.io](https://mooncakes.io/docs/onenewcode/moonreflect) 添加依赖：

```sh
moon add onenewcode/moonreflect
```

在 `moon.pkg` 中按需导入：

```moonbit
import {
  "onenewcode/moonreflect/core",
  "onenewcode/moonreflect/registry",
  "onenewcode/moonreflect/access",
}
```

## 快速上手

声明描述符、冻结到 `Registry`、通过 typed `Adapter[T]` 生成隔离 `Value` 快照并读取字段（各包 `README.mbt.md` 中包含可执行的 `mbt check` 完整示例）：

```moonbit
// 1. 声明名义类型身份与结构描述符
let int_type = @core.TypeRef::builtin(@core.Int, []).unwrap()
let key = @core.TypeKey::new("example.model", "Point", 1).unwrap()
let point_type = @core.TypeRef::named(key, []).unwrap()
let desc = @core.TypeDesc::structure(point_type, 0, [
  @core.FieldDesc::new(1, "x", int_type).unwrap(),
  @core.FieldDesc::new(2, "y", int_type).unwrap(),
]).unwrap()

// 2. 原子批量注册并冻结
let builder = @registry.RegistryBuilder::new()
builder.add_batch([desc]).unwrap()
let registry = builder.freeze().unwrap()

// 3. 通过 typed Adapter 采样为隔离的只读 Value 快照
let adapter = @access.Adapter::new(point_type, fn(p : (Int32, Int32), s) {
  let x = match s.descend(@core.Field(1)) {
    Ok(c) => match c.int(p.0) { Ok(v) => v; Err(e) => return Err(e) }
    Err(e) => return Err(e)
  }
  let y = match s.descend(@core.Field(2)) {
    Ok(c) => match c.int(p.1) { Ok(v) => v; Err(e) => return Err(e) }
    Err(e) => return Err(e)
  }
  s.structure(desc, [(1, x), (2, y)])
})

let snap = @access.snapshot(
  adapter,
  (3, 4),
  registry,
  @access.SnapshotLimits::default(),
).unwrap()
assert_eq(snap.get_field(1).unwrap().as_int(), Ok(3))
assert_eq(snap.get_field(2).unwrap().as_int(), Ok(4))
```

## 公共包一览

运行时模块（`onenewcode/moonreflect`）导出五个公共包。完整 API 文档由源码 `///` 注释和 `README.mbt.md` 自动生成并托管于 [mooncakes.io](https://mooncakes.io/docs/onenewcode/moonreflect)：

| 包名 | 职责 | 包文档 |
| --- | --- | --- |
| `onenewcode/moonreflect/core` | 名义身份（`TypeKey` / `TypeRef`）、不可变元数据、`ReflectError` 与隔离 `Value` | [core/README.mbt.md](runtime/src/core/README.mbt.md) |
| `onenewcode/moonreflect/registry` | 原子批量暂存、失败修复重试、显式内建根注册与冻结 `Registry` | [registry/README.mbt.md](runtime/src/registry/README.mbt.md) |
| `onenewcode/moonreflect/access` | typed `Adapter[T]`、有界 `snapshot` 采样与通用 `walk` 遍历 | [access/README.mbt.md](runtime/src/access/README.mbt.md) |
| `onenewcode/moonreflect/mutation` | *（可选）* 由业务包签发 `WriteGrant[T]`，校验 `Edit` 批次后深拷贝重建新对象 | [mutation/README.mbt.md](runtime/src/mutation/README.mbt.md) |
| `onenewcode/moonreflect/callable` | *（可选）* 同步函数与绑定接收者的 `CallRegistry` 及带执行收据的 `Invoker` | [callable/README.mbt.md](runtime/src/callable/README.mbt.md) |

## Schema 代码生成器

[`onenewcode/moonreflect_gen`](https://mooncakes.io/docs/onenewcode/moonreflect_gen) 是独立的原生 CLI，用于校验 JSON schema、导出规范 IR、生成格式化后的 MoonBit 类型与适配器，并在 CI 中执行只读 `--check` 漂移检查：

```sh
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example
moon -C tools/gen run src/cmd/main --target native -- --schema ../../tests/fixtures/schema/minimal.json --out ../../_build/generated-example --check
```

详见 [tools/gen/README.md](tools/gen/README.md)。

## Workspace 与开发

| 成员 | 模块名 | 定位 |
| --- | --- | --- |
| `runtime/` | `onenewcode/moonreflect` | 对外发布的反射核心库（[README](runtime/README.md)） |
| `tools/gen/` | `onenewcode/moonreflect_gen` | 对外发布的原生 schema 生成 CLI（[README](tools/gen/README.md)） |
| `tools/dev/` | `moonreflect/dev` | 仓库内部维护与跨后端矩阵工具（[说明](tools/dev/README.md)） |
| `tests/` | `moonreflect/tests` | 独立公共消费者测试与基准（[说明](tests/README.md)） |

常用开发命令（锁定工具链：`moon 0.1.20261207`、`moonc v1.0.0-rc2+ca74ebe6d`）：

```sh
moon fmt --check
moon -C runtime doc --serve
moon -C tools/dev run src/cmd/main --target native -- matrix
```

协作规范：[AGENTS.md](AGENTS.md) · [Git 工作流](docs/development/vcs-workflow.md) · [公共 API 文档与测试规则](docs/development/public-api-docs-and-tests.md)

## 许可证

采用 [MIT License](LICENSE) 开源许可。
