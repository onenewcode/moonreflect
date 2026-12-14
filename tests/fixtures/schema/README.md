# M4 schema 解析与代码生成 fixture

本目录是 M4 严格解析、闭合实例与确定性代码生成的输入。当前生成器已实现 `--out`、`--check`、`moon fmt`、staging+backup 事务和独立 workspace consumer；崩溃/断电一致性与完整跨版本历史迁移仍未实现。

- `builtin.json` 使用空 declarations 与单个 `Array[Int]` 根。
- `minimal.json`：文档示例的 struct、泛型 `Box[T]` 与 `Box[Int]` root。
- `recursive.json`：`Node -> Option[Node]` 有限递归。
- `enum.json`：unit/tuple/named payload 及 `reflect=false` 隐藏分支。
- `generic-enum.json`：泛型 enum `Maybe[T]` 与 `Maybe[Int]` root。
- `invalid-unresolved.json`：缺失 Named 声明。
- `invalid-duplicate-key.json`：重复 JSON key。
- `infinite.json`：`Grow[T] -> Grow[Array[T]]` 无限实例展开，应在深度预算处失败。

执行：

```sh
moon -C tools/gen run src/cmd/main --target native -- \
  --schema ../../tests/fixtures/schema/minimal.json --validate
moon -C tools/dev run src/cmd/main --target native -- schema
moon -C tools/dev run src/cmd/main --target native -- generator
moon -C tools/dev run src/cmd/main --target native -- external-module
```

生成产物包括源类型、工厂、TypeRef/TypeDesc、adapter 和注册入口；本目录不直接提交生成产物。
