# moonreflect 规范契约

版本：`draft-0.1`。状态：供 M1 实现验证的候选契约，尚未宣称完成冻结或符合性验收。更新日期：2026-12-08。

本文是实现、生成器和验收的单一规范来源。**MUST** 表示必需，**MUST NOT** 表示禁止，**SHOULD** 表示默认遵循、偏离时必须记录理由。API 名为逻辑名，具体 MoonBit 语法由 M1 编译原型确定；逻辑行为不得随语法选择改变。

## 1. 需求与阶段

| ID | 规范主题 | 最早交付 | MVP 必需 |
| --- | --- | --- | --- |
| RF-META-01 | 描述符与有限可递归类型图 | M2 | 是 |
| RF-ID-01 | schema 身份与具体泛型实例 | M1/M2 | 是 |
| RF-REG-01 | 原子注册、冲突检查与冻结 | M2 | 是 |
| RF-VAL-01 | typed adapter 与只读快照 | M3 | 是 |
| RF-VIS-01 | 显式公开投影 | M2/M3 | 是 |
| RF-GEN-01 | schema 生成与可重复构建 | M4 | 是 |
| RF-ERR-01 | 可匹配错误与路径 | M1 起 | 是 |
| RF-BE-01 | 逐后端符合性 | M5 | 是 |
| RF-SAFE-01 | 无任意 cast、布局依赖和隐藏反射 | M1 起 | 是 |
| RF-AGENT-01 | 契约变更、所有权与交接 | M0 起 | 是 |
| RF-MUT-01 | 原对象写入／重建的独立能力 | M6 | 否 |
| RF-CALL-01 | 动态调用的独立能力 | M6 | 否 |

阶段定义和责任人类别见[开发计划](../docs/architecture/04-agent-delivery-plan.md)。M2 是 metadata 子集，M5 才是含值反射和生成器的 MVP。M6 不阻塞 MVP 发布。

## 2. RF-ID-01：身份

- `TypeKey = { namespace, name, schema_version }` 标识一个逻辑 schema 声明，`schema_version` MUST 为正整数。namespace MUST 为显式字符串，不能从绝对路径或编译产物推断。
- `TypeRef = Builtin(tag, args) | Named(TypeKey, args)` 标识具体类型。`args` 是有序 `TypeRef` 列表，MUST 结构化比较，不得通过带分隔符的字符串拼接比较。
- `Builtin` 的命名空间 MUST 与 `Named` 分离。MVP 内建标签为 `Unit`、`Bool`、`Int`、`Int64`、`Double`、`String`、`Array`、`Option`、`Result`；前三种容器以外标签的参数数为零，`Array`／`Option` 为一，`Result` 为二。
- 首版身份 token 使用 ASCII：namespace 是点分非空段，各段匹配 `[a-z][a-z0-9_]*`；name 匹配 `[A-Z][A-Za-z0-9_]*`。显示文本可以为 Unicode，不能改变身份。生成器另行验证 MoonBit 标识符和关键字限制。
- `Named` 的参数个数 MUST 等于声明 arity；冻结注册表中的每个描述符 MUST 代表一个闭合实例。MVP 不提供未绑定类型变量的运行时操作。
- `TypeDesc.declaration_arity` MUST 显式保存声明参数个数。同一 TypeKey 不同实例的 declaration_arity、kind 与公开成员骨架 MUST 相同。骨架包含成员／分支 ID、名称、顺序、payload 形状与位置参数数目；具体字段 TypeRef 允许随参数替换变化。runtime MUST 检查这些一致性，生成器还 MUST 按声明正确替换参数。
- `TypeKey`、描述符相同、显示名称相同、内容摘要相同，均 MUST NOT 被用于将未知对象转为某个 MoonBit `T`。它们是 schema 身份，不是编译器 `TypeId` 或 cast 证明。
- TypeRef 的泛型 args 本身也是公开身份和类型图引用边。例如显式注册 `Box[Secret]` 已经主动暴露 Secret 的 schema 身份，并要求其描述符可解析；隐藏一个字段不会擦除同时出现在公开 root／args／其他公开字段中的身份。
- `Box[Int]` 与 `Box[String]`、不同 namespace、不同 schema_version MUST 不相等。源代码 `type alias` 不会自动产生新身份；要创建不同投影必须显式提供不同 key。
- 身份 MUST 不包含对象地址、链接顺序、后端、进程随机数或编译器私有布局信息。
- TypeKey／TypeRef 的公开表示 MUST 不暴露可变身份或参数集合；描述符进入 builder 前 MUST 封装或复制为受控值。调用方在 add_batch 之后修改其原始输入集合，不能改变已接收的声明。构造与验证必须有深度预算，不能接受循环可变 args 绕过有限 TypeRef 模型。

## 3. RF-META-01 / RF-VIS-01：描述符

