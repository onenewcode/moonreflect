# 开发验收规范

状态：`draft-0.1`。本文件描述未来实现的验收门；本次交付为文档，不包含框架已通过测试的结论。需求 ID 以 [`spec/contract.md`](../../spec/contract.md) 为单一来源，生成输入遵循[自定义 schema 格式](../../spec/schema-format.md)，计划与所有权见 [`04-agent-delivery-plan.md`](../architecture/04-agent-delivery-plan.md)。若本文与契约不一致，先提出契约勘误并统一，不可挑选较宽松的一方。

## 1. 验收对象与状态

MVP 的验收对象是显式描述和注册的类型图，以及由 typed `Adapter[T]` 编码得到的分离只读 `Value`。`Value` 不是任意原生对象容器，读字段不产生原对象引用，不证明支持任意 downcast、原地写入、构造任意用户类型或动态方法调用。

每个场景单独记录 `PASS`、`FAIL`、`BLOCKED`、`NOT RUN` 或有理由的 `N/A`。候选后端没有 runner、fixture 没有执行、命令只编译未运行时，都不能记为运行通过。`N/A` 只适用于明确不在该阶段范围内的可选能力，不能用来跳过 MVP 必须项。

当前所有框架验收项目的初始状态均为 `NOT RUN`。本轮确认的 CLI 参数或语言探针证据，只能说明相应工具/语言事实。

## 2. 需求追踪与逐项验收

表中的 fixture 是后续 M1 必须建立的规划案例，不表示当前路径里已有实现。每项同时覆盖成功和拒绝路径，不能用“不会这样调用”代替边界验证。

