# M4 schema 解析与闭包校验 fixture

本目录是 M4 解析器检查点输入，不是已实现的生成器产物。

- `minimal.json`：文档示例的 struct、泛型 `Box[T]` 与 `Box[Int]` root。
- `recursive.json`：`Node -> Option[Node]` 有限递归。
- `enum.json`：unit/tuple/named payload 及 `reflect=false` 隐藏分支。
- `generic-enum.json`：泛型 enum `Maybe[T]` 与 `Maybe[Int]` root。
- `invalid-unresolved.json`：缺失 Named 声明。
- `invalid-duplicate-key.json`：重复 JSON key。
- `infinite.json`：`Grow[T] -> Grow[Array[T]]` 无限实例展开，应在深度预算处失败。

执行：

```sh
python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json --validate
python3 scripts/verify_schema.py
```

本检查点只验证严格解析、引用/arity、闭合实例与确定性 IR；MoonBit 源码生成、`--check` 漂移和原子写入尚未实现。
