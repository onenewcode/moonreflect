# M4 schema 生成器交付记录

状态：严格 schema 解析与闭合实例检查点已实现；MoonBit 源码生成、漂移检查、原子输出和生成包编译仍为 NOT RUN。独立 review 尚未执行。

## 当前检查点

输入：`spec/schema-format.md` 格式号 1，`spec/contract.md` RF-GEN-01。当前只实现开发期 Python 解析器，不改变运行时 API，也不把 schema 文本当代码执行。

写入范围：

- `tools/moonreflect-gen/schema_model.py`：严格 JSON、声明/字段/分支/payload、类型表达式、引用与 arity、闭合实例、确定性规范化 IR。
- `tools/moonreflect-gen/main.py`：`--schema` 可重复、`--validate`、`--emit-ir`；退出码 0 成功、2 输入/校验失败。
- `tools/moonreflect-gen/tests/test_schema_model.py`：13 个标准库 `unittest`。
- `spec/fixtures/m4-schema/`：minimal、recursive、enum、unresolved、duplicate key、infinite 六组输入。
- `scripts/verify_schema.py`：运行单元测试、正反 fixture 与确定性 IR 双跑，证据写入 `_build/evidence/schema/`。

已实现校验：

- 拒绝重复 JSON key、`NaN`/`Infinity`、未知顶层/声明/字段/类型/payload key、bool 冒充整数、非法 namespace/name/id/version。
- 拒绝重复声明 TypeKey、重复字段/分支 ID 或名称、空 tuple、unit 携带额外 key、MoonBit 关键字字段名。
- 拒绝未解析 Named、arity 不匹配、未绑定 param、无 root、输入顺序改变身份。
- 从 roots 展开闭合 Named 实例，保留字段/分支顺序，重复 root 幂等；有限递归 `Node -> Option[Node]` 可闭合；`Grow[T] -> Grow[Array[T]]` 在类型深度预算处返回 `LimitExceeded`。
- 规范化 IR 按 TypeKey、TypeRef 固定顺序输出，内置标签使用契约顺序；对象 key 顺序、声明/roots 数组顺序不影响 IR。

验证：

```sh
python3 scripts/verify_schema.py
```

结果：10 个场景全部 PASS（13 个单元测试、3 个正 fixture、3 个反 fixture、两次确定性 IR 生成）。报告 `_build/evidence/schema/report.json`，SHA256 `9b744e1dd3579765a0178b454143ce5f17e8d6d9023d7c5a09dbde160297af66`。Python 实际版本记录在报告中；本检查点不依赖 MoonBit 工具链。

## 未完成

- 生成 MoonBit 源类型、工厂、描述符、typed adapter、注册入口。
- `--out`、`--check`、完整文件集合/字节漂移比较、staging/回滚或目录切换。
- 生成包在独立消费者模块中的编译与 snapshot 运行。
- 输入 8 MiB、10000 声明、10000 实例、深度 64 的精确边界压力测试；当前只验证了无限展开提前失败。
- 生成标识符映射、跨 namespace/版本冲突、Unicode/转义、隐藏源图与公开 registry 图差异。
- 独立 review、完整 M4/M5 与发布验收。