- `TypeDesc` MUST 包含完整 `TypeRef`、kind 以及该实例公开的成员。MVP kind 为 scalar、struct、enum、array、option、result；只有 Named struct／enum 可由用户 schema 声明。
- `FieldDesc` MUST 包含正整数 `FieldId`、非空公开名称、字段 `TypeRef`、声明顺序。FieldId 在单个 struct 内或单个 enum case 的具名 payload 内唯一，不要求跨 case 唯一；路径通过 CaseId 消歧。`CaseDesc` 类似，CaseId 在单个 enum 内唯一，另带分支 payload 描述。分支可为空、位置参数或具名字段；单分支内位置与具名形式 MUST NOT 混用。
- 名称和 ID MUST 各自唯一；有序成员列表 MUST 保留声明顺序。enum 分支使用显式稳定 `CaseId`，MUST NOT 采用编译器 discriminant 或猜测布局。
- 仅显式 opt-in 成员 MUST 出现在元数据和快照中。私有源字段能否从适配器访问由 MoonBit 包边界决定，MUST NOT 通过 FFI 绕过；有访问权限也不等于自动允许反射公开。
- 字段／分支未 opt-in 与根本不存在时，对公开查询 MUST 使用同类 UnknownField／UnknownCase 错误，不泄漏隐藏成员的存在性。源 enum 落在未公开分支时，snapshot MUST 返回 `ProjectionUnavailable`，路径停在最近的公开父节点，不携带隐藏名称或 ID。
- 用于元数据引用的递归 MUST 是 `TypeRef` 边，不能通过无限内嵌描述符表示。有限互递归图和同一实例的自引用 MUST 可注册。
- M2 的 scalar／container 描述符 MUST 由核心提供，应用不得覆盖内建含义。FFI 资源、函数和其他未支持类型 MUST 在接入或生成阶段明确报错，不能自动降格为可读取的任意对象。
- 描述符和返回的集合 MUST 不允许调用者修改冻结注册表；实现可以返回不可变视图或防御性复制。

## 4. RF-REG-01：注册与冻结

逻辑操作为 `RegistryBuilder.add_batch(descriptors)`、`freeze()`、`Registry.lookup(type_ref)`。注册表不保存异构业务对象或任意反射值。`add_batch` 仅接收 Named 描述符；全部已提交实例均为 runtime 注册根，freeze 没有额外 roots 参数。生成器的 schema roots 用于决定输出哪些 Named 实例，与 runtime builder 的接口分开。

1. `add_batch` MUST 先验证整个批次的局部合法性和键冲突，再一次性提交；失败时 builder 与调用前一致。
2. 相同完整 `TypeRef`、相同规范化描述符的重复提交 MUST 幂等。相同 ref、不同 kind、字段、顺序、类型、arity 或公开投影 MUST 返回 `DescriptorConflict`，不能最后写入获胜。
3. builder 可暂存未解析引用以支持循环；`freeze` MUST 验证全部已提交实例及其引用存在、参数 arity 和同 key 声明骨架一致，并检查预算。未解析 Named 引用必须报错，不能自动生成业务描述符。内建标量始终由核心提供；可达 Builtin 容器的描述符由核心在临时冻结状态中按规则合成并纳入最终 registry，调用方不得注册或覆盖 Builtin。无关且未实例化的 Builtin 容器查询返回 UnknownType。
4. `freeze` 成功返回冻结 `Registry` 并使 builder 进入 Frozen；此后 add 或再次 freeze MUST 返回 `RegistryFrozen`。失败时 builder MUST 保持 Open 且可修复，不得产出部分可查询 registry。
5. `lookup` MUST 返回描述符或 `UnknownType`；冻结后无新增或更新 API。注册顺序 MUST 不影响可观察的规范化输出。
6. 循环类型图的验证 MUST 使用已访问集合；不断生成新泛型实例的无限展开 MUST 因明确预算或不支持的实例报错，不得挂死。

冻结图默认限额建议：描述符节点 10000、引用边 100000、单个 TypeRef 表达式深度 64；M1 压力原型确认后固定。内建描述符也计入节点和边预算。限制应在递归和提交前检查；失败状态遵循第 4 条。

规范化描述符比较 MUST 按结构进行，包括有序成员和完整 TypeRef，不能只比较哈希。可选摘要仅用于缓存和诊断。

## 5. RF-VAL-01：值与适配器

`Adapter[T]` 逻辑上包含对应的 `TypeRef`、描述符依赖，以及接受 `T` 和受控上下文的类型安全读取函数。M3 只要求 `snapshot`；`decode`、构造业务对象、修改和调用不属于其承诺。

- `snapshot(adapter, source, registry, limits)` MUST 返回 `Result[Value, ReflectError]`。typed 入口 MUST 保留 `T`，不得提供 `snapshot[T](unknown_object)` 之类任意 cast 入口。
- `Value` MUST 是封装的只读快照。每个节点 MUST 有 TypeRef，内部 payload 必须与该 TypeRef／描述符一致。
- payload 为标量、结构体字段值、已选 enum 分支及 payload、Array 元素、Option 的 None／Some、Result 的 Ok／Err。Unit 不是缺失字段，None 不是读取失败。
- 结构体快照 MUST 恰好包含描述符列出的公开字段；enum MUST 为一个已声明分支且 payload 完整。MVP 不允许“部分成功的结构体”或把缺失字段替换成 Unit。
- 源对象数组和嵌套数据 MUST 被递归取样，不得把源可变集合原样交给消费者。公开 API MUST 不暴露 Value 内部的可变集合或构造不一致节点的原始构造器。
- `get_field`、`get_case`、`get_index` 和 `walk` MUST 在不匹配 kind、字段／分支不存在和索引越界时返回明确错误。`get_field` 在 enum 的具名 payload 上是否使用同一函数，由 M1 确定签名；错误语义必须一致。
- 源数据取样完成后的修改 MUST 不影响快照；读取快照 MUST 无法改变源对象。共享子对象可复制多次，MVP 不保留 alias 或 object identity。
- snapshot 不承诺对取样期间源对象的并发／回调修改提供事务一致性；调用方 MUST 保证取样期间源数据不被修改。内置／生成适配器 MUST 无业务修改副作用，自定义适配器应遵守同一要求。
- 内置／生成适配器 MUST 在递归前检查深度，在分配／追加前检查节点和集合预算。框架 MUST 在向消费者返回结果前验证结构一致性。
- 默认限额建议：最大深度 64、节点总数 100000、单集合元素 10000、单字符串 UTF-8 字节数 1048576；M1 原型允许依据证据修订，但 MUST 在冻结前固定语义和默认值。调用者提供更严格限额时 MUST 生效。
- 深度定义为根为 0，子 Value 为父节点加一；enum 的 CaseId 和 payload 形状不额外计一个 Value 节点，payload 中每个 Value 是直接子节点，None／unit case 没有子节点。节点总数包含根和每个实际快照节点，复制共享子对象重复计数。String 长度按 UTF-8 字节计。达到限额仍允许，超过限额报错；CollectionLimit 限制单节点的重复子项数（数组元素、字段或位置参数），NodeLimit 限制全次取样累计。
- 无可靠对象身份 API 时，循环值 MUST 通过预算终止并返回 `LimitExceeded`；MUST NOT 承诺准确识别循环或保留图结构。用户自定义适配器中的无限循环／恶意分配不属于可自动约束范围。
- Double MUST 维持 MoonBit 的数值语义；NaN／Infinity 的快照读取不可被默认为规范 JSON 序列化。Int64 MUST 不经 JS Number 的有损中转；所有后端均测试大于 2^53 的值。

