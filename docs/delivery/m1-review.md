# M1 独立审查记录

## 契约批次 7698158

审查者：独立 `contract_review` subagent，仅读取，未编写被审实现。日期：2026-12-08。
输入：draft-0.1、spec/contract.md 第 10 节、docs/delivery/m1-plan.md。
结论：APPROVE，允许开始身份／错误子集实现。不是完整 M1 冻结批准。

审查确认：opaque 身份、结构化相等、输入／输出数组隔离、错误路径封装、Named arity 延后 registry 符合现有契约。Named 单层 10000 是经审查的新资源约束，不替代累计图预算。

要求实现证据：10000/10001 参数边界，Builtin InvalidArity，depth64/65，输入与返回 args 隔离，外部消费者不能访问 repr，错误路径数组隔离。需继续审查共享参数 DAG 的结构相等复杂度。

执行：读取规范、研究、验收与实际 diff，退出码 0；MoonBit 实现检查 NOT RUN（审查当时没有实现）。后续实现需要再次独立审核，不能复用此批准。

## 身份 DAG 资源补充

独立 contract_review 审核结论：APPROVE。初版代码被发现 P1：重复宽共享参数在归并时可产生大量中间复制；深度与单层参数数不足以限制该工作。补充最终 DAG 节点 10000、边 100000，以及归并前工作预算 1000000。每次重复参数都累计缓存的节点/边数，使用剩余额度扣减；最终去重节点/边在追加前检查，含根。

审批发生在实现该补充之前。要求缓存边计数，不能为预算预检再扫描巨大子图；必须补边界测试及宽共享输入拒绝。实现审核尚待独立执行，历史第一轮矩阵通过不覆盖该修改。

## 实现最终复审

独立 contract_review 结论：APPROVE（仅身份/错误子集，无阻断）。已读 core 实现、白盒测试、公共消费者、compile-fail、脚本及 QA 机器报告。原 P1 已解决：缓存边数与剩余工作预算在 canonicalize/args.copy 之前检查；去重节点/边含根均在追加前受限。结构规范化与构造历史相等性测试有效，opaque 接口、输入/出口数组隔离符合契约。

审核核对 QA 证据：wasm-gc/js/native debug/release 各 16/16，合计 96 个测试实例；check/build/fmt/info 退出码 0；6 个隔离负例各退出 1，E4028 abstract type 诊断符合预期。审核人未重复矩阵，读取命令和摘要核对退出码 0。实现/测试/脚本/契约摘要匹配；QA 在执行后更新的 fixture README 文档另记 report.documentation_after_run，未变更被测代码。精简证据见 spec/fixtures/m1-identity/handoff.md，完整可重建证据在 _build/evidence/identity/。

本批已实现需求的身份部分；M1 其余门和 M2–M5 不因此通过。

## 描述符契约审核

独立 contract_review 结论：APPROVE，允许开始描述符子集。补明确 builtin declaration_arity scalar=0、Array/Option=1、Result=2；错误优先级为集合长度→ref形状→arity→逐成员重复；不适用形状的查询优先 KindMismatch，非正ID按不存在处理。零公开case与源schema非空区分，FieldId按case局部，Builtin工厂不放宽builder提交限制。要求组合非法输入优先级、unit与空named不等、容器arity等测试。只读规范复核退出0，实现测试当时NOT RUN。

## 描述符实现最终复审

独立 contract_review 结论：APPROVE，无阻断。metadata 工厂/查询、case 局部作用域、复制、结构 Eq 与错误优先级符合已审核契约，四个新对象的 mbti 表示均为 opaque。旧 identity_wbtest 只增加两处 BuiltinTag 构造器限定以解决新公开枚举名称歧义，未减少断言或更改行为。

