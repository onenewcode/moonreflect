# moonreflect-gen（M4 检查点）

当前实现严格解析、闭合实例校验、确定性 MoonBit 源码生成与漂移检查。

```sh
python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json --validate

python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json \
  --emit-ir _build/schema/minimal.ir.json

python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json \
  --out examples/generated/minimal

python3 tools/moonreflect-gen/main.py \
  --schema spec/fixtures/m4-schema/minimal.json \
  --out examples/generated/minimal --check
```

`--schema` 可重复；多个文件合并为一个声明集合。`--validate` 打印声明/roots/闭合实例数量。`--emit-ir` 写规范化 JSON。`--out` 生成 `moon.pkg`、`types.generated.mbt`、`reflect.generated.mbt` 与 `moonreflect-manifest.json`，并在临时包中运行 `moon fmt`。`--check` 与 `--out` 同用，比较完整预期文件集合且不写文件。退出码 0 表示成功/一致，1 表示漂移，2 表示输入或生成错误。

预算：输入合计 8 MiB、声明 10000、闭合实例 10000、类型表达式/解析后 TypeRef 深度 64。输入顺序、JSON 对象 key 顺序和声明数组顺序不改变规范化 IR；字段/分支/tuple 顺序保留。

生成包使用 `core`、`registry`、`access`；隐藏成员保留在源类型中但不进入公开 descriptor/registry。多文件事务回滚、历史产物清理、独立发布模块与完整 M4/M5 验收尚未实现。不要把本工具当前输出当作 M4 已完成。
