# 架构二：类型、值与注册表

状态：`draft-0.1`。行为约束以 [规范契约](../../spec/contract.md) 为准。以下数据结构是语言无关的逻辑模型；不是可以直接粘贴编译的 MoonBit API。

## 1. 四种身份必须分开

| 概念 | 用途 | 能否持久化 | 能否证明原生类型可转换 |
| --- | --- | --- | --- |
| `TypeKey` | 显式 schema 声明身份：namespace/name/schema_version | 可以，但没有自动迁移承诺 | 否 |
| `TypeRef` | 声明身份与闭合泛型实参的有序组合，或内建类型 | 可以作为未来格式的一部分；当前未定义 wire format | 否 |
| 显示名称 | 日志、UI、错误展示 | 可以，但不是唯一标识 | 否 |
| MoonBit 编译器中的 `T` | 检查 `Adapter[T]` 与源值匹配 | 不由框架导出 | 由编译器检查；无需框架 cast |

例如 `Named(example.model/Box@1, [Builtin(Int)])` 与 `Named(example.model/Box@1, [Builtin(String)])` 不同。包迁移而 schema 兼容时可以保留显式 namespace；两个源类型也可以自愿投影到同一个逻辑 schema。这不赋予两者原生赋值兼容性，适配器仍各自为 `Adapter[A]` 和 `Adapter[B]`。

因此不能提供 `registry.get[T](type_key)` 返回一个未知对象，也不能由 `TypeRef == expected` 推导任意原生 cast。registry 查询只返回描述符。

## 2. 类型图与泛型

```text
TypeKey     = Namespace × Name × PositiveSchemaVersion
TypeRef     = Builtin(BuiltinTag, ordered TypeRef arguments)
            | Named(TypeKey, ordered TypeRef arguments)

TypeDesc    = { ref, declaration_arity, kind, ordered public members }
FieldDesc   = { id, name, type_ref }
CaseDesc    = { id, name, payload: Unit | Tuple(types) | NamedFields(fields) }
```

TypeDesc 代表**具体实例**。schema 中允许 `Box[T]` 这样的模板，但 registry 中只能出现 `Box[Int]` 等闭合实例。生成器从显式 roots 求可达闭包，替换类型参数，生成各实例的描述符；首版不实现运行时 template instantiation。

同一 TypeKey 在整个注册表中必须具有一致的声明 arity、kind 和公开成员骨架，包括 ID、名称、顺序、payload 形式和位置参数数目。字段的实际 TypeRef 随实例替换而不同。runtime 能验证形状和一致性，不能证明描述符来自某个真实 MoonBit 声明，这正是显式接入的信任边界。

递归使用引用而非内嵌对象：`Node@1` 的 `next` 字段引用 `Option[Node@1]`。通过 worklist 和 visited 集合处理图，时间按已注册节点与引用边计，不反复展开已完成节点。`Grow[T] -> Grow[Array[T]]` 可能产生无限个不同闭合实例；生成器必须在超出类型实例预算时返回可解释错误。

内建类型区分标量和容器。标量描述符内置；`Array[Int]`、`Option[String]`、`Result[Int, String]` 的元数据由核心在 freeze 解析可达引用时构造，不能由业务注册覆盖。未出现于引用图中的容器不自动成为已注册类型。Map、Set、元组、Char、Byte、Bytes、UInt、UInt64、Float、函数和 FFI 资源暂不属于首版内建集合；后续可以扩展，不得静默用相近类型替代。enum 的 tuple payload 是分支形状，不等于承诺通用 Tuple 类型反射。

## 3. 注册表状态机

```mermaid
stateDiagram-v2
  [*] --> Open
  Open --> Open: add_batch 成功，整批提交
  Open --> Open: add_batch 失败，不改变内容
  Open --> Open: freeze 失败，保留可修复状态
  Open --> Frozen: freeze 成功
  Frozen --> Frozen: lookup
  Frozen --> Frozen: add 或再次 freeze 返回 RegistryFrozen
```

实现可以用类型区分 builder 和 frozen registry，再配合内部状态，或采用可失效 builder handle。无论语法如何，都必须实现上述可观察行为。freeze 不能一边返回失败、一边留下可查询的部分 registry。

建议算法：

1. **局部验证**：add_batch 仅收 Named 描述符；检查 key、声明 arity、kind、成员 ID／名称、顺序和局部 TypeRef 形状。enum 具名字段 ID 只在 case 内唯一。
2. **冲突检查**：按完整 TypeRef 查现存描述符和当前批次；结构相同幂等，结构不同整批拒绝。
3. **提交**：全部通过才将批次加入 Open builder。允许目标尚未注册的前向引用。
4. **冻结**：以全部已提交 Named 实例为根，在临时状态解析引用、按核心规则合成可达 Builtin 容器、检查 TypeKey 的 arity／kind／骨架一致性并实施图预算；成功后切换 Frozen。不另收 roots 参数，缺失 Named 描述符不能自动合成。
5. **查询**：返回封装描述符，成员集合复制或只读迭代；规范枚举按结构化 TypeRef 的固定次序输出。

TypeRef 结构比较是相等性的依据。缓存用 hash 必须在碰撞后进行完整比较。不要直接把调试字符串用作字典身份；若实现选择字符串索引，必须使用版本明确、无歧义的长度前缀编码，仍保留结构验证。