| 需求 ID | 通过场景 | 必须拒绝/隔离的场景 | 必须提交的证据 | 阶段 |
| --- | --- | --- | --- | --- |
| `RF-META-01` | 基础类型、结构体、枚举及具体泛型的描述符可查询；顺序和种类符合契约；合法递归引用终止解析；不同 enum 分支可重用局部 FieldId；通用 inspector 可工作 | 未解析引用、错误 arity、同一结构体/同一分支内重复字段、同 enum 重复 CaseId、错误种类组合不得冻结；递归不得无限展开；新增类型无需修改通用遍历器 | 描述符 golden、合法/非法图 fixture、局部 ID 作用域案例、非序列化消费者、错误类别 | M2 |
| `RF-ID-01` | 同一声明及相同实参得到相等 TypeRef；不同 key 或泛型实参被区分；同 TypeKey 跨实例 arity/kind/成员 ID 名称顺序及分支骨架一致，字段类型可按参数替换 | 显示名称/短哈希碰撞不能合并身份；同 key 跨实例改变 arity/kind/成员骨架失败；别名按契约区分；TypeKey 不能作 downcast 证明 | 身份矩阵、`Box[Int]`/`Box[String]` 正例与跨实例不一致反例、跨包同名类型 | M2 |
| `RF-REG-01` | `add_batch` 仅接收 Named 描述符并原子提交；相同完整 TypeRef/规范描述符幂等；所有提交项为 runtime root；freeze 自动合成可达 Builtin 容器，标量常驻；规范输出与顺序无关 | 调用方提交/覆盖 Builtin 失败；任一提交项即使未被其他项引用也需验证；批次失败不变；freeze 失败 Open 可修复且无部分 registry；成功后 add/再次 freeze 为 RegistryFrozen；未注册 Named 不自动发现 | 状态机、Builtin 核心合成/禁止覆盖、孤立提交缺依赖反例、幂等/冲突、集合隔离、失败前后/顺序对比 | M2 |
| `RF-VAL-01` | typed adapter 将结构体、当前枚举分支、嵌套容器和泛型实例编码为带 TypeRef 的只读快照；字段读出正确类型和值；公开字段恰好完整 | 源数组/嵌套对象变化不影响快照，返回集合变更不影响内部值/源对象；共享子对象不保留 alias；错 kind、缺/多字段、错误分支、损坏节点失败；预算边界终止 | 手写 adapter + 黑盒消费者、防御性复制/共享引用案例、边界和错误测试 | M3 |
| `RF-VIS-01` | 只有显式 opt-in 字段/分支出现在 metadata/Value；隐藏与不存在成员均为同类 UnknownField/UnknownCase；源类型含隐藏成员仍能编译 | 源值处于隐藏 enum 分支时返回 ProjectionUnavailable，路径停在最近公开父节点且不含隐藏名称/ID；隐藏字段不读取；私有值不得经错误/日志泄漏；外包不能越权访问 | 同一 hidden/不存在查询对比、根及嵌套隐藏分支、私有哨兵日志扫描、源图/公开图隔离、编译失败 fixture | M2/M3/M4 |
| `RF-GEN-01` | 自定义 JSON schema 的源类型图/公开描述符图分别正确；同规范输入/版本/配置输出相同文件字节；自有类型/描述符/adapter/注册可编译；`--check` 比较完整集合和字节且不写文件 | 未知字段/版本、重复 JSON key/声明、非法数值/泛型/路径/标识符失败；合法递归不误拒；多文件更新和manifest失败可回滚，不留混合版本/清单外删除；不得执行输入代码/隐式联网 | 严格格式正反例、图隔离、完整集合/字节比较、顺序扰动、退出码0/1/2、故障注入/manifest/符号链接案例、生成编译 | M4 |
| `RF-ERR-01` | 缺类型/字段、重复注册、冻结后写入、错类型、超限、schema 错误按契约返回可区分错误及结构化路径 | 可预期外部输入错误不能用 panic/abort/纯文本代替；不得静默跳过；诊断不夹带未公开字段/完整源值/绝对用户路径；未知源行号不伪造 | 每个契约错误码至少一个黑盒 fixture；Field/Case/Index 及 schema 路径断言；退出码、错误/日志哨兵扫描 | M1 起，M2/M3/M4 补全 |
| `RF-BE-01` | 同一语义 corpus 在 `wasm-gc`、`js`、`native` 运行；元数据身份和公开查询结果一致；release 构建可遍历显式 roots 的完整 TypeRef 引用闭包 | 不能把编译通过或 host-only 测试当作运行通过；不能依赖 JS 属性枚举、native 内存偏移、单后端 FFI；裁剪后未注册类型明确失败 | 各后端 debug/release 检查及测试日志、显式 roots 消费者、工具链/runner 记录、规范化 golden 对比 | M2 起逐步，M5 汇总 |
| `RF-SAFE-01` | 动态路径只使用明确标记的 Value 与已验证描述符；Adapter 的原值类型由编译器检查 | 同形不同名类型不能互换；伪造 TypeKey 无法恢复原生 T；不允许任意 cast、布局读取、后端属性探测；循环值和过深嵌套必须受限 | compile-fail fixture、跨类型负例、代码审查记录、深度/节点边界测试 | M1/M3/M4 |
| `RF-AGENT-01` | 任务有所有权和契约修订、公共 API 变更经审查、集成证据可追溯 | 不得并发覆盖同一文件、手改生成物、用改 golden 掩盖回归、无依据宣布兼容 | 任务单、契约变更记录、交叉审查、命令证据索引 | 全程 |
| `RF-MUT-01` | 单独 ADR 规定可写字段、原对象/重建模型、原子性、失败语义后才启用 | MVP 的只读 Value 不能偷偷增加 live setter；不可写字段、错类型、部分更新失败必须受控 | 专属扩展测试、兼容性报告、关闭开关时 MVP 测试 | M6-W，可选 |
| `RF-CALL-01` | 单独 ADR 规定白名单、参数/返回类型、接收者、错误、执行限制后才启用 | 未注册函数/方法、错参数、权限绕过、超出声明能力不得调用；枚举元数据不能隐式变成任意调用入口 | 专属调用 fixture、失败路径、关闭开关时 MVP 测试 | M6-C，可选 |

M1 冻结时把每项拆成 `RF-ID-01/nominal-key` 这样的场景标识；根需求 ID 不另起一套同义编号。新增场景必须说明对应契约条款和负责人。

## 3. 最小 fixture corpus

后续应在 `spec/fixtures/` 下建立以下输入/预期，并由消费者测试读取；不可只在实现内部构造等价样本而绕过生成链路。