## 6. RF-ERR-01：失败语义

可预期错误 MUST 为可模式匹配的数据，不以 `panic`、`abort` 或仅文本消息表达。至少覆盖：

| 错误码 | 触发 |
| --- | --- |
| InvalidTypeKey / InvalidArity | 非法身份或类型参数数目 |
| InvalidDescriptor / DuplicateMember | 不合法描述符、重复成员 ID／名称 |
| DescriptorConflict / UnresolvedType | 注册冲突或冻结时引用缺失 |
| RegistryFrozen / UnknownType | 非法注册状态或查询缺失 |
| KindMismatch / TypeMismatch | 结构或类型不匹配 |
| UnknownField / UnknownCase / IndexOutOfBounds | 成员访问失败 |
| ProjectionUnavailable | 当前源值没有被允许的公开投影，例如隐藏枚举分支 |
| LimitExceeded | 深度、节点、集合、文本或类型图预算超限 |
| UnsupportedType / InvalidSchema | 不支持的源类型或生成输入 |

值错误 MUST 包含结构化路径，路径片段至少为 Field(FieldId)、Case(CaseId)、Index(Int)。schema 错误 MUST 包含输入文件相对路径和 schema 内路径；未知的源行号不得伪造。消息可改进，错误码和路径语义属于契约。诊断 MUST 不默认附带完整源值、秘密字段或绝对用户路径。

## 7. RF-GEN-01：代码生成

- M4 MUST 提供显式 JSON schema 输入和确定性生成器；输入细则见 [schema 格式](schema-format.md)。首版默认生成 schema 自有的 MoonBit 类型、描述符、typed adapter 和显式注册函数；既有类型由手写适配接入。生成类型默认原生封装：内部字段／repr 为 private，对外提供公开类型、显式工厂、adapter 和注册入口，不自动公开 getter／setter。M1 MUST 通过独立外部模块 import 的原型冻结具体可见性语法；不得为了让测试编译直接改成公开全部字段。
- MUST NOT 承诺编译器原生自定义 derive、解析 `.mi` 私有格式，或仅靠 `.mbti` 恢复私有结构、属性与 getter。
- schema 必须严格校验版本、未知字段、重复 JSON key、重复成员、泛型 arity、循环依赖和生成标识符冲突。合法递归不能因有环而被一律拒绝；无限实例展开须有上限。
- 生成输入 MUST 显式列出反射公开字段。生成器不得隐式枚举本地文件系统或扫描外部依赖以增加暴露面。
- 相同 schema 语义、生成器版本及配置 MUST 产生逐字节相同文件。schema 对象键顺序和输入文件遍历顺序不得改变输出；成员数组顺序有语义，必须保留。
- MUST 提供 `--check` 的无修改漂移检查，以及仅处理本工具所有文件的原子写入机制。失败不得留下半份文件，不得删除未纳入生成清单的业务代码。
- 生成文件 SHOULD 提交版本库，普通消费 `moon build` 不应隐式执行网络下载或 Python。完整再生成需要 Python 3.11+，该构建依赖在发布说明列明。
- fixture MUST 包含正例、反例、期望生成文件和期望诊断；M4 前不得将计划文件当作已存在命令执行。

## 8. RF-BE-01 / RF-SAFE-01：后端与边界

- MVP 发布 MUST 分别给出 `wasm-gc`、`js`、`native` 的完整支持证据或明确减少支持范围的 ADR；不能用 `--target all` 的单行结果取代矩阵。
- 核心运行时 MUST 不依赖 FFI、原始指针、运行时布局、动态求值、编译器内部 AST 或任意 unchecked cast。新增此类依赖必须作为新架构提案，不能伪装为内部优化。
- 生成器可以依赖宿主工具；运行时依赖与开发期依赖 MUST 分开记录。
- 跨后端结果 MUST 比较类型身份、成员顺序、错误码／路径和规范快照展示；性能、栈信息与内部布局不要求相同。

## 9. RF-AGENT-01：变更与验收

每个任务 MUST 指明对应需求 ID、输入契约、可编辑文件、禁止改动文件、验证命令和交接证据。涉及公共 API、错误语义、schema 或版本的变更 MUST 先更新规范／ADR，经独立审阅后再同步实现和 fixture。不得用更新 golden 的方式自动接受新行为。

M6 写入、调用各自需要独立 ADR 和需求细化，未完成前不导出假实现、不返回占位成功，也不计入 MVP 已具备能力。

## 10. M1 分批实现记录

