# 多 agent 讨论、取舍与待验证项

日期：2026-12-08。本文记录本次实际发生的研究和交叉审查结论，不是模拟对话。主协调 agent 负责核心架构、规范和最终收敛；三个研究／交付 agent 分工独立写入，并通过消息互相质疑。

## 1. 参与者与文件所有权

| 参与者 | 独立任务 | 产物 |
| --- | --- | --- |
| 主协调 `/root` | 目标、核心模型、代码生成边界、契约与一致性审查 | 架构 01/02/03、spec、ADR、发布清单、本文与入口 |
| `language_landscape` | Go、Rust、Java、C#/.NET、TypeScript 官方资料比较；审查类型身份和范围 | [主流语言研究](01-mainstream-reflection.md) |
| `moonbit_feasibility` | 本机工具链与官方文档核查；隔离正反探针 | [MoonBit 可行性](02-moonbit-feasibility.md) |
| `delivery_acceptance` | 多 agent 开发拆解、验收、真实 CLI 与证据要求 | [交付计划](../architecture/04-agent-delivery-plan.md)、[开发验收](../acceptance/01-development-acceptance.md) |

本轮三个子 agent 并行研究；同一文件只有一个负责人。产物完成后进行了额外独立审阅，未把三个视角简单拼接成互相矛盾的方案。

## 2. 第一轮：反射范围与可实现路线

**问题：是否仿照 Go／Java 提供未知对象箱和任意动态访问？**

语言研究指出运行时类型身份、可访问性、生成机制和 schema 身份是不同能力。可行性 agent 实测 `&Trait` 和 closure 可以保留明确操作，但没有验证任意安全 downcast。协调者提出 metadata + typed adapter + detached Value 路线；交付 agent 要求不能以存在 TypeKey 冒充原生类型证明。

**结论：** 选择显式结构反射；不做任意对象自动扫描和任意 cast。元数据可独立查询，Value 统一遍历。写入和调用后置，各自有 ADR 和门禁。见 [ADR-0001](../adr/0001-reflection-boundary.md)。

**反对意见：这会不会只是序列化库？**

语言研究要求至少一个非序列化消费者，且新业务类型不改变通用遍历器。已纳入 metadata inspector、Value walker 和验收；JSON 不是核心 Value 的格式。

## 3. 第二轮：快照与可变别名

**问题：用闭包、trait object 或只读 ArrayView 包装源值，能否称为只读快照？**

可行性 agent 的实际实验发现：源 `User.age` 从 20 改为 21 后，预先构造的标量投影仍为 20，closure 和 trait object 再读取则是 21。另一个实验中 ArrayView 跟随源数组变化，ReadOnlyArray 的嵌套可变数组仍共享。

**结论：** 快照必须立即递归取样；内部表示封装，入口和出口均检查可变别名。只读视图不能充当深度隔离证据。未来 live handle／typed lens 另设入口，不能改变旧 Value 语义。

交付 agent 追问循环值的处理。没有可靠跨后端对象身份时，采用深度／节点预算返回 `LimitExceeded`，不承诺精确识别循环。合法递归类型图则通过 TypeRef 和 visited 集支持。任意自定义回调不能由普通库强制终止；预算保证限于遵守上下文协议的框架内置／生成适配器。

补充约束：调用方保证取样期间源数据不被并发或回调修改。取样完成后的隔离不等于取样过程具有事务一致性。

## 4. 第三轮：生成器与构建边界

**问题：直接做 derive／扫描源码，还是显式输入生成？**

可行性负例确认本机普通 `#derive(Reflect)` 不受支持，默认 Any 名称不可用；同包访问私有字段成立，跨包被编译器拒绝。构建探针还发现较新官方文档的 `dev_build` 相对路径描述与本机锁定版本不同，且下游消费不触发开发期生成。

**结论：** MVP 从显式自定义 schema 生成自有类型、描述符和 adapter；既有类型手写接入。首版建议 Python 3.11+ 标准库开发工具，显式执行，提交生成代码，CI 检查漂移。runtime 不依赖 Python，构建 hook 后置。

交付 agent 要求生成失败不能半覆盖旧产物、不能删除清单外文件。已补入多文件／manifest 事务、故障注入与回滚场景；单文件 atomic rename 不能代表整套产物事务通过。

## 5. 第四轮：独立审查发现并修正的契约歧义