QA 脚本参数化后明确执行两份负例 manifest，metadata 报告记录 META/VIS/SAFE 等需求。审核人读取最新 _build/evidence/metadata/report.json，源码摘要与文件匹配；三后端 debug/release 各29/29，合计174测试实例；fmt/info/check/release build 均exit0；6种封装负例×3后端=18次预期exit1，均匹配 abstract type 诊断。独立审核执行只读源码、接口、日志和hash核对，退出0，未重复QA矩阵。精简证据在 spec/fixtures/m2-metadata/handoff.md。

该批准只涵盖身份+描述符子集；registry、完整M1骨架/外部生成可见性、M3–M5保持未完成。

## 注册表契约审核

独立 `review` subagent 结论：APPROVE，仅本 registry 批次编译边界，不是完整 M1/M2 验收。审查读取当前规范、任务单差异、core 身份/描述符完整实现与 mbti、既有 QA 框架和验收需求，只读命令 exit 0。实施测试 NOT RUN（批准时尚无 registry 实现）。

按审查意见明确 add_batch 按输入逐项执行 Named→同 ref 冲突→同 key arity→骨架→预算。Hash 必须基于 canonical DAG，结构 Eq 继续处理碰撞；排序用完整 ref 对 memo 或等效方式避免共享 DAG 指数展开。要求实现证据包括组合错误优先级、根数加六个常驻 scalar、重复边、unit/空 named 骨架冲突、共享 DAG 排序/Hash、默认 10000 节点和 100000 边精确边界与超限原子性。代码完成后须再次独立审查。

## 注册表与通用 metadata inspector 最终复审

日期：2026-12-08。独立 `review` subagent 只读审核 fd7c52c 相对 cea4410 的 registry 批次，以及 M2-INSPECT 新消费者。结论：APPROVE，无阻断性 P1/P2。审核者未编写被审实现或测试，未运行 MoonBit；源码、API、日志、hash 核对与 diff 检查均 exit 0。

确认批次临时索引和边计数保证原子提交；freeze 临时图失败保持 Open，成功后共享 builder 别名 Frozen；六个核心 scalar、所有 Named 根与可达 Builtin 均计预算。同 key arity/kind/有序骨架及 Unit/空 named 区别符合契约。Hash 使用 canonical DAG，Map 继续结构 Eq，排序 memo 避免共享 DAG 指数展开。Registry/Builder/GraphLimits 为 opaque，数组出口防御性复制。默认10000节点、100000边精确边界、超限原子性与共享 DAG 均有测试。

新增 inspector 仅消费公开 API，用完整 TypeRef visited + worklist 遍历 args、struct 字段、enum tuple/named 引用；节点去重，边保留重数。有限冻结图使队列有界。自递归图计数 (8,3,2,0,0)，新增泛型 enum、容器和互递归后同算法计数 (11,10,5,4,2)，正反注册顺序一致。保留关键字 member 在编译检查发现后改为 field；未减少断言。registry 编译负例加强为读取实际私有字段 frozen/index/nodes，并只接受4028 abstract-type诊断；先前宽松匹配隐患已解决。

审核核对最终 `_build/evidence/registry/report.json`：2026-12-08T12:51:45.093194Z 至 12:51:52.864735Z，SHA256 `33cdcb33c8a5e6cdece77721f0457ec74109aee85d01f8322f35a1190756f608`。46项检查全部 PASS，wasm-gc/js/native debug/release各58/58，共348测试实例；27次编译负例预期exit1。fmt/info/check/release build均exit0，所有源摘要匹配，包含 inspector。精简交接见 `spec/fixtures/m2-registry/handoff.md`。

该批准仅覆盖身份/描述符/registry/metadata inspector 子集；Value、Adapter、walker、生成器、外部模块生成可见性和完整M1/M2/M5门尚未通过。

## Value 标量契约准入审核

独立 review subagent：APPROVE，2026-12-08。只读契约、任务单、锁定标准库与diff检查均exit0；实现与矩阵当时NOT RUN。批准opaque Value六标量受控工厂、标签错误TypeMismatch、未来非标量KindMismatch、空查询路径与1048576文本预算。孤立UTF16 surrogate计宽3并保留原字符串，不使用会abort的字符长度/编码入口。core不依赖registry，后续snapshot仍须前置严格预算和最终完整验证。

