# 显式 schema 格式草案

状态：`draft-0.1`；规划格式号 `1`，尚未发布。本文细化 [RF-GEN-01](contract.md)，在 M1 的类型生成原型通过后冻结。格式定义优先于示例；所有未知属性均拒绝。严格解析、引用/arity、源图/公开图闭合、MoonBit 源码生成、`--out`/`--check`、`moon fmt` 与生成包三后端消费者测试已在 M4 检查点实现；多文件事务回滚、独立发布模块与完整 M4/M5 验收尚未完成，见 [M4 交付记录](../docs/delivery/m4-plan.md)。这里的 JSON 是 moonreflect 自定义 schema，不是 JSON Schema 标准。

## 1. 文件结构

```json
{
  "format_version": 1,
  "namespace": "example.model",
  "declarations": [
    {
      "name": "User",
      "schema_version": 1,
      "parameters": [],
      "kind": "struct",
      "fields": [
        { "id": 1, "name": "id", "type": { "builtin": "Int" }, "reflect": true },
        { "id": 2, "name": "name", "type": { "builtin": "String" }, "reflect": true },
        { "id": 3, "name": "token", "type": { "builtin": "String" }, "reflect": false }
      ]
    },
    {
      "name": "Box",
      "schema_version": 1,
      "parameters": ["T"],
      "kind": "struct",
      "fields": [
        { "id": 1, "name": "value", "type": { "param": "T" }, "reflect": true }
      ]
    }
  ],
  "roots": [
    { "named": { "namespace": "example.model", "name": "User", "schema_version": 1 } },
    {
      "named": { "namespace": "example.model", "name": "Box", "schema_version": 1 },
      "args": [{ "builtin": "Int" }]
    }
  ]
}
```

顶层四个属性均必填。输入必须是 UTF-8 JSON 对象；不接受注释、重复 key、NaN／Infinity 字面值或额外尾逗号。`declarations`、`roots` 是数组；允许空 declarations 以只引用其他显式输入文件，roots 在整个输入集合中至少有一个。

namespace 按 [TypeKey 规则](contract.md) 校验。声明的 key 由本文件 namespace、name、schema_version 组合。所有显式 `--schema` 输入合为一个声明集合；同一 TypeKey 重复声明报错，即使文本相同。输入路径、对象 key 顺序和文件遍历顺序不参与类型身份。

## 2. 类型表达式

类型表达式严格属于下列一种形式：

| 形式 | 必需属性 | 可选属性 | 规则 |
| --- | --- | --- | --- |
| 内建 | `builtin` | `args` | tag 与 arity 以契约为准 |
| 命名声明 | `named` | `args` | named 对象完整包含 namespace/name/schema_version |
| 声明参数 | `param` | 无 | 只能引用当前声明 parameters 中的名称 |

`args` 缺省为 `[]`，有值时必须为类型表达式数组。不能同时有 builtin、named 和 param。root 中及其展开后的实例不能含未绑定 param。

例如 `Array[Option[T]]`：

```json
{ "builtin": "Array", "args": [{ "builtin": "Option", "args": [{ "param": "T" }] }] }
```

MVP 内建为 Unit、Bool、Int、Int64、Double、String、Array、Option、Result，参数数分别为 0、0、0、0、0、0、1、1、2。没有隐式 `Nullable` 或按字符串解析 `"Box<Int>"` 的捷径。所有未支持类型报 `UnsupportedType`。

## 3. 声明、字段和分支

声明必填 `name`、`schema_version`、`parameters`、`kind`。`kind` 为 `struct` 时还必填 `fields`（可以是空数组），且禁止 `cases`；为 `enum` 时还必填非空 `cases`，且禁止 `fields`。