| 组别 | 必需样本及观察点 |
| --- | --- |
| 身份与泛型 | 两包同名类型、同名不同 schema_version、`Box[Int]`/`Box[String]`、嵌套泛型、别名、同形不同名类型、错误实参数量 |
| 类型图 | 空结构体、无载荷/位置/具名枚举、unit 与空 named payload 区别、跨 case FieldId 重用合法而同 case 重复失败、间接递归、前向/缺失引用、共享子图、Builtin容器自动合成、禁止提交Builtin、同key跨实例骨架不一致 |
| 值与枚举 | Unit/Bool/Int/Int64/Double/String、空/非空 Array、Option None/Some、Result Ok/Err、当前枚举分支；Int64 大于 2^53 且无 JS Number 中转；NaN/+Infinity/-Infinity 的数值语义；非 ASCII 字符串；深层数组与共享子对象的复制 |
| 可见性 | 私有字段/隐藏分支名称与ID含哨兵；公开与隐藏成员并存；隐藏与不存在查询同类失败；根/嵌套隐藏分支 ProjectionUnavailable 不带隐藏路径；隐藏字段不读取；隐藏依赖参与源图但不自动进入公开registry；用户包桥接与外包私有访问负例 |
| 错误与资源 | 不存在的类型/字段/分支、越界索引、错误 TypeRef/kind；深度/节点/集合/UTF-8 字节数恰好达到/超过限制；共享子对象重复计数；循环源值由预算终止；私有哨兵不出现在失败日志 |
| 生成 | 最小 schema、多文件、对象键/声明/roots/输入文件顺序扰动、重复root幂等、fields/cases/items顺序保留、默认reflect=false、源/公开图、合法递归/无限展开、Unicode/转义、整数边界/bool拒绝、未知项/重复key/声明、manifest越界与符号链接、check无写入/完整文件集合漂移、多文件中途失败回滚 |
| 跨后端 | 同一手写 adapter 和生成 adapter corpus；对浮点边界（若支持）、大整数范围、字符串和集合顺序使用契约定义的观察方式 |

不要用数值的十进制显示字符串推断所有后端的机器表示相同。上表原语和容器来自当前契约，不能因实现缺漏擅自记为 N/A；缩小支持集需先改契约。NaN 用数值谓词验证，不能用 `NaN == NaN`；Infinity 验证符号和读取结果；这些数值不自动意味着有合法 JSON 序列化。若没有承诺序列化格式，golden 只固定契约规定的规范化摘要，不顺带承诺 Value 内存布局或持久化格式。

合法递归类型图与循环运行时值是两个不同场景：前者通过 TypeRef 引用解析并用 visited 集合终止，后者在缺少可靠对象身份 API 时由预算终止并返回 LimitExceeded。不得声称准确识别循环或保留图结构。框架能要求内置/生成 adapter 使用受控上下文，但不能自动约束用户自定义 adapter 中的无限循环或恶意分配。

TypeRef.args 也是公开引用边：`Box[Secret]` 即便没有公开字段，仍明确暴露实参身份，Secret 描述符必须可解析。另测 TypeKey/TypeRef 的封装及注册输入别名：调用方在 add_batch 后修改原始参数／成员集合，不能改变已接收声明。枚举 unit 分支、tuple 和 named payload 的预算案例按契约计算 Value 节点，不将 CaseId 另算成节点。

预算测试严格按契约计数：根深度为 0，子节点加一；节点包括根和每个实际快照节点，共享子对象复制后重复计数；字符串按 UTF-8 字节数；集合限额限制单个容器，节点限额限制一次完整取样。达到限额允许，超过限额失败；在递归前/分配前检查，失败不返回部分快照。默认建议为深度 64、节点 100000、单集合 10000、单字符串 1048576 字节；M1 冻结前可凭证据修订，此后测试读取并固定相应契约值。调用方更严格的限制也需覆盖。

防御性复制至少验证四条独立路径：取样后修改源 Array 的直接元素；修改源嵌套 Array/对象；对公共查询得到的集合尝试变更；修改共享子对象后检查快照内两个投影。至少使用二维可变数组，同时覆盖源侧与返回侧的内层变更。`ArrayView` 和 `ReadOnlyArray` 外层复制各有共享可变底层的语言反例，不能以名称中“只读”证明 deep freeze。冻结 registry 也要验证源描述符集合和返回成员集合的变更不能修改已冻结内容。Value 不一致原始构造器应为外部不可用，使用 compile-fail 或公共 API 面审查验证。

这些隔离保证以取样期间源图稳定为前提。首版调用方必须保证没有并发或重入修改；不要求框架为并发写提供一致快照、锁、重试或竞态检测。文档/示例应明确此前提，不能把取样完成后的隔离测试写成线程安全证据。snapshot 与 walker 使用各自预算域，walker 的停止/回调失败模型在 M1 固定并单独验收。

## 4. 跨包、负例与错误验收方式

公开 API 验收应由独立消费者包执行，避免白盒测试天然能访问内部字段而漏掉包可见性问题。手写和生成 adapter 分别执行同一语义断言：读取值、身份、字段顺序、错误类别和默认可见性应一致。

生成包的验收还须由独立外部模块真正 import：可以使用公开类型、工厂、adapter 和注册入口，但不能直接读取默认私有字段／repr；reflect=false 不得成为直接公开全部原生字段的理由。多 namespace 同名类型、同名多版本和辅助 repr 的命名映射必须确定且碰撞可诊断。