实施必须覆盖2/3/4字节及混合精确边界、孤立high/low surrogate及high后接普通字符、合法pair、所有标量身份与错误标签、Int64大于2^53、NaN/正负Infinity/负零、实际私有表示负例、三后端debug/release及API基线。此批准只允许标量编译边界实现，不冻结完整Value/Adapter/walker。

## Value 标量实现最终复审

独立 review subagent：APPROVE，无P1/P2，允许集成。以8c62338为已批准输入契约。Value及ScalarPayload opaque，工厂固定身份，无源对象/回调/可变别名。六查询所有30种错误标签均TypeMismatch且空路径。String显式iter剩余额度计宽，无编码缓冲分配；1/2/3/4字节、混合、孤立high/low surrogate、high接ASCII、合法pair精确边界均覆盖。Int64相邻大数及极值直接往返，Double特殊值用谓词和倒数验证。mbti仅导出批准API，无原始payload/Eq；实际payload负例在三后端均4028 abstract-type。

最终机器报告 `_build/evidence/value-scalar/report.json` SHA256 `c53f3b3e168a573f7b6d01206d693d87ca217b1869e2d880e129d35332aabab0`，49项命令记录全部PASS。wasm-gc/js/native debug/release各67/67，共402个测试实例；30次隔离负例预期exit1；fmt/info/check/release build均exit0。审核核对全部报告源码hash与文件匹配，handoff在执行后新增；详见 `spec/fixtures/m3-value/handoff.md`。审核只读源码/API/报告/hash/日志及diff，exit0，未重复moon矩阵。

批准仅限标量编译边界与已有回归，不证明snapshot/Adapter/可变对象递归隔离/walker或完整M1–M5。首轮runtime因payload enum缺priv而编译失败，已修复，不减少测试。

## 复合 Value 构造与查询契约准入

独立 review subagent：APPROVE，2026-12-08，允许实现M1-VAL-COMPOSITE。首轮审阅提出并修订了enum payload错误路径、逐child TypeRef/深度/节点优先级和case查询签名。最终顺序固定为集合长度→kind→CaseId→payload形状/字段序列→逐child TypeRef→depth→剩余节点；enum已选分支形状/字段错误路径为Case(id)，struct/容器为空。case_id/get_case签名明确。共享子树逻辑预算、复制前拒绝、查询集合防御性复制以及后续snapshot二次registry验证边界均清楚。独立审阅只读契约与任务单，exit0；实现未开始、MoonBit NOT RUN。详见spec/contract.md“复合Value受控构造与查询”。

## 复合 Value 错误码勘误

日期：2026-12-09。独立 `review` agent 只读审核后 APPROVE。原契约“三项检查中任一失败均为 LimitExceeded”误将 TypeRef 比较也包括在内；按同段优先级、第 6 节错误定义和原准入审查结论明确为：TypeRef 不匹配返回 TypeMismatch；深度和节点预算超限返回 LimitExceeded。每个 child 依次执行 TypeRef→深度→剩余节点，当前 child 通过才处理下一个；路径仍按已有 Field/Case/Index 规则。此为原批准行为的文本澄清，不接受新行为或修改既有预期。

审阅者读取 spec/contract.md:180–189、本文原准入结论，exit 0；未编辑文件、未执行 MoonBit。本次批准不替代实现、公共消费者与最终证据的独立复审。

## 复合 Value 实现最终复审

日期：2026-12-09。独立 `review` agent 只读审核 M1-VAL-COMPOSITE 实现、公共消费者、验收脚本与机器证据。结论：APPROVE WITH FOLLOW-UPS，无 P1/P2 阻断。

