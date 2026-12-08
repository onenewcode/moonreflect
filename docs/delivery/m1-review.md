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
