# ADR-0001：先实现显式结构反射和快照值模型

日期：2026-12-08。状态：**采纳为本设计包的推荐路线**；实现 API 仍为 `draft-0.1`，M1 可依据探针修订。它不表示整库已实现或通过验收。

## 背景

目标是普通 MoonBit 库可实现、可在候选 wasm-gc／js／native 后端验证的反射框架。Go、Java、.NET 的某些能力依赖语言运行时保留类型和访问入口；Rust 的 derive 依赖过程宏机制。不能把这些机制默认视为 MoonBit 普通库可用能力。

MoonBit 语言探针已验证泛型适配器、递归值表示和闭包可行，但它们不自动提供从未知对象恢复任意原生 T 的证明。即便 trait object 可封装明确操作，也不等于能枚举任意对象字段或保证任意 downcast。

## 决策

1. MVP 提供 metadata 查询、显式注册、typed `Adapter[T]`、只读 `Value` 快照和通用 walker。
2. `TypeKey`／`TypeRef` 标识显式 schema 及具体实参；不声称是 MoonBit runtime TypeId，不作 cast 证明。
3. 元数据和公开投影默认显式 opt-in。包权限与反射公开策略分别执行。
4. 生成器首先以显式 schema 生成自有类型和适配器；既有类型手写接入。生成结果提交，普通消费不依赖构建钩子或临时运行代码生成器。
5. `RegistryBuilder` 原子添加批次，验证后冻结；重复相同描述符幂等，冲突报错，无全局隐式注册。
6. 快照不保留 object identity／aliasing；不提供 live setter／invoke。typed visitor、factory、patch 和 callable 作为有独立契约的后续能力。

## 替代方案与后果

运行时布局扫描、编译器私有接口或任意 unchecked cast 无法满足普通库的可维护和跨后端边界；首版排除。完全只做 metadata 易实现但不足以支持通用值消费者，因此作为 M2 中间交付。类型擦除对象箱可能在未来有价值，但必须首先证明类型相等、所有权、别名和生命周期语义。

快照路径会分配和复制，不能代表零开销反射，也不能观察源对象后续变化。它换来清楚的访问边界、有限值模型和可独立验证的消费者。大对象性能需求可推动 typed visitor／lens 扩展，不能以优化名义改变 `Value` 语义。

“反射框架”在此明确指显式结构反射。对需要任意动态对象检查或动态加载的用户，这个 MVP 不等价于 JVM／CLR 反射。产品说明必须保留这个差异。

## 验证和重新讨论条件

实现前验证 opaque Value、集合别名隔离、预算上下文、跨包访问、生成枚举与泛型语法；验收要求见 [开发验收](../acceptance/01-development-acceptance.md)。

出现以下情况时新增 ADR，而非默改本决策：MoonBit 官方提供稳定反射／类型相等证明或编译器扩展；通用消费者有经测量无法接受的复制成本；明确业务要求保留原对象身份或原地修改；需要动态插件加载。新方案必须说明老快照 API 如何继续成立。

依据：[主流语言研究](../research/01-mainstream-reflection.md)、[MoonBit 探针](../research/02-moonbit-feasibility.md)、[多 agent 讨论](../research/03-agent-discussion.md)。