首批身份 API 细化（2026-12-08，独立 contract_review agent 已审核通过，任务 M1-REVIEW）：不改变第 2 节身份语义，尚不冻结整个 M1。

- `core` 包提供 opaque `TypeKey` 与 `TypeRef`，仅通过返回 `Result` 的工厂构造；BuiltinTag、ErrorCode、PathSegment 为可匹配 enum，ReflectError 封装错误码与防御性复制的路径。错误不承载源值或隐藏成员名称。
- TypeKey 的三个只读查询返回 namespace、name、schema_version。TypeRef 提供 Builtin/Named 工厂、tag/key 查询及复制的 args；结构相等通过 Eq，不能用于恢复宿主对象。
- TypeRef 工厂固定表达式最大深度 64：根深度为 0，叶深度为 0；子参数增加一。合法子引用本身为不可变已验证值；在复制输入 args 之前检查单层参数数量和子引用深度，超出返回 LimitExceeded。Named 的声明 arity 由 M2 注册表验证，首批工厂不推断声明。
- Named 的单层参数集合上限为 10000，防止接收无界 args；Builtin 参数数按第 2 节。后续图预算还须累计全部边，不能因单层检查而免除。
- 对外数组均为新数组；其元素只包含不可变 opaque 身份或不可变路径片段。允许调用方修改查询返回数组，不能影响原值。

完整 M1 的其余默认预算、Value/Adapter/walker 和生成可见性边界仍需原型证据与独立审核，未宣称已经实现。

身份子集资源补充（2026-12-08，独立 contract_review agent 已审核通过，任务 M1-REVIEW）：TypeRef 工厂的单次规范化还 MUST 限制最终结构去重 DAG 为最多 10000 节点、100000 条参数边（包含根）。为限制重复共享输入的归并成本，在任何归并/复制前先检查本次工作预算：`1 + args.length + Σ(arg.canonical_node_count + arg.canonical_edge_count)` MUST 不超过 1000000。求和使用剩余额度扣减，不能整数溢出；这里的 DAG 是结构化实现模型，不依赖对象地址，重复参数按每次输入出现累计工作。恰好达到允许，超过返回 LimitExceeded，失败不产出身份。内部追加新规范节点/边前检查最终图预算，不能先无界构建再检查。以上工厂预算独立于 M2 注册表全图预算；Eq 使用结构化规范表示比较，不展开共享参数为指数树。

### M1/M2 描述符接口细化

实施状态：独立 contract_review 审核通过（2026-12-08），仅描述符子集。对应 RF-META-01 / RF-ID-01 / RF-VIS-01 / RF-ERR-01。

- `core` 新增 opaque `FieldDesc`、`CaseDesc`、`TypeDesc`、`CasePayload`。工厂均防御性复制数组，查询集合返回复制；子元素为不可变 opaque 对象。结构 Eq 包含完整身份、有序成员与 payload 形式。
- `FieldDesc::new(id, name, type_ref)` 验证正 id 和非空名称；描述符公开名称允许 Unicode，生成器名称限制独立生效。声明顺序由数组位置表示，不另收可能矛盾的 order 数字。
- `CasePayload` 用 `unit()`、`tuple(items)`、`named(fields)` 构造；tuple 至少一项，named 允许空，unit 与空 named/tuple 明确区分，空 tuple 返回 InvalidDescriptor。named 验证当前 case 内 FieldId 与名称分别唯一。`CaseDesc::new(id,name,payload)` 验证正 id 与非空名称。
- `TypeDesc::structure(ref,declaration_arity,fields)` 与 `enumeration(ref,declaration_arity,cases)` 仅接收 Named，验证非负 arity 等于 ref 实参数量，分别验证当前 struct 字段或 enum 分支的 ID/名称唯一。公开 enum 投影可含零个 case（源 enum 的所有 case 都隐藏），源 schema 的 cases 仍须非空；不得添加虚假公开分支。
- `TypeDesc::builtin(ref)` 仅接收 Builtin，从 tag 产生 scalar/array/option/result 的固定 kind，不接收应用提供的成员。内建 declaration_arity 为 scalar=0、Array/Option=1、Result=2。该公开工厂仅建立核心定义的描述符；M2 builder 仍 MUST 拒绝提交任何 Builtin。
- `TypeKind` 和 `PayloadKind` 为可匹配 enum。各描述符提供身份、arity、kind、成员查询；fields/cases/items 对不适用形状返回 KindMismatch，不把错误形状静默解释成空集合。成员按 ID 查询缺失用 UnknownField/UnknownCase，隐藏成员不可区分。此处只查询元数据，Value 查询仍在后续实现。
- 任一描述符单成员集合最大 10000；工厂在复制/逐成员处理前检查长度，超出 LimitExceeded。enum 每 case 独立验证成员作用域。最终注册表累计节点/边预算仍由 M2 验证，不因单描述符验证而免除。相同集合中重复 ID 或名称返回 DuplicateMember；身份形状错误返回 InvalidDescriptor，arity 错误返回 InvalidArity。
- `lookup_field` 仅用于 struct 或 named CasePayload；TypeDesc enum 的字段查询返回 KindMismatch。`lookup_case` 仅用于 enum。此细化不冻结未来 Value 查询签名，也不宣称 registry 已存在。

描述符错误优先级：含集合的工厂首先检查集合长度（超长统一 LimitExceeded），再检查 ref 形状（InvalidDescriptor）、declaration_arity（InvalidArity），最后按声明顺序检查成员唯一性（DuplicateMember）。FieldDesc/CaseDesc 工厂先验证 id 再 name（均 InvalidDescriptor）。lookup_field/lookup_case 对负数或零 ID 同其他不存在 ID 返回 UnknownField/UnknownCase；不适用形状仍先返回 KindMismatch。