至少提供一个非序列化用途的通用 inspector/checker：M2 能只根据 registry 检查成员结构与类型引用；M3 能遍历 Value 并报告公开字段路径/类型。加入新结构体或枚举时，只新增 schema/注册/adapter，不修改通用 walker。该案例证明反射公共层可被通用消费者使用，而不是只服务某一个 JSON encoder。

编译失败样本放在独立测试模块/隔离目录，不混入主模块正常编译输入。验收脚本应断言编译器退出非零，并检查可辨识的诊断代码或稳定片段；不要对完整格式化诊断逐字节比较。至少覆盖：错误 `Adapter[T]` 输入、同形不同名原值被混用、外包访问私有字段、不可写字段尝试写入（仅扩展阶段）。

生成器的非法输入测试必须验证没有静默跳过，不产生半套输出，不把 JSON/schema 字符串当代码执行。生成命令不得写出指定目录、依赖网络或调用用户自定义脚本。首版 schema 自有类型生成与既有业务类型手写接入分开验收，不假设 schema 自动获得包私有访问权限。正常消费者 `moon build` 在不执行 Python 的环境仍可使用已提交生成代码；完整再生成单独记录 Python 3.11+。生成代码执行 typed accessor 是消费者编译后的显式运行行为，与解析 schema 期间执行代码区分。

源类型图包含隐藏字段/分支的全部依赖，因此隐藏字段引用缺失或 arity 错误也必须生成失败；公开图从显式 roots 沿 opt-in 投影及 TypeRef.args 求闭包，隐藏字段的类型不能仅因隐藏边出现在 registry。测试使用一个只被隐藏字段引用的类型：生成源码仍包含它并能编译，公开 registry 对它的查询为 UnknownType；若另把它列为 root 或公开引用／泛型实参，才可注册。runtime 不提供同名的过滤 roots 机制：所有提交的 Named 描述符都是待验证根，可达 Builtin 容器由核心合成，生成器不提交业务自定义 Builtin 描述符。

多文件事务测试至少有两个生成文件与 manifest：先保存旧目录摘要，在 staging、写第二个文件、替换/清理旧产物或更新 manifest 等步骤注入可恢复失败；退出后不得出现新旧混合文件集，清单外业务文件保持原样。manifest 必须拒绝绝对路径、`..` 和越界符号链接；`--check` 对缺失文件、内容变化、历史工具多余文件均报漂移，目录摘要不变。采用 staging+回滚或目录切换的具体策略在 M1 固定；若另宣称进程崩溃/断电一致性，必须增加相应故障证据，不能用单文件 rename 通过来替代多文件事务验收。计划生成 CLI 的正常/check一致退出0、漂移退出1、输入或生成错误退出2；命令要等 M4 实现后执行。

可预期失败检查错误类别及关键上下文，而非只断言“有错误”。未知字段和未公开字段的诊断差异也必须遵守契约；不要通过更详细错误泄漏隐藏字段是否存在。

## 5. 工具链与可执行命令

本轮在本机读取 CLI help，确认以下版本和参数真实存在（2026-12-08）：

```text
moon 0.1.20261126 (ccd306a 2026-11-26)
moonc v1.0.0-rc1+3c0520448 (2026-11-26)
moon fmt --check
moon check --target <target> --deny-warn
moon test --target <target> --deny-warn
moon test --target <target> --release --deny-warn
moon build --target <target> --release --deny-warn
moon info
moon bench --target <target> --release
```

这不表示当前空仓库可运行框架测试。M1 建立模块和实际 fixture 后，采用下面的核心矩阵；这些命令本身有真实 CLI 依据，生成命令和项目脚本则必须在实现后填写，不能虚构 `moon reflect` 或不存在的 `derive` 子命令。

```sh
moon version
moonc -v
moon fmt --check
moon info
for reflection_backend in wasm-gc js native; do
  moon check --target "$reflection_backend" --deny-warn || exit 1
  moon test --target "$reflection_backend" --deny-warn || exit 1
  moon test --target "$reflection_backend" --release --deny-warn || exit 1
  moon build --target "$reflection_backend" --release --deny-warn || exit 1
done
```

CI 建议为每个后端单独 job，以保留故障定位和完整矩阵；上面的循环适合本地串行检查。脚本若保存日志，必须保留原命令退出码，不能被管道或日志工具覆盖。工具链、标准库、依赖及 runner 要记录确切版本；`--frozen` 仅在依赖已经按记录准备妥当时使用，不用于掩盖缺依赖。

