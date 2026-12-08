# 主流语言反射研究与 MoonBit 取舍

状态：研究结论；不定义可直接调用的 MoonBit API。核查日期：2026-12-08。

本文使用 Go、Rust、Java、C#/.NET 和 TypeScript 官方文档区分三种经常被混为一谈的能力：描述类型结构、操作某个原始对象、生成或加载新的可执行代码。各语言提供的组合不同。“支持反射”不能推出它们全部可用。

文中的 **事实** 来自已访问的一手资料；**设计判断** 是对 moonreflect 的建议。MoonBit 当前能力和探针结果见 [MoonBit 可行性研究](02-moonbit-feasibility.md)；MoonBit 的约束不能从下列语言类推。最终行为以 [规范契约](../../spec/contract.md) 为准。

## 1. 可以借鉴的能力模型

| 语言／机制 | 类型身份与泛型 | 值与成员操作 | 部署约束 | 对 moonreflect 最有用的经验 |
| --- | --- | --- | --- | --- |
| Go `reflect` | `Type` 可比较；`Kind` 只是分类；显示字符串不保证唯一 | `Value` 关联真实值，读写取决于地址性、导出边界和赋值规则；支持函数调用 | 编译器与运行时共同提供元数据 | 描述符和值分层；访问能力和类型分类分别验证 |
| Rust `Any` / `TypeId` | 不透明身份用于具体类型相等；`Any` 要求 `'static`；不是稳定外部 ID | 可按具体 `T` 检查或 downcast；不自动枚举字段 | 编译期生成通常借助 proc macro | 身份检查不等于结构反射；静态生成与安全入口可以独立设计 |
| Java reflection | `Class` 身份受定义它的类加载器影响；泛型大体擦除，声明签名可另行保留 | `Field` / `Method` 操作原对象，受访问检查、模块边界和转换规则约束 | 反射模型依赖 JVM 类文件和运行时 | 声明元数据、实际运行时类型和访问权限是不同概念 |
| C#/.NET reflection | CLR 保留运行时泛型信息，开放类型与闭合类型有明确区别 | 可发现成员、创建实例和调用；完整能力依赖部署方式 | Native AOT 禁动态加载和运行时代码生成；裁剪需要静态可分析根 | 显式根、生成代码和发布构建验证必须从第一天设计 |
| TypeScript decorators | 常规静态类型被擦除；decorator metadata 是显式附加信息 | JavaScript 对象访问加上框架提供的描述符／访问器 | 新旧 decorator 方案不可混用为同一种机制 | “标注元数据”不等于恢复完整编译器类型；schema 是主动公开契约 |

本表是能力比较，不是性能排名。没有在不同语言、运行时或部署方式之间做基准测试。

## 2. Go：成熟的原对象反射，但前提来自语言运行时