审核确认：9 个受控工厂与 12 个查询的签名、opaque 性、core 不依赖 registry 与已批准契约一致；工厂错误优先级严格为集合长度→kind→CaseId→payload 形状/字段 ID 序列→逐 child TypeRef（TypeMismatch）→depth（LimitExceeded）→剩余节点（LimitExceeded），路径为 Field/Index/Case 及 enum 前缀；深度 64、节点 100000、单节点子项 10000、字符串 1048576 字节的“达到允许、超过报错”语义与共享子树缓存计数（不递归展开）均符合契约；查询集合防御性复制与二维隔离、标量读取对非 Scalar 返回 KindMismatch、错误标量标签返回 TypeMismatch 均一致；无 FFI/布局/任意 cast/后端属性扫描，诊断不含源值或隐藏成员名称。

审核指出并已处理的 follow-ups：

- 复合 Value 缺专用 opaque 负例（此前复用标量批次 `opaque-value`）。QA 新增 7 条（`spec/fixtures/m3-value-composite/compile-fail.json`），覆盖外部包读取私有 `payload`/`node_count_value`/`depth_value`、结构体字面量伪造节点、对私有 payload 模式匹配、引用/构造 `ValuePayload`/`EnumValuePayload`/`ScalarPayload`。
- 缺空集合正例（零字段 struct、空 Array）。QA 在 `conformance/value_composite_test.mbt` 新增一个 test，未删除或弱化任何既有断言。
- `spec/fixtures/m3-value-composite/handoff.md` 多处过期（时间、报告摘要、两个文件摘要、Node 版本）。QA 按最终一次运行重写。

QA 补齐后重跑验收：命令 `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_value_composite.py`，exit 0；报告 70 条命令全部 PASS，wasm-gc/js/native 各 87/87（debug 与 release），共 522 个测试实例；隔离编译负例 17 条 × 3 后端 = 51 次实测拒绝；`toolchain_status`、`api_baseline_status` 均为 PASS；报告 SHA256 `904008708ba0f434fbe467e01cbc8a3973152a776635fde2021a899c6c64427d`。协调者已独立复核该报告：61 项源摘要中仅 `spec/fixtures/m3-value-composite/handoff.md` 与当前文件不同（报告生成后写入），其余全部匹配。

审核与 QA 均未修改 runtime、契约或旧测试预期；审核未重复 moon 矩阵，只读核对源码、接口、日志与摘要。精简交接见 `spec/fixtures/m3-value-composite/handoff.md`。

该批准仅覆盖复合 Value 受控构造与查询及既有回归；snapshot、typed Adapter、会话预算、Value 对冻结 registry 的最终验证、walker、生成器、外部模块生成可见性以及完整 M1/M2/M3/M4/M5 门仍未通过。

## typed Adapter 与只读快照契约审核（M3-SNAPSHOT）

日期：2026-12-09。独立 `contract_review` agent 只读审核 `spec/contract.md` 新增候选章节“typed Adapter 与只读快照（M3-SNAPSHOT，候选）”。结论：APPROVE WITH FOLLOW-UPS，无 P1。审核者未修改仓库文件，另在 `/tmp` 用锁定工具链建立 13 个探针模块实测语言断言。

审核确认：新增章节与第 5/6/8/9/10 节无实质冲突，M3 退出门（RF-VAL-01、RF-SAFE-01、RF-VIS-01）语义基本全覆盖；条款可用现有已实现 API（core 受控 Value 工厂 + `Registry::lookup`/`descriptors`）实现，不隐含任意 cast、布局读取、FFI、对象身份或动态 adapter 查找表；`core` 不依赖 `registry`、`access` 承担依赖的表述与包结构一致。

审核提出并已修订的 P2：