### 注册表编译边界与 M2 实施细化

状态：独立 review agent 审核通过（2026-12-08；见 docs/delivery/m1-review.md），允许实施本批，尚非完整 M2 验收。关联 RF-REG-01 / RF-META-01 / RF-ID-01 / RF-VIS-01 / RF-ERR-01。本批为 registry 可运行边界，不替代 M1 中 Value/Adapter/walker/生成可见性未完成项；完整 M2 签收仍须完成所有前置门。

- 独立 `registry` 包仅依赖 `core`。opaque `RegistryBuilder::new()` 使用默认图预算；`with_limits(GraphLimits)` 接受更严格预算。opaque `GraphLimits::new(max_nodes,max_edges)` 返回 Result，两个参数均须非负且不超过默认值，否则 LimitExceeded。默认节点 10000、边 100000；TypeRef 深度固定64。`RegistryBuilder::add_batch(Array[TypeDesc]) -> Result[Unit,ReflectError]`、`freeze() -> Result[Registry,ReflectError]`。冻结 Registry 只有 lookup 和复制的 descriptors 查询，不包含任意宿主对象。
- 任一 add_batch 输入集合最多10000项，首先检查 Frozen，再检查输入长度，再按输入顺序逐项执行 Named 检查（否则 InvalidDescriptor）→同完整 ref 冲突（DescriptorConflict）→同 key 声明 arity（InvalidArity）→骨架（DescriptorConflict）→预算检查；完成当前项后才处理下一项，不是全批按检查类别分阶段扫描。相同描述符重复幂等；批次失败不改变 builder，含批次内部先后冲突。全部唯一 Named 根数不得超过 max_nodes；已提交 Named 根的直接边合计不得超过 max_edges（定义同下文），幂等项不重复计数。限额在暂存新项之前检查，超过 LimitExceeded；扫描 enum payload 时逐集合检查剩余额度，不得先收集全部边再检查。更低预算不会改变单次输入10000上限；输入数组不保留可变别名。由于 add 只接收已验证不可变描述符，不重复猜测源语言布局。
- 冻结首先检查 Frozen。临时图包含六个核心 scalar（Unit/Bool/Int/Int64/Double/String）和全部已提交 Named 根；Builtin 容器仅沿公开边按需合成。所有实际描述符计节点，包括始终存在的六个 scalar。空 builder 可 freeze；若 max_nodes<6 则 LimitExceeded，失败仍 Open。Named arity 必须匹配引用实参数量；同 key 已有其他实例却 arity 不符时返回 InvalidArity，否则缺失完整 Named 实例返回 UnresolvedType，禁止自动实例化 Named。
- 引用边精确定义为每个描述符自身 TypeRef 的直接 args，以及每个公开 struct 字段、enum tuple 项或 named 字段的 TypeRef；重复边按出现次数计数。args 中的嵌套引用在对应目标描述符被访问时继续计边，visited 按完整 TypeRef 去重。CaseId 和 unit/空 named payload 不计边。检查预算在追加节点/边或处理下一级引用之前进行；不能先展开整图再检查。所有已提交实例均为根，没有额外 roots 参数。
- 同 key 跨实例的 arity、kind、公开成员骨架在 add_batch 原子提交前检查，并在 freeze 复核；arity 不一致为 InvalidArity，其余骨架不一致为 DescriptorConflict。骨架包含有序字段/分支 ID 与名称、payload 形式、tuple 长度、有序 named 字段；不比较替换后的字段 TypeRef。检查不得把 Unit 与空 named 合并。
- 冻结失败不改变 builder，可通过后续 add_batch 补全缺失引用后再 freeze；没有 remove/replace 接口，已提交冲突骨架或无法满足预算时应创建新 builder。冻结成功后 builder 的所有别名都进入 Frozen，后续 add（包括空批次）或 freeze 返回 RegistryFrozen。
- `Registry::descriptors()` 按结构排序，返回复制数组。固定次序为 Builtin 在 Named 前；Builtin tag 顺序 Unit、Bool、Int、Int64、Double、String、Array、Option、Result；Named 按 namespace、name 的 ASCII 字典序及 schema_version 数值序；同标签/key 的 args 递归字典序，前缀短者先。排序与相等均不得使用有歧义拼接或哈希代替结构比较，也不得指数展开共享 TypeRef。lookup 缺失完整 ref 返回 UnknownType。
- 冻结过程不保证同时存在多个不同非法条件时的错误先后（Frozen 除外）；任何失败均保持 Open，诊断不带源值或隐藏名称，元数据错误路径为空。单一失败原因的类别及上述 add_batch 优先级属于契约。默认图预算须通过精确边界及压力测试后才记为本批已验证；不得用“CLI可编译”代替预算证据。

索引支持细化：`core.TypeRef` 新增 Hash trait，输入为已有结构化 canonical DAG。哈希仅供 Map 加速，冲突必须继续用完整 Eq 检查；数值不属于稳定身份或持久化协议，不承诺跨进程/后端一致。注册表使用结构键索引而非 Debug 字符串；canonical表示与公开args仍保持封装。

### Value 标量编译边界（M1-VAL-SCALAR）

状态：候选，须独立审核后实施。关联 RF-VAL-01/RF-ERR-01/RF-SAFE-01/RF-BE-01。此批只建立 core 中 Value 的标量表示与查询，不代表 snapshot、Adapter、集合快照或 M3 已完成；其余 Value 构造与受控编码另批细化。