语言研究 agent 在阅读核心文档后提出以下问题，协调者逐项收敛；交付 agent 同步了对应验收：

| 审查发现 | 最终设计 |
| --- | --- |
| 只按完整 TypeRef 查冲突会放过同 TypeKey 不同实例的声明不一致 | 显式保存 declaration_arity；同 key 的 arity、kind、公开成员骨架必须一致 |
| freeze 提到 roots 却没有 roots 输入 | 全部 add_batch 提交项都是 runtime 根；freeze 无额外 roots 参数；schema roots 只决定生成集合 |
| Builtin 由谁注册不清楚 | add_batch 仅收 Named；标量内置，可达容器 freeze 时由核心合成；缺失 Named 明确失败 |
| FieldId 在 enum 内的唯一范围不清楚 | struct 内唯一，或单个 enum case 的具名 payload 内唯一；路径用 CaseId 消歧 |
| 源 enum 选中隐藏分支时如何投影 | `ProjectionUnavailable`，路径停在最近公开父节点，不暴露隐藏 ID／名称 |
| “仅链接显式注册类型”超出框架可保证范围 | 改成仅为显式 roots／闭包提供反射描述；业务仍可使用其他类型 |
| overview 与规范的 snapshot 参数不一致 | 统一为 adapter、source、registry、limits |
| TypeRef 泛型实参是否属于闭包边 | 属于；显式选择 `Box[Secret]` 就主动公开 Secret 的身份并要求描述符可解析 |
| 生成的类型／工厂／入口若全私有，外部无法使用 | 默认内部字段／repr 私有，公开类型、显式工厂、adapter 与注册入口；M1 真正跨模块 import 验证 |
| namespace／同名多版本如何映射到源符号 | 一次输出一个包，M1 固定确定性命名；碰撞写入前拒绝，不随机后缀、不覆盖 |
| schema 中 fields／cases 是否可省略 | struct.fields 必填且可空；enum.cases 必填且非空 |

## 6. 证据状态

- **语言证据已取得**：四组完整探针在 wasm-gc、js、native 各 1 项通过，共 12 项；开发期生成另有 wasm-gc 1 项通过。负例及确切版本、完整源代码见可行性文档。
- **设计已记录**：架构、候选契约、schema 草案、ADR、开发与发布验收流程相互引用。
- **尚未实现**：真正的 opaque Value、预算上下文、事务 registry、schema 生成器、消费者框架与 CI。
- **尚未验收**：M1–M5 全部框架符合性场景；发布模板保持 NOT READY。语言探针不填入框架 PASS 矩阵。

官方站点返回 403 时，MoonBit 研究改用固定 commit 的官方 GitHub 文档；主流语言研究实际访问各官方资料。网页结论与本机工具链不同处在研究中明确记录，后续实现以锁定版本实测为准。

## 7. 下一轮开发必须关闭的门禁

| 未决项 | 负责人类别 | 最小证据／完成阶段 | 失败后的范围选择 |
| --- | --- | --- | --- |
| 公共 API、opaque Value／TypeRef、集合别名隔离 | runtime + adapter，QA 独立审查 | 三候选后端的跨包原型与负例／M1 | 改封装表达；可暂交 M2 metadata 子集，不能宣布 MVP |
| SnapshotContext 的预算传播与 walker 中断语义 | adapter + runtime | 边界、错误路径与提前失败原型／M1–M3 | 降低默认限额或调整算法，不改成无界后检查 |
| 生成类型默认导出、泛型、enum label、命名映射 | generator + QA | 真正外部模块 import、构造、snapshot，及隐藏字段读取失败／M1 | 私有 repr／辅助类型方案；保持外部反射形状 |
| 数值、UTF-8 字节预算及规范测试摘要 | runtime + QA | Int64 > 2^53、Double 边界和中文文本／M3 | 暂不支持的原语必须修订契约，不用有损转换 |
| 多文件事务和确定性 | generator + QA | 故障注入、不同临时根、清单外保护、check 无修改／M4 | 仅允许独占生成目录并明确事务策略，不能半写成功 |
| 工具链／core／runner／性能基线 | 集成 + QA | 可复现记录、资源／耗时数据及后端矩阵／M1–M5 | 修复或通过 ADR 缩小范围，不能继承探针支持结论 |

没有等待语言本身新增反射能力的阻断项。后续 agent 应从 M1 的可编译契约原型开始，而不是重新发散比较所有语言或直接实现动态调用。
