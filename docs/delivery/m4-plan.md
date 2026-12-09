# M4 schema 生成器交付记录

状态：M4 代码生成检查点已实现。覆盖严格 schema 解析、闭合实例、确定性 MoonBit 源类型/工厂/描述符/adapter/注册入口、`--out`、`--check`、`moon fmt` 规范化、进程级事务回滚，以及同模块与独立 workspace consumer 的三后端测试。崩溃/断电一致性、完整跨版本历史迁移与 M5 发布签收仍未完成。

## 当前检查点

输入：`spec/schema-format.md` 格式号 1，`spec/contract.md` RF-GEN-01。生成器是开发期 Python 工具；生成包在普通 `moon build` 中不需要 Python。schema 文本不被当作代码执行，也不访问网络。

完整再生成依赖 Python 3.11+ 标准库；普通消费生成包不依赖 Python。

写入范围：

- `tools/moonreflect-gen/schema_model.py`：严格 JSON、声明/字段/分支/payload、类型表达式、引用与 arity、源图/公开图闭合实例、确定性规范化 IR。
- `tools/moonreflect-gen/codegen.py`：确定性 MoonBit 源类型、工厂、TypeRef/TypeDesc、adapter、注册入口、manifest、`--check` 与原子单文件写入；`moon fmt` 固定格式。
- `tools/moonreflect-gen/main.py`：`--schema` 可重复、`--validate`、`--emit-ir`、`--out`、`--check`；退出码 0 成功/一致、1 漂移、2 输入/生成错误。
- `tools/moonreflect-gen/tests/`：24 个标准库 `unittest`。
- `spec/fixtures/m4-schema/`：minimal、recursive、enum、generic-enum、unresolved、duplicate key、infinite。
- `spec/fixtures/m4-generator/consumer/`：独立公共消费者模板，脚本在临时模块中物化。
- `scripts/verify_schema.py`、`scripts/verify_generator.py`、`scripts/verify_external_module.py`：解析、生成与独立外部模块验收入口。

已实现行为：

- 拒绝重复 JSON key、`NaN`/`Infinity`、未知 key、bool 冒充整数、非法 namespace/name/id/version、重复声明/成员、空 tuple、unit 额外 key、MoonBit 关键字字段名。
- 拒绝未解析 Named、arity 不匹配、未绑定 param、无 root；有限递归 `Node -> Option[Node]` 可闭合；`Grow[T] -> Grow[Array[T]]` 在深度预算处返回 `LimitExceeded`。
- 精确边界测试覆盖输入 8 MiB 上限、10000/10001 声明、10000/10001 闭合实例、类型表达式深度 63/64；达到上限允许，超过返回 `LimitExceeded`。
- 区分源类型图与公开 descriptor/registry 图：隐藏 struct 字段、隐藏 enum 分支及仅被隐藏边引用的 Named 类型保留在生成源类型中，但不进入公开 descriptor、adapter 或 registry。
- 生成 `pub struct` / 泛型 struct、私有 enum repr + 公开 wrapper、泛型 enum repr、显式工厂、TypeRef/TypeDesc、标量/容器/递归 adapter、`adapter_*()` 与 `register(builder)`。
- 生成文件为 `moon.pkg`、`types.generated.mbt`、`reflect.generated.mbt`、`moonreflect-manifest.json`；manifest 记录 generator 版本、format_version、schema digest 与文件清单。
- `--out` 在临时包中运行锁定 `moon fmt`，再通过 staging 目录 + backup swap 写入；保留输出目录中的非生成文件，只清理旧 manifest 拥有的文件，未列入 manifest 的业务 `.generated.mbt` 保留，swap 失败时恢复旧目录，拒绝 symlink 输出目录。`--check` 比较完整预期文件集合，检测内容漂移、缺失文件和旧 manifest 拥有但已不再生成的文件，不写文件。
- 独立 workspace 中的 `example/consumer@0.1.0` 模块声明对 `moonreflect/moonreflect@0.1.0` 的依赖，import 四套生成包并在三后端 debug/release 运行公共消费者测试。

验证：

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_generator.py
```

结果：32 个场景全部 PASS；26 个 Python 单元测试（含精确预算边界、标识符矩阵与所有权清理）；4 套生成包（struct/泛型 struct、enum、泛型 enum、递归 struct）；生成包 `moon fmt --check` PASS；独立 consumer 在 wasm-gc/js/native 的 debug/release 各 4/4 测试通过，共 24 个运行实例；`--check` 内容/缺文件/旧 manifest 拥有文件漂移均实测退出 1，未拥有业务文件保留；两次生成逐字节一致；真实 CLI 重生成保留用户文件并清理 manifest-owned stale 文件。最终 clean-clone 报告 `_build/evidence/clean-clone/report.json`，SHA256 `9513e07a22c7a5e13812af8f038fed907862b6e8623ddec6f19b900750647164`。

解析器单独入口：`python3 scripts/verify_schema.py`，11 个场景 PASS；最终 clean-clone 报告覆盖 schema suite。

独立外部模块入口：`python3 scripts/verify_external_module.py`，报告 `_build/evidence/external-module/report.json`，SHA256 `f720b3ba6e48c84ee6cd660548051fd32f7c3f9bcfdd6efbae31bc0d3d8a445c`。最终 clean-clone 报告 `_build/evidence/clean-clone/report.json` 覆盖 release、bench 与外部模块，SHA256 `9513e07a22c7a5e13812af8f038fed907862b6e8623ddec6f19b900750647164`。

## 未完成

- 进程崩溃/断电一致性；当前是进程级 staging + backup swap，异常可回滚，但不承诺崩溃一致性。
- 完整历史清理策略的跨版本迁移、符号链接/路径越界矩阵与更多故障注入。
- 生成标识符映射的完整关键字/保留名矩阵、Unicode/转义、跨 namespace/版本兼容策略。
- 独立实现 review、完整 M4/M5 与发布验收。