**事实。** [Go reflect 官方包文档](https://pkg.go.dev/reflect) 将 `Type` 和 `Value` 分开。两个 `Type` 值表示相同类型时相等，适合用作进程内 map key；`Type.String()` 明确不保证类型间唯一，`Kind` 只表示结构分类。`TypeFor[T]()` 可获取类型参数 `T` 的类型描述，不能据此推导“源代码泛型参数名称和约束都能被完整恢复”。

`Value` 的写能力是独立条件：`CanSet()` 只在值可寻址且不是经未导出结构体字段取得时为真；不满足时调用 setter 会 panic。可发现某个字段，不代表允许将它转换成任意接口值、修改它或调用由它得到的函数。`Call` 还要求参数可赋值给真实函数参数类型，并处理可变参数规则。

**设计判断。** 借鉴 `Type` / `Value` 分层、完整类型与 kind 分层，以及显式错误检查。不要复制 panic 作为正常失败通道，也不要把 MoonBit 的快照包装成与 Go `Value` 等价的对象。Go 的地址性、`unsafe` 逃生口、动态函数值及运行时布局支持不能由一个普通 MoonBit 库自行补齐。

对 moonreflect 的具体影响：

- `TypeRef` 的结构化相等决定 schema 实例相等；`display_name` 和 kind 都不充当身份。
- `get_field` 读取的是一次投影的字段值，不隐含返回原对象字段的引用。
- 将来如需写入，必须另立 typed setter／lens 或 handle 契约；不能因为已有 `FieldDesc` 就自动提供 `set`。

## 3. Rust：类型身份、类型擦除与结构生成是不同层

**事实。** [`std::any`](https://doc.rust-lang.org/std/any/index.html) 提供具体类型测试和 downcast。[`Any` 的定义](https://doc.rust-lang.org/std/any/trait.Any.html) 是 `Any: 'static`，含非 `'static` 引用的类型不满足。`&dyn Any` 可用 `downcast_ref`，`&mut dyn Any` 可用 `downcast_mut`；它不能回答“这个值是否实现任意指定 trait”，也没有通用字段列表。

[`TypeId`](https://doc.rust-lang.org/std/any/struct.TypeId.html) 是不透明的类型标识；官方明确说明其 hash、排序以及大小／布局可能跨 Rust 版本变化。[`type_name`](https://doc.rust-lang.org/std/any/fn.type_name.html) 主要用于诊断，名字既不保证唯一，也不保证跨编译器版本格式稳定。把这些字符串或内部数值存成数据库 schema ID 会越出承诺。

Rust 的 [procedural macro](https://doc.rust-lang.org/reference/procedural-macros.html) 可在编译时消费、产生 token stream，derive 是其中一种形式。这是编译工具链明确提供的扩展机制，并非 `Any` 的能力，也不能说明其他语言已经支持用户自定义 derive。

**设计判断。** Rust 最值得借鉴的是可组合的边界：typed 入口、独立的类型描述以及显式生成。moonreflect 的 `Adapter[T]` 可以把 `T` 的读取保留在静态类型域，统一产出 `Value`。这并不要求先发明异构对象盒，也不要求将字符串比较升级成类型相等证明。

不能直接迁移 Rust 的 `'static`、借用检查、`Any` 安全 downcast 或 proc macro 生态。未来想加擦除盒时，必须先证明 MoonBit 上的类型相等与转换机制；当前 `TypeKey` 只能承诺 schema 身份。两个不同的 MoonBit 类型甚至可以主动投影成相同 schema，不能因此相互转换。

## 4. Java：声明签名、运行时类型与可访问性不能合并

**事实。** [JVM Specification §5.3](https://docs.oracle.com/javase/specs/jvms/se25/html/jvms-5.html#jvms-5.3) 规定运行时类／接口由二进制名称与定义它的类加载器共同确定。相同文本类名并不覆盖所有运行时身份。

[Java 泛型擦除教程](https://docs.oracle.com/javase/tutorial/java/generics/erasure.html) 说明编译器把类型参数替换为边界或 `Object`，按需插入转换并产生 bridge method，不为每个参数化类型创建新类。因此从某个 `ArrayList` 实例的 `Class` 不能普遍恢复其元素的泛型参数。[`Field.getGenericType()`](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/Field.html#getGenericType()) 则可读取字段声明的泛型签名，可能含类型变量；这与实例中存在完整闭合类型信息是不同承诺。该教程标明基于 JDK 8；这里仅采用它阐明的擦除机制，现代反射 API 的行为以 JDK 25 文档为证。

[reflection 包说明](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/package-summary.html) 还强调 API 主要呈现 JVM 模型，不保证和 Java 源码结构一一对应：可能出现 synthetic 成员。反射也不是万能的源代码 AST。

[`Field`](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/Field.html) 可读写字段，但 `setAccessible(true)` 受模块开放规则约束，且不能开启某些不可修改 `final` 字段的写权限。[`Method.invoke`](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/Method.html#invoke(java.lang.Object,java.lang.Object...)) 有参数转换、访问检查、目标异常包装与实例方法动态分派规则。列出方法签名远远不等于已经实现可靠调用。

**设计判断。** moonreflect 应在模型中表示具体类型参数树，而不是仅记录一个泛型名称；MVP 仅允许闭合实例，避免把未知类型变量当作任意类型。字段／分支顺序和稳定 ID 应来自明确 schema，不来自编译器成员枚举顺序、synthetic 成员或布局。

私有成员能否被适配代码读取与能否被反射公开是两道独立边界。框架选择“显式投影默认不公开”，不能照搬 Java 的深反射惯例，更不能假设 FFI 绕过模块边界是常规实现手段。

## 5. C#/.NET：AOT 兼容性是完整的设计约束

**事实。** [.NET reflection 概述](https://learn.microsoft.com/en-us/dotnet/fundamentals/reflection/reflection) 包含程序集、模块、类型、成员、实例创建与调用。[Generics and reflection](https://learn.microsoft.com/en-us/dotnet/csharp/advanced-topics/reflection-and-attributes/generics-and-reflection) 说明 CLR 在运行时保留泛型信息，并区分泛型定义、参数、实参及仍含未绑定参数的类型。这种信息保留来自 CLR，不是所有编译目标的默认属性。

[Native AOT 文档](https://learn.microsoft.com/en-us/dotnet/core/deploying/native-aot/) 明确列出禁止动态加载、禁止运行时代码生成、要求 trimming 等限制。不能把 CoreCLR 下调试成功视为 AOT 发布成功，也不应笼统说“AOT 完全没有反射”。

[为裁剪准备库](https://learn.microsoft.com/en-us/dotnet/core/deploying/trimming/prepare-libraries-for-trimming) 要求开发者向分析器说明动态使用的成员，例如 `DynamicallyAccessedMembers`，并对无法安全分析的行为使用 `RequiresUnreferencedCode`。反射模式变化即使没有 API 变化，也可能使裁剪兼容性发生破坏。

[`System.Text.Json` source generation](https://learn.microsoft.com/en-us/dotnet/standard/serialization/system-text-json/source-generation) 展示了将声明的类型集变成显式生成上下文、减少运行时反射依赖的做法；其文档特别提醒 CoreCLR 调试和 Native AOT 发布可能有不同表现。这里借鉴的是静态入口与部署验证方法，不把 JSON 作为反射框架唯一目的。

**设计判断。** moonreflect 应要求应用显式注册根，并验证描述符的完整引用闭包。生成模块必须由入口正常引用，不能靠启动时扫描、链接器偶然保留或模块副作用实现可用性。

MoonBit 后端的具体裁剪行为仍需自身探针确认；本文不宣称 .NET 的任何 attribute 或 trimming 工具可以移植。验收要求是编译后的发布产物保留已声明入口的能力，未接入类型明确失败。以后调整注册／生成策略时，必须重跑发布矩阵而不仅测试解释或调试环境。

## 6. TypeScript：显式元数据有价值，但不是完整类型再现

**事实。** [TypeScript 基础文档的 Erased Types](https://www.typescriptlang.org/docs/handbook/2/basic-types.html#erased-types) 说明常规类型注解会在生成 JavaScript 时被擦除。

必须区分两代机制：

- [`emitDecoratorMetadata`](https://www.typescriptlang.org/tsconfig/emitDecoratorMetadata.html) 展示旧式 decorator 输出中 `design:type`、`design:paramtypes`、`design:returntype` 等有限运行时标记。它不等于恢复完整的 TypeScript 类型系统。
- [TypeScript 5.0 发布说明](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-5-0.html#differences-with-experimental-legacy-decorators) 明确新 decorator 提案不兼容 `--emitDecoratorMetadata`，也不允许参数 decorator。不能把旧项目的装饰器说明当作新标准机制的保证。
- [TypeScript 5.2 的 decorator metadata](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-5-2.html#decorator-metadata) 为 decorator context 提供共享 metadata 对象，之后可经 `Symbol.metadata` 获取。框架可以往其中附加数据，或以它为 `Map` / `WeakMap` 的 key。示例用途包括序列化、调试和依赖注入；其基本对象不是自动生成的完整字段类型图。

这些是特定版本官方文档描述的机制，不声称所有 JavaScript 运行环境已原生提供所需 runtime API。实际使用时还要检查编译配置、polyfill 和目标环境。

**设计判断。** 显式 schema、手写注册和代码生成可以成为反射的正当组成部分，而不是“不够反射”的补丁。关键在于元数据与通用消费者形成稳定契约。不能承诺“有 decorator 或 derive 就自动发现任意类型”，也不要让接入标记兼任身份、权限和运行时转换证明。

## 7. 为什么只读快照仍是反射框架

**设计判断。** moonreflect 首版应清楚命名为“显式结构反射和类型安全值投影”。它提供的反射信息存在于运行时，但信息来源是主动接入，不是扫描进程中所有对象。

这个范围足够形成通用基础设施，前提是同时交付：

1. **与值无关的类型查询。** 无须业务实例，消费者即可浏览字段、枚举分支、具体泛型参数、公开名称与声明顺序，生成文档或表单模型。
2. **与业务类型无关的值遍历。** 一次编写的 walker 能检查结构体字段、枚举 payload 和容器，按稳定路径输出诊断；加入新业务类型不需要修改 walker。
3. **格式中立的数据模型。** `Value` 不依赖 JSON 对象或 JSON 数值语义。`Int64`、`Unit`、`Option`、`Result` 与 NaN 等不能在反射核心里被默默折叠成格式特例。
4. **至少一个非序列化消费者。** MVP 用通用检查器或校验示例展示 metadata + walker 的价值。编码和解码可以作为其上层使用者。

首版的有意限制是**不保留原始对象身份**。相同源子对象的两次出现可以变成两个快照节点；共享引用、alias、对象地址和源对象之后的修改不进入承诺。`Value` 图是有限快照树，类型描述符图可以递归。不能把二者混为一谈，也不能因为 schema 中有环就无限递归构建值。

只读快照会产生复制与分配。超大或连续流式数据可能需要不同入口；这是一项需要测量的成本，不以“零成本反射”掩盖。

## 8. 从首版扩大能力的路径

| 阶段 | 新能力 | 新的前置证明 | 与首版的兼容边界 |
| --- | --- | --- | --- |
| MVP | 元数据、`Adapter[T]`、只读快照、统一 walker | MoonBit typed 接入、确定性生成、资源预算、逐后端输出一致 | 保持 schema key 与原始语言类型证明分离 |
| 后续 A | typed visitor／lens，直接读取 `T`，减少整树复制 | 遍历期间修改、回调副作用、访问器可见性、容器遍历语义 | 新入口，不把旧 `Value` 改为 live view |
| 后续 B | 显式 factory、重建式 patch、typed setter | 构造不变量、失败原子性、权限、只读／可写区别 | 独立能力接口；不能对只有读取适配器的类型默认开放 |
| 后续 C | 显式 callable handle | receiver 与参数类型、错误传播、同步／异步、泛型实例、调用预算 | 成员签名存在不代表可调用；不把名称查找当安全调用机制 |
| 单独研究 | 擦除的原对象 handle、受控 downcast、对象图 identity | 可信的运行时类型证明、生命周期、可变别名、后端一致性 | 不由字符串 `TypeKey` 证明；可能需要编译器或运行时协作 |

原地 setter 与返回新值的 patch 是不同语义，动态方法调用与静态生成的调用包装也是不同语义。后续 ADR 必须选定并说明，不可用一个模糊的“可变反射”覆盖它们。

## 9. 多 agent 讨论结果与验收影响

研究 agent 与交付验收 agent 已互相审阅范围，达成以下共识；主 agent 将它们纳入架构与规范：

| 讨论问题 | 结论 | 对应验收风险 |
| --- | --- | --- |
| 是否在 MVP 暴露 runtime token？ | 不暴露。`TypeKey` 和具体参数树只标识 schema | 不同 namespace、版本、泛型参数不能混淆；禁止据此做 cast |
| 快照是否代表原对象引用？ | 不代表，必须递归脱离可变源集合 | 改源对象不改旧快照；消费者不能经快照改源对象 |
| 能发现字段就能读取私有值吗？ | 不能；公开投影由接入者显式声明 | 描述符、值和错误信息均不泄露未公开成员 |
| 是否照搬 Go／Java 的动态调用？ | 首版不承诺；长期通过独立 typed 能力扩展 | 不出现返回占位成功的 `invoke`／`set` API |
| AOT 只做 debug 测试是否足够？ | 不足够；显式 roots 与引用闭包需在发布矩阵验证 | 裁剪后注册入口和依赖仍可查询，未注册对象明确失败 |
| 名称相同或 kind 相同能否判断类型相等？ | 均不能；完整 `TypeRef` 结构化比较 | 同名异命名空间、`Box[Int]` / `Box[String]`、同 kind 异类型反例 |
| 重复注册如何处理？ | 相同规范描述幂等；相同 ref、不同描述冲突 | 不允许最后注册覆盖，不允许仅 hash 相等就视为相同 |
| 如何证明核心超出编码器用途？ | 交付 metadata-only inspector 和统一 Value walker；新业务类型无需修改消费者 | 不能只用 JSON round-trip 宣称反射能力通过 |
| 只读容器视图是否足够？ | 不足够；深层节点必须封装，并阻断源别名及返回集合的写入 | 修改源数组或公开 API 返回的副本都不能改变既有快照／注册表 |

还应列入 P0 的派生检查：递归类型图能终止验证；值预算阻止循环或深输入无限展开；未知类型、错误 kind、缺失字段和越界通过明确错误返回；`None`、空集合、`Unit` 和读取失败保持区别。

这些结论不是对主流语言 API 的兼容性承诺，而是从其边界中提炼的验收条件。完整开发门禁、后端矩阵和证据格式见 [开发验收文档](../acceptance/01-development-acceptance.md)。

## 10. 一手资料索引与证据界限

以下链接均于 2026-12-08 通过 HTTPS 直接访问并取得正文。滚动更新页面没有固定快照，本次结论只采用上述明确条款；后续更换工具链或增加能力时应重核有关条款。

| ID | 官方资料 | 本文采用的条款 |
| --- | --- | --- |
| GO-1 | [Go reflect](https://pkg.go.dev/reflect) | `Type` identity、`Type.String`、`Kind`、`CanSet`、`CanInterface`、`Call` |
| RS-1 | [Rust std::any](https://doc.rust-lang.org/std/any/index.html) | 具体类型测试、downcast 与限制 |
| RS-2 | [Rust Any](https://doc.rust-lang.org/std/any/trait.Any.html) | `'static` 约束 |
| RS-3 | [Rust TypeId](https://doc.rust-lang.org/std/any/struct.TypeId.html) | 不透明身份；hash、排序、布局不稳定 |
| RS-4 | [Rust type_name](https://doc.rust-lang.org/std/any/fn.type_name.html) | 名称是诊断文本，不是唯一稳定身份 |
| RS-5 | [Rust Reference: Procedural macros](https://doc.rust-lang.org/reference/procedural-macros.html) | compile-time token stream 与 derive |
| JV-1 | [JVM Spec 25 §5.3](https://docs.oracle.com/javase/specs/jvms/se25/html/jvms-5.html#jvms-5.3) | 二进制名称与定义类加载器共同决定类身份 |
| JV-2 | [Java tutorial: Type Erasure](https://docs.oracle.com/javase/tutorial/java/generics/erasure.html) | 擦除、转换与 bridge method；教程自身标明 JDK 8 |
| JV-3 | [JDK 25 reflection package](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/package-summary.html) | JVM 模型、synthetic 结构、与源码的差异 |
| JV-4 | [JDK 25 Field](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/Field.html) | 泛型声明、访问检查、模块及 final 写入边界 |
| JV-5 | [JDK 25 Method](https://docs.oracle.com/en/java/javase/25/docs/api/java.base/java/lang/reflect/Method.html) | 调用、参数转换、异常与动态分派 |
| NET-1 | [.NET reflection](https://learn.microsoft.com/en-us/dotnet/fundamentals/reflection/reflection) | 元数据层次、创建与调用 |
| NET-2 | [Generics and reflection](https://learn.microsoft.com/en-us/dotnet/csharp/advanced-topics/reflection-and-attributes/generics-and-reflection) | 运行时泛型、开放与闭合类型 |
| NET-3 | [Native AOT](https://learn.microsoft.com/en-us/dotnet/core/deploying/native-aot/) | 动态加载、运行时代码生成、裁剪限制 |
| NET-4 | [Prepare libraries for trimming](https://learn.microsoft.com/en-us/dotnet/core/deploying/trimming/prepare-libraries-for-trimming) | 动态成员声明、分析与兼容风险 |
| NET-5 | [System.Text.Json source generation](https://learn.microsoft.com/en-us/dotnet/standard/serialization/system-text-json/source-generation) | 显式生成上下文和 AOT 部署差异 |
| TS-1 | [TypeScript: Erased Types](https://www.typescriptlang.org/docs/handbook/2/basic-types.html#erased-types) | 静态注解擦除 |
| TS-2 | [emitDecoratorMetadata](https://www.typescriptlang.org/tsconfig/emitDecoratorMetadata.html) | 旧式设计元数据输出 |
| TS-3 | [TypeScript 5.0 decorators](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-5-0.html#differences-with-experimental-legacy-decorators) | 新旧机制不兼容与参数装饰限制 |
| TS-4 | [TypeScript 5.2 decorator metadata](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-5-2.html#decorator-metadata) | 显式 metadata 对象和消费方式 |

未进行的研究包括：各语言运行时内部布局、跨语言性能基准、GraalVM native-image 的完整兼容配置、Swift／Python 的对象模型，以及自动解析 MoonBit 源码的完整工具链评估。它们不作为 MVP 架构成立的前提；出现相关需求时另立证据任务。