## 4. Value 是封装的有限树

```text
Value = opaque { type_ref, payload }
payload = Unit | Bool | Int | Int64 | Double | String
        | Struct(ordered FieldId × Value)
        | Enum(CaseId, Unit | Tuple(Value...) | NamedFields(FieldId × Value...))
        | Array(Value...) | None | Some(Value) | Ok(Value) | Err(Value)
```

这一模型有三项关键含义：

- 它不保存 `T`、原生对象地址或回调 getter；读取后不再接触源对象。
- 树中包含结构身份和稳定成员 ID；不是无类型 JSON。Int64、Double、枚举分支、Unit／None／错误等不会混为一种 JSON 表示。
- 对外不开放任意组合内部 enum／数组的构造入口。消费者通过查询和受控 walker 观察；构造由受校验的 builder 完成。

语言探针中公开的递归 enum 仅证明表示能力。实际库应使用私有表示和防御性复制，不能照搬探针的公开数组构造器。源数组、描述符成员数组、Value 内部数组、walk 返回的集合分别需要别名审查。取样期间调用方保证源对象不变；“分离快照”不暗示在并发／回调修改下仍有原子一致性。

每个节点包含 TypeRef，或内部使用等价的受控表示并对外能恢复完整 TypeRef。若为了节省内存将类型引用驻留到表中，局部索引不得变成持久身份或越界访问入口。

## 5. Typed adapter 不是擦除对象容器

逻辑接口：

```text
Adapter[T] {
  type_ref: TypeRef
  describe: () -> DescriptorBatch
  project: (T, SnapshotContext) -> Result[Value, ReflectError]
}

snapshot[T](Adapter[T], T, Registry, SnapshotLimits)
  -> Result[Value, ReflectError]
```

字段形式和函数签名须由 M1 决定。已运行的 MoonBit 语言探针证明泛型 struct 可保存 `(T) -> Result[...]` 函数字段，调用形式为 `(adapter.encode)(source)`；加预算上下文后的完整 API 仍须验证，不能把上述伪代码当作语言语法。

框架内置和生成适配器使用上下文提供的受控构造／递归操作，不能在无限遍历之后才做一次“结果大小检查”。`snapshot` 在返回前检查 TypeRef 和 payload 是否符合 registry，避免一个有 bug 的适配器悄悄生成错误结构。

框架无法证明自定义 `Adapter[User]` 没有故意用 `user.name` 填充 `email` 字段，也无法终止一个永不返回的自定义函数。API 保证类型边界和结果结构，不承诺沙箱化任意用户代码。

不在 MVP 内导出动态 adapter 查找表。对未知 `Value` 遍历无需取回 `T`；若以后需要根据 TypeRef 动态构造原生对象，应使用显式 factory 能力，并单独解决结果如何安全交还调用方的问题。

## 6. 通用查询与 walker

建议逻辑操作：

- `type_of(value)`、`kind_of(value)`、`lookup(registry, type_ref)`。
- `fields(desc)`、`cases(desc)`；返回声明顺序和稳定 ID。
- `get_field(value, field_id)`、`get_case(value)`、`get_index(value, index)`。
- `walk(value, visitor, traversal_limits)`；提供 enter/leave、路径与当前 TypeRef，按声明顺序或元素索引遍历。

walker 只访问快照。消费者不需要 schema 特定代码，也不需要将所有值转换成 String 才能消费。例如非空检查器可以对公开 String 节点验证文本，对 enum 报告已选 CaseId，对数组错误输出 `Field(3)/Index(2)`，而无需知道业务类型叫 User。

快照创建与反复 walk 是两个预算域。snapshot 预算限制从源对象取样；walker 自身也要能提前停止和限制访问数，避免消费者多次遍历被误当成同一次 snapshot 的剩余预算。中断与消费者回调错误的具体返回模型在 M1 固定。

## 7. 可见性与错误

MoonBit 的包可见性和框架的反射公开策略独立。适配器即便在定义包内可以访问字段，也只能投影显式允许的成员。第三方类型不能读取的字段需要由其定义方提供桥接函数，或仅使用已有公共 getter；不要生成非法访问后再试图绕过编译器。

未知字段与没有公开的字段均返回相同类别的公开查询失败，不暗示源对象是否真的存在该成员。未公开 enum 分支取样失败时也不能把隐藏名称放入错误路径。具体错误集合与路径规则以契约为准。

错误消息用于阅读，错误码与结构化路径用于程序处理。不要捕捉一切错误后返回空结构体、None 或默认值；那会让数据不完整看起来像合法快照。

## 8. 为后续写入和调用保留的边界

M6-W 可优先研究 typed patch／重建模型：从经过验证的编辑描述到 `T -> Result[T, Error]`，显式处理字段授权和全有或全无。是否支持原地写入、可变别名和源对象生命周期由独立 ADR 决定。

M6-C 可研究显式注册 callable：签名元数据、typed 参数转换、接收者与返回值适配、业务失败和异步语义均需独立定义。调用任意用户函数没有天然可实现的强制超时或撤销能力，不得用“执行限制”字样暗示提供沙箱。

若需要 live getter，可另做保留 `T` 的 typed visitor／lens，或经审查的对象句柄；不能把闭包 capture 的 live 行为悄悄混入快照 Value。