- 语言事实段落：`--deny-warn` 的 `missing_priv` 断言经审核者 5 种形态未复现。协调者复验后确认可复现（类型未出现在本包公开签名时触发 `E0004`），保留该断言并补全错误码；同时补记 `E4015`（点调用形式被拒）、`Array::copy()` 是实测有效的顶层隔离手段、opaque 的两种机制（非 `pub` 类型或 `priv` 字段）。
- 实现约束：受控上下文类型的每个私有字段 MUST 在定义包内有读取点，否则 `--deny-warn` 下的 `unused_field` 拒绝编译。已写入契约。
- `limits` 上界来源：改为以第 10 节已冻结的“已完成 Value 固定兜底限额”为唯一上界，不再指向第 5 节仍属“建议”的默认值。
- 会话预算失败路径：补充“路径指向触达限额的节点、根触达时为空；实现 MUST NOT 依赖错误路径区分会话预算与工厂固定限额；测试须分别观察两类先触达”。

同时采纳的 P3：walker 自身预算超限返回 `LimitExceeded` 并与消费者回调错误在返回类型上可区分；证据清单补私有哨兵完整输出扫描、`ProjectionUnavailable`/`UnsupportedType` 黑盒 fixture、通用 inspector 报告字段路径与 `TypeRef`；compile-fail 改为可执行的三类拒绝（`E4014` 两次、`E4036`/`E4033`）并保留 `E4028`、`E4091`；类型名标注为“非冻结标识符”。

审核实测要点（锁定工具链）：泛型 adapter + 受控上下文三后端 exit 0；struct/数组别名与 `ArrayView`/`ReadOnlyArray` 不冻结均成立；walker 回调 `Err` 立即终止且预算独立；`Adapter[T]` 参数类型不匹配与同形不同名混用均 `E4014`；外部包结构体字面量伪造 `Adapter[T]` 报 `E4036`/`E4033`；外部包访问 `priv` 字段报 `E4091`。审核另指出：独立公共消费者要能“手写 adapter”，实现批次 MUST 明确 `Adapter[T]` 的对外构造入口（公开工厂或公开字段）。

本批准仅允许按该章节实施 M3-SNAPSHOT 的实现与验收；章节状态仍为“候选”，具体语法、模块路径与函数名由实现批次提交契约修订。生成器（M4）、写入与调用（M6）不在本批准范围。

## M3-SNAPSHOT 实现与机器证据（待独立复审）

日期：2026-12-09。实现批次已按已批准的 M3-SNAPSHOT 契约完成 `access` 包、公共消费者、4 条新 compile-fail 负例与验收脚本，并在 `spec/contract.md` 记录实际 API 语法（`Adapter::new`、`snapshot`、`SnapshotLimits`、`SnapshotSession::descend`、`walk`/`WalkOutcome`）；语义章节未改。并发引入的 `limits.mbt` 提供 `SnapshotLimits`/`SnapshotContext` 预算原语，已作为集成的一部分保留；adapter 使用路径感知的 `SnapshotSession` 包装它。

协调者只读复核最终报告：`MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_snapshot.py` exit 0；82 条命令全部 PASS；三后端 debug/release 各 101/101，共 606 个测试实例；21 条隔离负例 × 3 后端 = 63 次实测拒绝；`toolchain_status` 与 `api_baseline_status` 均为 PASS；报告 SHA256 `46697abc31dcbd5277883a625652458100588340d8d4e36945e5a136b2f363cd`。

该记录是协调者对实现与证据的复核，不是独立实现 review。独立 `review` agent 尚未执行；在完成前，本批不得表述为“实现复审通过”。已覆盖 struct/enum unit/tuple/named、Array/Option/Result、泛型实例、合法递归、源与返回集合隔离、共享源数组、调用者/固定限额、循环预算、`ProjectionUnavailable`/`UnsupportedType`、registry 逐节点拒绝、walker 提前停止与独立预算；生成器、写入/调用及完整 M1/M2/M3/M4/M5 仍为 NOT RUN。

## M3/M4/M5 独立实现审查（首轮 REJECT）