- `core.Value` 为 opaque，不保存源对象或回调，不导出原始 payload 构造器。`Value::unit()`、`bool(Bool)`、`int(Int)`、`int64(Int64)`、`double(Double)` 返回 Value；`Value::string(String)` 返回 Result[Value,ReflectError]。这些是受控的内建标量工厂，不接受调用者提供的 TypeRef，因而不能伪造 Named 或容器节点。
- `type_ref()` 返回相应零参数 Builtin 身份，`kind()` 返回 Scalar。`as_unit/as_bool/as_int/as_int64/as_double/as_string` 返回 Result；正确标签返回原 MoonBit 值，错误标量标签返回 TypeMismatch，未来对非标量调用返回 KindMismatch。本批查询错误路径为空。无公共 Eq 或字符串序列化承诺；Double 保持 NaN、正负 Infinity、负零语义，Int64 不能经 Double 中转。
- String 是语言不可变值，可直接保存；不能把可变 bytes 或 ArrayView 作为字符串表示泄漏。构造固定最大 UTF-8 字节数1048576，恰好达到允许，超出返回 LimitExceeded。在复制或分配任何编码缓冲前逐字符检查剩余额度，禁止先完整编码再检查。按Unicode码点宽度1/2/3/4计数；MoonBit String 中孤立UTF-16 surrogate按替换字符宽度3计预算，读取保留原语言字符串。本项不引入文本序列化协议。
- 标量本身只有一个节点、深度0；这些工厂不是 snapshot 入口。后续 snapshot 必须在编码前实施调用者更严格的总节点、深度、集合和文本限额，并在返回前按 registry 验证，不能因为 Value 已构造就跳过预算。core 继续不依赖 registry。
- 必需证据：独立公共消费者的六标量及错误标签、大于2^53的Int64、NaN/Infinity/负零、Unicode和精确UTF-8边界、opaque负例；三后端debug/release运行及接口基线。不得用本批通过证明可变对象隔离或 typed Adapter 安全。

### 复合 Value 受控构造与查询（M1-VAL-COMPOSITE）

状态：候选，独立审核后实施。关联RF-VAL-01/RF-VIS-01/RF-ERR-01/RF-SAFE-01。依赖已实现的标量Value，不改变标量语义；此批建立手写/生成adapter共同使用的不可变目标表示，不替代带源类型参数的snapshot入口及其前置预算。

- Value继续opaque，内部只保存已验证的TypeRef、不可变描述符/Value及复制的集合，不能保存业务源对象或回调。core不依赖registry。受控工厂全部返回Result[Value,ReflectError]：`structure(TypeDesc,Array[(Int,Value)])`；`enum_unit(TypeDesc,case_id)`、`enum_tuple(TypeDesc,case_id,Array[Value])`、`enum_named(TypeDesc,case_id,Array[(Int,Value)])`；`array(TypeRef,Array[Value])`；`none(TypeRef)`、`some(TypeRef,Value)`；`ok(TypeRef,Value)`、`err(TypeRef,Value)`。容器TypeRef必须为对应Builtin标签，Named只通过struct/enum描述符构造。所有字段值必须按描述符声明顺序恰好完整提供；不能省略、重复、添加或重排。enum unit/tuple/named形状严格区分，包括unit与空named。
- 工厂优先级：首先检查直接输入集合长度>10000（LimitExceeded，空路径），然后检查描述符/容器kind（KindMismatch，空路径），enum再查公开CaseId（UnknownCase，空路径），随后检查payload形状与数量/字段ID序列（TypeMismatch，struct/容器为空路径，已选enum一律Case(id)路径），再按声明顺序逐child检查完整TypeRef、深度、剩余节点预算，之后才处理下一个child。TypeRef不匹配返回TypeMismatch并指向该child；深度、节点预算超限返回LimitExceeded并指向该child。检查顺序为TypeRef、深度、节点数。child身份/预算路径为Field(id)、Index(i)、Case(id)/Field(id)、Case(id)/Index(i)；Option/Result子值路径Index(0)。工厂缺失/多余/乱序字段统一TypeMismatch，不输出源字段名称，不能先无界遍历。
- 所有已完成Value固定兜底限额：根深度0、最大深度64、逻辑节点总数100000（含根）、单节点重复子项最多10000、每字符串1048576 UTF-8字节。CaseId和payload wrapper不另计节点；None及unit case只有根，Some/Ok/Err各一个直接child。共享的不可变Value可在内部复用，但每个出现位置都累计其完整逻辑子树节点数。Value缓存子树节点数与深度；构造父节点用缓存和剩余额度扣减，在复制集合/构造父节点前检查，不得重新递归展开共享子树计算预算。child深度64放入父节点必须拒绝，达到允许、超过LimitExceeded；累计节点/深度失败路径为该child的路径。工厂不接受循环Value输入，因为没有公开原始repr或事后修改入口。
- `type_ref()`与`kind()`覆盖全部形状；标量读取对非Scalar返回KindMismatch，错误标量标签仍TypeMismatch。新增`node_count()`、`depth()`只读查询，反映逻辑树指标。`fields()`返回struct或当前enum named payload的复制Array[(Int,Value)]；`items()`返回Array或当前enum tuple的复制Array[Value]；其他形状返回KindMismatch（空路径）。`get_field(id)`适用于上述fields形状，不存在（含非正id）为UnknownField，路径Field(id)，enum named前加Case(已选id)；不适用形状KindMismatch空路径。`get_index(i)`类似，越界IndexOutOfBounds，路径Index(i)，enum tuple前加Case(已选id)。`case_id() -> Result[Int,ReflectError]`仅enum成功；其他kind返回KindMismatch空路径。`get_case(id) -> Result[Value,ReflectError]`仅enum，在匹配已选id时返回同一不可变Value，否则UnknownCase且路径Case(id)，不区分未选中、隐藏与不存在分支。`as_option()`仅Option返回Result[Value?,ReflectError]；`as_result()`仅Result返回Result[Result[Value,Value],ReflectError]；不适用形状均KindMismatch空路径。
- 上述路径均相对当前构造/查询根，不保留业务对象的绝对来源路径。返回集合复制且元素只含不可变Value，因此内层查询也不能取得可变别名。最终snapshot仍必须在调用编码器/递归/追加前检查更严格会话预算，并逐节点对冻结registry验证完整描述符一致性；仅工厂局部合法不证明与某个registry匹配，也不证明业务源字段的投影正确。
- 验收必须覆盖所有payload、空集合、泛型/递归身份、完整字段/形状/类型拒绝和错误路径、隐藏/不存在查询同类错误、所有输入与返回集合的二维隔离、默认depth64/65、nodes100000/100001、collection10000/10001、共享子树重复计数及指数增长提前拒绝、全标量回归和opaque负例。三后端debug/release证据，未实现snapshot/adapter/walker保持NOT RUN。