`moon info` 会生成公共接口，应比较接口基线，并拒绝未获批准的差异。`moon test --update` 用于有意审核的快照更新，不得出现在验收/CI 的通过路径中。初次运行后端编译成功仍需查看实际测试数和运行结果；只有 `--build-only` 的命令不能证明运行通过。

M1 的 QA agent 必须创建并记录真实入口，覆盖：schema 校验、生成两次并比较、生成结果过期检测、独立消费者构建、compile-fail、规范化结果跨后端比较、证据收集。可以实现为仓库脚本或工具子命令；本文件不提前承诺不存在的脚本名称。

## 6. CI 与证据包

最小 CI 流程顺序：固定工具链/依赖 → 格式与接口检查 → 手写 runtime 测试 → schema 正反例与确定性生成 → 独立消费者和负例 → 候选后端 debug/release 运行 → 汇总证据。不得在运行中自动升级工具链、接受新 golden 或修改规范以求绿灯。

每个结果条目至少保存：

```text
requirement_id: RF-VAL-01
scenario_id: detached-snapshot
contract_revision: 具体修订/未来提交标识
source_revision: 未来提交标识；没有 Git 时记录可复查文件摘要
toolchain: moon/moonc/标准库及依赖记录
backend_and_runner: wasm-gc / 实际 runner 版本
command: 原样可复制的命令
exit_code: 真实退出码
executed_tests: 实际测试数与过滤条件
status: PASS | FAIL | BLOCKED | NOT RUN | N/A
artifact: 日志、输出摘要、golden diff、生成文件摘要的相对路径
limitations: 缺失环境、排除范围或已知问题
reviewer: 独立审查者
```

日志不能泄漏隐藏 fixture 的实际敏感值；测试使用无真实机密的哨兵值。支持矩阵从上述证据汇总，每格写明日期、版本、状态和证据链接，不使用笼统的“全平台支持”。

生成确定性至少验证：同机连续两次、不同临时根路径、输入注册顺序扰动。若宣称跨操作系统逐字节稳定，必须另有操作系统矩阵验证换行、路径和编码；没有证据时只声明已经验证的范围。

## 7. 性能、回归与发布门

M3 建立可复制的基线：registry 构建/冻结、descriptor 查询、快照编码、字段查询、递归/大容器受限失败；M4 加入 schema 校验与生成耗时。使用 `moon bench --target <target> --release` 时记录机器、数据集、预热/采样方法和原始输出。基线建立前不发明“慢于某语言 X 倍”或绝对耗时承诺。

性能退化阈值由 M5 依据稳定基线批准并写进契约/性能记录；计时噪声不能掩盖节点数或内存随输入无界增长。发布门至少保证限制项能及时终止、没有明显复杂度回归，并报告包体积/依赖变化。严格数值阈值若尚未确定，要明确标为未承诺，不能作为虚假的已通过项目。

每次变更先运行受影响需求及直接消费者测试；涉及公共 API、身份、Value 表达、可见性、生成器输出或后端代码路径时运行完整候选矩阵。工具链升级必须重跑 compile-fail、生成编译和三个候选后端，不因旧版本通过而自动继承支持结论。

M5 退出条件：全部 MVP 必须项在获批支持范围内 PASS；所有公开示例能从干净状态复现；生成物与 schema 一致；公共 API 差异获审查；无任意 cast/私有布局依赖；支持矩阵和限制与证据相符。三个候选后端若有缩减，必须有独立 ADR 和契约更新，保留失败/未运行证据；不能直接从矩阵删掉失败后端。所有 FAIL/BLOCKED 有明确处置，不能把它们藏在“已知问题”中仍宣布相关能力通过。M6 两项可选能力不阻止 MVP 发布，但发布材料必须明确它们未启用。最终签收填入[发布验收模板](02-release-checklist.md)，保留 NOT READY 直到实际证据齐全。

## 8. 资料与核查边界

CLI 参数依据本机上述版本的 `moon help`、`moon check --help`、`moon test --help`、`moon build --help`、`moon fmt --help`、`moon bench --help`、`moon coverage --help` 的实际输出。官方阅读入口为 [Moon 工具链命令](https://docs.moonbitlang.com/en/latest/toolchain/moon/commands.html)；本轮该页面抓取返回 403，因此这里的参数结论来自本机 CLI，不声称已核对页面全文。后续升级以实际锁定版本的 help 和编译运行结果为准。

语言能力与主流语言对照应使用研究文档中的一手来源。研究结论、探针成功、框架验收是三种不同证据，验收汇总必须保留这种区别。