日期：2026-12-09。独立 `review` subagent 只读审查当前提交 `5df55b8`，未修改文件、未执行 checkout/reset/commit；主工作区并发未跟踪 access 测试未纳入结论，实现矩阵在临时 clean clone 中执行。结论：**REJECT**，存在 P1/P2 阻断。

首轮发现：

- P1：M5 文档与工作区/clean-clone 报告哈希不一致，不能把陈旧或 FAIL 报告写成 PASS。
- P1：生成器 `write_output` 会删除未列入 manifest 的额外 `*.generated.mbt` 业务文件，违反“不删除清单外业务代码”。
- P1：集合/节点预算在适配器完成子项编码后才检查；自定义/生成 adapter 可能在集合限额失败前完成大量工作。
- P2：声明名/类型参数未拒绝 `Self` 等 MoonBit 关键字，生成包编译失败。
- P2：生成 struct adapter 对字段使用 `ctx.field(id)` 而非 `descend`，深度检查晚于递归。
- P2：clean-clone 的 release 在 clean-clone 报告写入前运行，导致 blocker 计数被低估；release 还可能复用不匹配 source/contract 的 bench/external 证据。
- P3：m4-schema README 过期、`clone_clean_after` 未纳入成功条件、外部模块生成失败未统一并入 success、部分 checklist 硬编码 PASS。

处置：已按发现修复生成器所有权清理、关键字拒绝、struct adapter `descend`、`SnapshotSession::check_children` 与生成/消费者前置集合检查、clean-clone 标志与证据新鲜度校验；修复后必须重新运行 clean-clone 并再次独立复审。本记录不代表复审通过。

## M3/M4/M5 独立实现复审（待重新执行）

日期：2026-12-09。修复提交为 `2fce192`。协调者只读复核 clean-clone 报告 `_build/evidence/clean-clone/report.json`：source/clone HEAD 均为 `2fce192`，clone 前后均干净，release exit 0；snapshot 612 tests / 82 scenarios、schema 11 scenarios、generator 24 tests / 32 scenarios、每后端 6 个 benchmark、外部 consumer 模块均 PASS。报告 SHA256 `9513e07a22c7a5e13812af8f038fed907862b6e8623ddec6f19b900750647164`。

该复核只证明首轮 REJECT 的机器证据已重跑且修复场景通过；独立实现复审尚未重新执行。独立审查与 API/schema/generator 审阅仍为 NOT RUN，M5 保持 NOT READY。

## M3/M4/M5 独立实现复审（修复后）

日期：2026-12-09。HEAD：`63cb42185558cad189fc3e716982938d5d587372`。

只读声明：独立复审 agent 未修改任何文件，未执行 checkout/reset/commit；主工作区未跟踪的 `access/snapshot_*_wbtest.mbt` 与 `access/zz_probe_wbtest.mbt` 未纳入结论；验证均在临时 clean clone 中执行。

实际命令与 exit code：

- `git rev-parse HEAD`：exit 0，HEAD 为 `63cb421`。
- `git status --porcelain=v1 -uall`：exit 0，仅见上述 3 个未跟踪文件。
- `python3 -m unittest discover -s tools/moonreflect-gen/tests -p 'test_*.py'`：exit 0，26/26 通过。
- `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_release.py --clean-clone-verified`：exit 0；当时因 fresh clone 尚无 bench/external 报告，blockers 为 4 项。
- `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_clean_clone.py`：exit 0；clean-clone PASS，source/clone HEAD 均为 `63cb421`，`clone_clean_before/after=true`，release exit 0；snapshot 612 tests/82 scenarios，schema 11 scenarios，generator 24 tests/32 scenarios，bench 每后端 6 项，external module PASS。
- `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_external_module.py`：exit 0。
- `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_bench.py`：exit 0。
- 随后再次执行 `verify_release.py --clean-clone-verified`：exit 0；`release_status=NOT READY`，blockers 仅剩 `RF-AGENT-01 independent review` 与 `API/schema/generator review`。
- `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_release.py --strict-release`：exit 1，符合 NOT READY 时 strict 门应失败。
- `verify_release.py --clean-clone-verified --strict-release`（新鲜 bench/external 之后）：NOT RUN；复审者被要求中止扩展检查。

