# moonreflect-gen（M4 检查点）

当前实现严格解析与闭合实例校验，不生成 MoonBit 源码。

```sh
python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json --validate

python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json \
  --emit-ir _build/schema/minimal.ir.json
```

`--schema` 可重复；多个文件合并为一个声明集合。`--validate` 打印声明/roots/闭合实例数量。`--emit-ir` 写规范化 JSON，供后续生成器与测试使用。退出码 0 表示成功，2 表示输入或校验失败。

预算：输入合计 8 MiB、声明 10000、闭合实例 10000、类型表达式/解析后 TypeRef 深度 64。输入顺序、JSON 对象 key 顺序和声明数组顺序不改变规范化 IR；字段/分支/tuple 顺序保留。

尚未实现：`--out` 代码生成、`--check` 漂移比较、原子写入、生成包编译。不要把本工具当前输出当作 M4 已完成。