- `schema_version`、FieldId、CaseId 均为 1..2147483647 的 JSON 整数，拒绝小数和 bool。
- parameters 是唯一名称数组，元素匹配 `[A-Z][A-Za-z0-9_]*`。参数只在本声明作用域生效。
- fields 数组元素包含 `id`、`name`、`type`，可选 `reflect`。字段 name 匹配 `[a-z][A-Za-z0-9_]*`；生成器还要拒绝锁定工具链的关键字。reflect 必须是 bool，缺省为 false。
- cases 数组至少有一项。每项包含 `id`、`name`、`payload`，可选 `reflect`。name 与声明 name 使用相同 token 规则；reflect 缺省 false。
- 同一结构体内、同一分支内的字段 ID／名称分别唯一；同一 enum 内的 CaseId／名称分别唯一。不同分支可重用局部 FieldId。
- 所有源字段都生成，只有 reflect=true 的字段进入反射投影。反射隐藏并不等于加密或源代码访问控制；原生包可见性仍由 MoonBit 类型定义决定。
- 首版生成的原生类型默认封装：字段或内部 repr 私有，公开类型、按源字段／分支参数构造的工厂、typed adapter 及注册入口。工厂可能需要由调用方传入隐藏字段，但不自动提供 getter／setter。enum 如无法直接隐藏分支构造器，可使用私有 enum repr 加公开封装类型，反射分支形状不随内部表示变化。具体语法在 M1 跨模块原型冻结。
- 隐藏 enum 分支也生成到源类型，但不进入 CaseDesc；该分支被取样时报 `ProjectionUnavailable`。公开分支中的隐藏字段不读取、不输出。

payload 的三种严格形式为：

```json
{ "kind": "unit" }
```

```json
{ "kind": "tuple", "items": [{ "builtin": "Int" }, { "builtin": "String" }] }
```

```json
{
  "kind": "named",
  "fields": [
    { "id": 1, "name": "message", "type": { "builtin": "String" }, "reflect": true }
  ]
}
```

tuple items 至少一项，位置即顺序，不支持逐项隐藏；若需要只投影部分 payload，应使用 named 形式或手写适配器。named 允许零个公开字段；unit 与空的 named payload 在反射形状上保持区别。

所有声明、字段和分支的源代码名称还必须通过 MoonBit 生成原型验证。一次生成输出到一个明确的消费者包目录，不按 namespace 隐式创建多个包；namespace 仍是 schema 身份。namespace／name／版本到源类型、工厂和辅助类型名称的确定性映射必须在 M1 固定，跨 namespace 或跨版本冲突须编码区分或在生成前明确拒绝。不能通过随机后缀掩盖冲突。

## 4. 递归、闭包和源代码依赖

生成器需要区分两个图：

1. **源类型图**：包含全部声明及全部字段／分支，包括隐藏成员。保证生成的 MoonBit 类型可编译；引用必须存在且 arity 正确。
2. **公开描述符图**：从 roots 按公开字段／分支及所有 TypeRef.args 边求闭合 TypeRef 集合。隐藏字段的类型不因该字段单独进入反射 registry；如果同时出现在 root 的泛型实参或其他公开引用中，仍然公开并必须注册。显式 root `Box[Secret]` 已经主动公开 Secret 的身份，不能以 Box 的所有字段均隐藏为由省略 Secret。

递归类型通过 TypeRef 边表示；从 roots 展开时使用完整实例 visited 集合。`Node -> Option[Node]` 的有限环合法；不断构造更深实参的 `Grow[T] -> Grow[Array[T]]` 在实例数／深度预算处报错。源类型图中无法由锁定 MoonBit 工具链表达的递归声明应在原型／编译验证中明确失败，不能只因 schema 可解析就宣布支持。

默认生成器限额建议：输入合计 8 MiB、声明 10000、闭合实例 10000、类型表达式深度 64；M1 以压力原型确认并固定。这些是开发工具预算，与运行时 snapshot 的节点和深度预算分开。

## 5. 确定性与兼容规则

- JSON 对象 key 顺序不具有语义。输入文件顺序、声明数组顺序、roots 数组顺序不改变规范输出；重复 root 幂等。
- fields／cases／tuple items 数组有顺序语义，不能通过按名称排序消除变化。
- 输出按完整 TypeKey 和 TypeRef 的固定结构化排序产生。摘要采用规范化语义输入，不能只散列原始 JSON 字节。
- schema_version 标识声明契约版本，与 format_version、生成器版本和 runtime API 版本独立。MVP 不自动判断两个不同 schema_version 可迁移，也不自动转换值。
- 已发布同一 TypeKey 的公开字段 ID、类型、顺序或分支语义发生变化，必须按兼容策略升级 schema_version；不能删除再复用同一 ID。仅反射隐藏源字段的变化仍需审阅原生 API 兼容性。
- format_version 不支持时拒绝，不猜测更高版本。未来注解、外部类型绑定、构造器或方法注册需显式扩展版本和验收场景，首版不接受任意字符串代码段。

本文件的 JSON 示例应在 M1 变成实际 fixture；本次仍是文档示例，没有声称通过生成器校验或 MoonBit 编译。