复审结论：**APPROVE WITH FOLLOW-UPS**。

首轮 P1 已清除：M5 文档/证据错配已修复；生成器只清理旧 manifest 拥有文件，未拥有业务 `.generated.mbt` 保留；`SnapshotSession::check_children`、生成数组 adapter 迭代前检查与 conformance fixture 证明集合预算拒绝时迭代计数为 0。

首轮 P2 已清除：声明名/类型参数拒绝 `Self` 等关键字；生成 struct adapter 字段递归改用 `ctx.descend`；clean-clone flag、source/contract 新鲜度、FAIL→blockers、`clone_clean_after`、external 生成失败与 contract revision 均已纳入证据门。

P3 follow-ups：正式发布签收前应刷新最终 HEAD 的 clean-clone 证据哈希与 candidate revision；`m4-plan.md` 的“未完成”表述可在签收时同步；本记录不构成单独的 API/schema/generator 跨角色审阅签收。

是否清除首轮 REJECT：**是**。首轮 P1/P2 均已真实、充分修复，首轮 REJECT 可清除。

M5 阻断：独立实现审查阻断**可清除**；API/schema/generator 审阅阻断**不可由本记录清除**，仍需单独签收。M5 继续保持 NOT READY。

## API/schema/generator 独立审阅（944ece9，首轮 REJECT）

日期：2026-12-09。HEAD：`944ece98b08ad92a6f005047c34a3ab1b0a58949`。独立审阅 agent 未修改文件、未执行 checkout/reset/commit；临时 clean clone 中 26 个 Python 测试、verify_generator 32 场景、verify_schema 11 场景、verify_external_module 三后端 debug/release、verify_clean_clone 均 exit 0。

结论：**REJECT**。实现主体通过，但以下阻断未清除：

- P1：文档与 clean-clone 证据仍指向 `2fce192`，HEAD 为 `944ece9`；generator/schema 机器报告中的源摘要早于当前实现；`--independent-review-approved` 仅靠 CLI 开关，不记录签收 HEAD、审阅记录哈希或身份，不能作为充分证据。
- P2：schema 错误缺少输入文件相对路径；输出目录内文件 symlink 可被跟随；Python 3.11+ 再生成依赖未在发布说明列明。
- P3：`main.py`/`schema_model.py` 模块说明仍称“checkpoint / 不生成源码”；交付文档“未完成”段混淆实现检查点与发布门。

通过项：公共 API 保持 opaque/private-field，无任意 cast/FFI/布局入口；schema 严格性与源图/公开图区分通过；generator 所有权、确定性、事务回滚、descend/check_children 与外部 consumer 模块通过。

处置：已补输入源路径诊断、拒绝输出文件 symlink、更新工具说明与 Python 3.11+ 依赖说明，并要求 release 门附带重复可验的 review evidence 路径与摘要；修复后需重新审阅签收回执。本记录不构成 API/schema/generator 审阅通过。

## API/schema/generator 修复后验证（复审未签收）

日期：2026-12-09。修复提交 `4237785` 的 clean-clone 证据：source/clone HEAD 一致且克隆前后干净；snapshot 612 tests/82 scenarios、schema 11 scenarios、generator 24 tests/32 scenarios、每后端 6 个 benchmark、外部 consumer 模块均 PASS。`_build/evidence/clean-clone/report.json` SHA256 `171ae229b9bc5b5690066560f75a4de0db863168ebd2d658e0760dad56a9c6ef`。

新的独立复审 agent 被启动后未产出可签收结论并被关闭。按“未运行不得写 PASS”的约定，API/schema/generator review 仍为 NOT RUN，M5 保持 NOT READY；不得把机器测试 PASS 当作独立审阅通过。
