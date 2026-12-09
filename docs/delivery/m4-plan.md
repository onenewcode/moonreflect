# M4 schema 生成器交付记录

状态：M4 代码生成检查点已实现。覆盖严格 schema 解析、闭合实例、确定性 MoonBit 源类型/工厂/描述符/adapter/注册入口、`--out`、`--check`、`moon fmt` 规范化，以及生成包的三后端公共消费者测试。完整 M4 的多文件事务回滚、独立发布模块、历史产物清理、独立 review 与 M5 发布矩阵仍未完成。

## 当前检查点

输入：`spec/schema-format.md` 格式号 1，`spec/contract.md` RF-GEN-01。生成器是开发期 Python 工具；生成包在普通 `moon build` 中不需要 Python。schema 文本不被当作代码执行，也不访问网络。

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
- `--out` 在临时包中运行锁定 `moon fmt`，再通过 staging 目录 + backup swap 写入；保留输出目录中的非生成文件，清理旧 manifest 列出的文件和额外 `*.generated.mbt`，swap 失败时恢复旧目录，拒绝 symlink 输出目录。`--check` 比较完整预期文件集合，检测内容漂移、缺失文件和额外生成文件，不写文件。
- 独立 workspace 中的 `example/consumer@0.1.0` 模块声明对 `moonreflect/moonreflect@0.1.0` 的依赖，import 四套生成包并在三后端 debug/release 运行公共消费者测试。

验证：

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_generator.py
```

结果：32 个场景全部 PASS；25 个 Python 单元测试（含精确预算边界与标识符矩阵）；4 套生成包（struct/泛型 struct、enum、泛型 enum、递归 struct）；生成包 `moon fmt --check` PASS；独立 consumer 在 wasm-gc/js/native 的 debug/release 各 4/4 测试通过，共 24 个运行实例；`--check` 内容/缺文件/额外生成文件漂移均实测退出 1；两次生成逐字节一致；真实 CLI 重生成保留用户文件并清理 stale 生成文件。最终 clean-clone 报告 `_build/evidence/clean-clone/report.json`，SHA256 `1bd97bbfa910f67289b23b588ad0dda83ad9491e8ce5c96680e7f8f4cb7a2980`。

解析器单独入口：`python3 scripts/verify_schema.py`，11 个场景 PASS，报告 `_build/evidence/schema/report.json`，SHA256 `e0b84db24550ff095a8f3d9df57d362afa49cb6fa588e2efe2ecbac9b2bd2160`。

独立外部模块入口：`python3 scripts/verify_external_module.py`，报告 `_build/evidence/external-module/report.json`，SHA256 `4bfc9e3a48b6e4283d48dd0df5a1135abff3a096c3c933ddfd3812de97b11cf8`。最终 clean-clone 报告 `_build/evidence/clean-clone/report.json` 覆盖 release、bench 与外部模块，SHA256 `1bd97bbfa910f67289b23b588ad0dda83ad9491e8ce5c96680e7f8f4cb7a2980`。

## 未完成

- 进程崩溃/断电一致性；当前是进程级 staging + backup swap，异常可回滚，但不承诺崩溃一致性。
- 完整历史清理策略的跨版本迁移、符号链接/路径越界矩阵与更多故障注入。
- 生成标识符映射的完整关键字/保留名矩阵、Unicode/转义、跨 namespace/版本兼容策略。
- 独立实现 review、完整 M4/M5 与发布验收。