### typed Adapter 与只读快照（M3-SNAPSHOT，候选）

状态：候选，须独立审核后实施。关联 RF-VAL-01/RF-VIS-01/RF-ERR-01/RF-SAFE-01/RF-BE-01。依赖已实现的标量与复合 Value（bfdcbc9 之后的 core Value 批次）。本节冻结逻辑语义与资源语义；具体 MoonBit 语法、模块路径和函数名由实现批次在编译原型后提交契约修订，不得在实现后倒填本节。

语言事实（2026-12-09 锁定工具链 `moon 0.1.20261207`、`moonc v1.0.0-rc2+ca74ebe6d`，三后端实测；`SnapshotContext` 等类型名仅用于表述调用形状，不是冻结标识符）：

1. 泛型 struct 可保存 `(T, SnapshotContext) -> Result[Value, ReflectError]` 函数值字段并由框架调用；函数值字段 MUST 以 `(adapter.encode)(source, context)` 形式调用，写成 `adapter.encode(source, context)` 在本工具链报 `E4015`。
2. struct 赋值、结构体字段持有的数组、数组绑定赋值与数组字面量元素均保留可变别名；`ArrayView` 与 `ReadOnlyArray::from_array` 不冻结底层或嵌套元素，`Array::copy()` 是实测有效的顶层隔离手段。因此预算上下文 MUST 以 opaque 类型（非 `pub` 类型或 `priv` 字段）加只读/受控方法暴露，不得把可变计数字段直接交给适配器。
3. walker 回调可在任意节点返回错误并立即终止遍历（终止后不再访问后续节点），其预算与 snapshot 预算相互独立。
4. `--deny-warn` 会把 `unused_mut`（`E0015`）、`unused_field`（`E0007`）与 `missing_priv`（`E0004`，类型未出现在本包公开签名中）当作错误。

实现约束：实现与测试 MUST 避免未使用可变性与未使用字段；受控上下文类型的每个私有字段 MUST 在定义包内存在读取点，否则 `--deny-warn` 下的 `unused_field` 会拒绝编译——这是实现约束，不构成对外可见性放宽。

- `Adapter[T]` MUST 保留宿主类型参数 `T`，逻辑上包含对应 `TypeRef`、描述符依赖与接受 `T` 和受控上下文的读取函数。框架 MUST NOT 提供 `snapshot[T](unknown)`、`snapshot(type_ref, unknown)` 或任何以 `TypeRef`/`TypeKey`/描述符/摘要作为类型证明的入口；`TypeKey` 不是 cast 证明。`T` 只由调用点编译器检查。
- 快照入口 `snapshot(adapter, source, registry, limits)` MUST 返回 `Result[Value, ReflectError]`。`source` 在入口处是 `T`，`registry` 是冻结 `Registry`，`limits` 是本次取样的会话限额；`limits` MUST 只能收紧：各值不得超过第 10 节已冻结的“已完成 Value 固定兜底限额”（深度 64／逻辑节点 100000／单节点重复子项 10000／每字符串 1048576 UTF-8 字节），不得放宽。core MUST 继续不依赖 registry；registry 依赖由 `access` 层承担。
- 会话预算 MUST 在递归前与分配前检查：深度在进入子节点前检查，节点总数在创建/追加节点前检查，单节点重复子项数（数组元素、字段、位置参数）在复制该集合前检查，字符串 UTF-8 字节预算在构造字符串节点前逐字符检查剩余额度。达到限额允许、超过限额返回 `LimitExceeded`；失败 MUST NOT 返回部分快照。循环源值 MUST 由同一预算终止为 `LimitExceeded`，MUST NOT 承诺精确识别循环或保留图结构。会话预算超限的路径 MUST 指向本次取样中触达限额的节点（沿用第 10 节复合 Value 段的 `Field(id)`/`Case(id)`/`Index(i)` 相对路径规则）；若限额在 snapshot 根自身触达，路径为空。会话预算与第 10 节工厂固定限额使用同一错误码 `LimitExceeded`，实现 MUST NOT 依赖错误路径区分二者，测试 MUST 分别以“调用者限额先触达”与“固定兜底先触达”两类 fixture 观察。
- 深度与节点计数沿用第 5 节定义：根深度 0、子节点加一；CaseId 与 payload wrapper 不额外计节点；共享子对象每个出现位置累计完整逻辑子树节点数；字符串按 UTF-8 字节计。snapshot 的会话预算独立于已完成 Value 的固定兜底限额：两者都生效，先触达者报错。
- 适配器 MUST 只投影显式 opt-in 的公开成员。结构体快照 MUST 恰好包含描述符列出的公开字段，enum MUST 为一个已声明公开分支且 payload 完整；MUST NOT 产生部分成功的结构体或以 Unit 填补缺失字段。源值落在未公开分支时 MUST 返回 `ProjectionUnavailable`，路径停在最近的公开父节点，且 MUST NOT 携带隐藏名称或 ID。私有源字段 MUST NOT 通过 FFI、包边界绕过或编译器私有布局读取。
- 源对象数组与嵌套数据 MUST 被递归取样；公开 API MUST NOT 把源可变集合、ArrayView 或只复制顶层的集合交给消费者。取样完成后修改源对象 MUST NOT 影响快照；读取或修改快照查询返回的集合 MUST NOT 影响快照内部值或源对象。MVP 不保留 alias 或 object identity。snapshot MUST NOT 保存源对象、闭包捕获的源对象或回调 getter：Value 构造完成后不再接触源对象。内置/生成适配器 MUST 无业务修改副作用。
- snapshot 不承诺取样期间源对象的并发或回调修改下的一致性；调用方 MUST 保证取样期间源数据不被修改。文档与示例 MUST 写明该前提，MUST NOT 把取样后的隔离测试表述为线程安全证据。
- 框架 MUST 在向消费者返回结果前逐节点验证结构一致性：每个节点的 `TypeRef` MUST 可在冻结 `registry` 中解析为描述符，节点 kind、字段 ID 序列、enum 已选 CaseId 与 payload 形状、容器元素/Option/Result 子值的 `TypeRef` MUST 与该描述符完全一致。验证 MUST 使用结构化 visited/路径而非无限展开共享子树，预算超限按 `LimitExceeded` 终止。仅工厂局部合法 MUST NOT 被当作与某 registry 匹配或业务源字段投影正确的证明。
- 适配器返回的错误 MUST 转换为 `ReflectError`：错误码与结构化路径遵循第 6 节，路径相对本次 snapshot 根，由外层累积 `Field(id)`/`Case(id)`/`Index(i)`；MUST NOT 把源值、隐藏成员名称或绝对用户路径放入诊断，MUST NOT 用 `panic`/`abort` 表达可预期失败。框架无法约束的自定义适配器无限循环或恶意分配不属于承诺范围，文档 MUST 明确该边界。
- 通用 walker MUST 只访问已完成的 `Value`，MUST NOT 接触源对象；遍历顺序为声明顺序或元素索引，并提供 enter/leave、当前 `TypeRef` 与相对路径。walker MUST 使用独立于 snapshot 的预算域（访问数与深度），MUST 支持消费者回调错误提前停止并返回可区分的结果；walker 自身预算超限 MUST 返回 `LimitExceeded`（路径为当前访问路径），并与消费者回调错误在返回类型上可区分。`get_field`、`get_case`、`get_index` 与 walker 在 kind 不匹配、成员不存在、索引越界时 MUST 返回明确错误，语义与复合 Value 批次一致。新增注册类型 MUST NOT 需要修改通用 walker。
- 必需证据：独立公共消费者包（不依赖白盒访问）覆盖 struct/enum unit、tuple、named、Array、Option、Result、泛型实例与合法递归类型；源数组与二维嵌套数组取样后修改源不影响快照；查询返回集合的修改不影响快照内部与源；共享子对象不保留 alias；调用者更严格限额的精确边界（深度、节点、集合、文本）与超限失败无部分结果，以及“调用者限额先触达”与“固定兜底先触达”两类观察；循环源值按预算终止；未公开分支 `ProjectionUnavailable` 且路径不含隐藏名称/ID，并扫描完整失败输出确认私有哨兵值不出现；`TypeRef` 与 registry 不一致、字段/分支/索引错误、错误 `Adapter[T]` 输入、同形不同名类型混用均失败；snapshot 后逐节点 registry 验证的拒绝案例；本阶段新增错误码（`ProjectionUnavailable`、`UnsupportedType`）各至少一个黑盒 fixture；walker 提前停止、独立预算域，以及通用 inspector 仅以公开 API 遍历 Value 并报告字段路径与 `TypeRef`。compile-fail fixture MUST 覆盖可执行的三类拒绝：`Adapter[T]` 参数类型不匹配（`E4014`）、同形不同名类型混用（`E4014`）、外部包用结构体字面量伪造 `Adapter[T]`（`E4036`/`E4033`），并保留既有 Value 私有表示负例（`E4028`）与外部包访问私有源字段（`E4091`）。三后端 debug/release 证据；未实现的生成器、写入与调用保持 NOT RUN。

实现记录（2026-12-09，实现完成，待独立实现复审）：新增 `access` 包承担 `core`＋`registry` 依赖。预算原语为并发引入的 `access.SnapshotLimits` 与 `access.SnapshotContext`（`limits.mbt`）；adapter 使用路径感知的 opaque `access.SnapshotSession`。实际公共语法为 `access.Adapter[T]::new(type_ref, encode)`、`access.snapshot(adapter, source, registry, limits)`、`access.SnapshotLimits::new/default`、`access.SnapshotSession` 的受控构造方法与 `access.walk(value, visitor, limits) -> WalkOutcome`。`SnapshotSession::field/case/index` 只累积相对路径；递归进入子值 MUST 使用 `SnapshotSession::descend`，其在递归前检查会话深度并返回 `Result`。`Case` 只累积路径，不额外增加深度。`WalkOutcome` 以 `VisitorError` 与 `WalkerError` 区分消费者回调错误和 walker 自身结构/预算错误。本记录只固定实现语法、模块与名称，不改变本节上文语义；生成器（M4）、写入与调用（M6）仍未实现。
