# M1 分批任务与所有权

契约输入：draft-0.1；身份接口细化见 `spec/contract.md` 的 M1 实现记录。
当前目标为按 M1 → M5 实现 MVP，M6 为未启用的独立扩展；分批提交不代表整个里程碑完成。

| 任务 | 需求 | 写入负责人/范围 | 依赖 | 验证与交接 |
| --- | --- | --- | --- | --- |
| M1-CONTRACT | RF-ID-01、RF-ERR-01、RF-AGENT-01 | 协调者：spec/contract.md、docs/delivery/、README.md、moon.mod、.gitignore | draft-0.1 | 独立 contract_review 审查后才同步实现；记录接口细化、工具链与未完成门 |
| M1-IDENTITY | RF-ID-01、RF-ERR-01、RF-SAFE-01 | runtime agent：core/ | M1-CONTRACT 审查 | 三后端 check/test debug+release/build release、fmt、info；TypeKey 非法输入、Builtin arity、结构相等、args 复制、深度边界 |
| M1-QA | RF-ID-01、RF-BE-01、RF-AGENT-01 | QA agent：scripts/、conformance/、spec/fixtures/ | M1-IDENTITY API | 独立公共消费者；证据脚本保留退出码和测试数；负例隔离；其余里程碑场景标 NOT RUN |
| M1-REVIEW | RF-AGENT-01 及以上需求 | contract_review：只读 | 契约与实现 diff | 独立审查问题、行号、验证记录；不能替实现者改预期 |

禁止跨所有权改文件、自动更新 golden、代他人提交。公共接口变动先交协调者与独立 reviewer；各 agent 不自行提交，协调者审核后按部分集成提交。

工具链使用 `/home/onenewcode/.moon/bin` 中实际 CLI，shell 显式添加 PATH。当前版本 moon 0.1.20261207 (454d7df)，moonc v1.0.0-rc2+ca74ebe6d；与研究基线不同，不继承旧探针结论。标准库来自同一安装，无第三方 runtime 依赖。QA 脚本须检查版本并拒绝静默升级。

M1 后续门尚未完成：描述符/registry/Value/Adapter 编译边界、外部独立模块生成可见性原型、生成命名映射、walker 停止语义、完整 fixture 清单和资源压力证据。身份分批通过不能称为 M1 全部冻结。

## 下一批：描述符

M1-META（RF-META-01/RF-ID-01/RF-VIS-01/RF-ERR-01）：输入为契约的“描述符接口细化”（独立审查后实施），runtime 唯一写 core/metadata.mbt、core/metadata_wbtest.mbt、core/pkg.generated.mbti；禁止改 identity 实现与其他 agent 目录。QA 唯一写 conformance/metadata_test.mbt、spec/fixtures/m2-metadata/、scripts/verify_metadata.py；协调者负责规范、README、docs/delivery/。依赖 a4e3380 的身份 API。失败案例：非法ID/name/arity/ref kind，重复ID/name，payload形状，空公开enum，局部FieldId跨case合法，输入/出口数组隔离、集合预算。执行逐后端 check/debug+release tests/release build、fmt、info和opaque负例；交接命令/exit/数量/摘要。独立 contract_review 先审契约，再审代码。该批尚不完成M1/M2整里程碑。

## 剩余集成顺序

1. 描述符批次通过后实现 registry 原子注册、引用解析与冻结（M2），再建立通用 metadata inspector。
2. 在公开接口实现前继续完成 M1 的 Adapter/Value 受控构造与 walker 契约和编译原型，以及生成封装的独立外部模块原型；M1 的完整退出门不得以已完成身份/描述符代替。
3. M3 先手写 adapter 证明深层隔离与预算，独立 QA 验证公共查询；再让 generator agent 负责 M4 schema/parser/render/transaction。
4. M5 根据逐需求证据审核全部必须场景并更新 README/支持矩阵，不自动发布。M6 继续保持关闭。

## M1-REG / M2 注册表批次

契约：本文件新增时的 spec/contract.md“注册表编译边界与 M2 实施细化”，独审后实施。需求 RF-REG-01/RF-META-01/RF-ID-01/RF-VIS-01/RF-ERR-01/RF-SAFE-01/RF-BE-01。

- 协调者唯一写 spec/contract.md、docs/delivery/、README.md 和根清单；保持公共契约单一集成。
- runtime agent 唯一写 registry/（包括 moon.pkg、实现、白盒测试、mbti），依赖已提交 core API，额外授权仅在 core/identity.mbt 增加经契约审核的 Hash impl、在 core/identity_wbtest.mbt 增加 Eq/Hash一致性测试并用 moon info 更新 core/pkg.generated.mbti；不得更改既有工厂行为或QA文件。其他 core API 变化先提案。
- QA agent 唯一写 conformance/registry_test.mbt、conformance/moon.pkg、conformance/pkg.generated.mbti、spec/fixtures/m2-registry/、scripts/verify_registry.py；可授权最小修改 scripts/verify_identity.py 以包含 registry 源码/隔离负例依赖，保持既有默认行为。禁止修改实现、规范和旧预期。
- contract_review 独立只读：先审规范diff，再审实现/公共消费者/脚本/证据，不修改被审文件。

输入/输出API及计数见契约；依赖2c4ae23身份/描述符。必测：batch原子与幂等/冲突、Builtin拒绝、freeze失败补全重试、Frozen别名、正反递归图、args也是公开边、同key骨架/arity、Builtin合成/未知容器、集合隔离、节点/边默认精确边界和严格小预算、注册顺序的规范化输出。运行fmt/info、三后端check/debug+release test/release build、所有既有负例与registry封装负例；交接记录真实退出码、测试数、hash、限制与独立审核。该批不宣称M1完整或完整M2前置门已满足。

## M2-INSPECT / 注册表最终交接

契约输入：cea4410 注册表细化；实现依赖 fd7c52c。需求 RF-META-01/RF-REG-01/RF-SAFE-01/RF-AGENT-01。inspector agent 唯一写 `conformance/inspector_test.mbt`，禁止改 runtime、规范与其他测试；同一通用算法从 registry 的公开 API 遍历完整 args、字段和各 payload 引用，用结构化 visited 集合终止递归，加入新类型不得更改算法。输出非序列化结构检查计数，覆盖自递归、互递归、泛型 enum、三种 payload 和注册顺序。

QA agent 唯一写 `spec/fixtures/m2-registry/` 及 `docs/delivery/registry-handoff.md`，负责矩阵重跑和证据；允许将封装负例加强为读取实际私有字段并仅接受 abstract-type 诊断。独立 review agent 仅读实现、消费者与最终证据。协调者唯一写 README、任务单、审查记录并集成提交/推送。验证：`python3 scripts/verify_registry.py`（锁定 CLI，fmt/info、三后端 check/debug+release test/release build、27 次隔离负例）；交接列真实测试数、退出码、源摘要、证据位置和未完成门。不得复用 inspector 加入前的 57 测试报告证明新增消费者。

## M1-VAL-SCALAR

输入契约：spec/contract.md 的 Value 标量编译边界（独立审阅后实施），依赖55f9117。需求 RF-VAL-01/RF-ERR-01/RF-SAFE-01/RF-BE-01/RF-AGENT-01。协调者唯一写规范/任务单/README/审查记录。runtime agent 唯一写 core/value.mbt、core/value_wbtest.mbt、经moon info生成core/pkg.generated.mbti；不得改身份/描述符/registry。QA agent 唯一写 conformance/value_test.mbt、spec/fixtures/m3-value/、scripts/verify_value.py；不得修改实现或旧预期。review agent 只读，先审契约再审实现/证据。公共API及错误/预算见契约。验证入口继承已有锁定CLI验收器，包含旧负例及新Value负例；fmt/info、三后端check、debug/release tests、release build，逐项记录退出码/数量/hash。交接写spec/fixtures/m3-value/handoff.md，尚未实现的snapshot/Adapter/walker必须保持NOT RUN。

## M1-VAL-COMPOSITE

契约输入：spec末尾“复合Value受控构造与查询”，独审后实施；依赖bfdcbc9。需求RF-VAL/VIS/ERR/SAFE/BE/AGENT各01。runtime（inspector agent）唯一写core/value.mbt、core/value_composite.mbt、core/value_composite_wbtest.mbt、moon info生成core/pkg.generated.mbti；不得改身份/描述符/registry/旧白盒断言。QA唯一写conformance/value_composite_test.mbt、spec/fixtures/m3-value-composite/、scripts/verify_value_composite.py；不得改实现和旧测试预期。协调者写规范、任务单、README及审查记录。review只读先审契约再审代码/公共消费者/最终证据。验证复用锁定CLI验收器并包含全部既有负例：fmt/info、wasm-gc/js/native check/debug+release test/release build；必须覆盖契约全部构造/查询、错误优先级/路径、二维输入出口隔离及默认精确边界。记录真实数量/退出码/hash，交接spec/fixtures/m3-value-composite/handoff.md。snapshot前置预算/registry最终验证和typed Adapter另批实现，不计本批完成。

## 2026-12-09 上游同步与复合 Value 实施

基线已从 c26d4a2 快进到上游 41f9f3c（11 个提交）。Git HTTPS 连接超时后，经 GitHub API 获取缺失对象，逐 blob/tree/commit 按 Git 对象格式校验 SHA-1，验证完整连接与祖先关系后快进；未改写上游历史。工作区同步前无未提交改动。

本轮延续 M1-VAL-COMPOSITE 的原所有权：协调者维护规范/任务单/工具链与 README；runtime 唯一写 core/value.mbt、core/value_composite.mbt、core/value_composite_wbtest.mbt 及 moon info 的 core/pkg.generated.mbti；QA 唯一写 conformance/value_composite_test.mbt、scripts/verify_value_composite.py、spec/fixtures/m3-value-composite/；review 只读独立审核契约、实现、API 和最终机器证据。禁止覆盖他人文件或修改旧测试预期。输入仍是上游已批准的复合 Value 契约，加本轮独立批准的 TypeMismatch 文本勘误。

验证入口 `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_value_composite.py`：fmt/info、wasm-gc/js/native 各 check/debug test/release test/release build、全部既有隔离负例，交接 evidence/report.json 和 fixture handoff 中记录退出码/数量/摘要。Adapter、snapshot、walker、生成器等后续门保持未完成；本批不代替完整 M1/M2/M3/M5 验收。

## M3-SNAPSHOT：typed Adapter 与只读快照

契约输入：`spec/contract.md`“typed Adapter 与只读快照（M3-SNAPSHOT，候选）”，已经独立 contract_review 审核（APPROVE WITH FOLLOW-UPS，4 处 P2 与若干 P3 已修订入契约，见 `docs/delivery/m1-review.md`）。需求 RF-VAL-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01、RF-AGENT-01。依赖本轮已验收的复合 Value 批次（`core/value.mbt`、`core/value_composite.mbt`）与已冻结 `registry` API。

所有权：

- 协调者唯一写 `spec/contract.md`、`docs/delivery/`、`README.md`、根清单；实现批次的语法/模块路径/函数名修订由协调者集成后再送独立审查。
- adapter/runtime agent 唯一写新 `access/` 包（`moon.pkg`、实现、`access_wbtest.mbt`、经 `moon info` 生成的 `access/pkg.generated.mbti`）；不得改 `core/`、`registry/`、`conformance/`、`scripts/`、既有 fixture。`core` 继续不依赖 `registry`；`access` 依赖 `core` 与 `registry`。
- QA agent 唯一写 `conformance/` 下的新消费者测试（如 `conformance/snapshot_test.mbt`）、`conformance/moon.pkg`（仅在需要新增 import 时）、`spec/fixtures/m3-snapshot/`、`scripts/verify_snapshot.py`；不得改实现、契约与旧预期。
- review agent 只读：先审契约修订，再审实现、公共消费者与最终证据。

实现要点（必须与契约逐条对应）：

- `Adapter[T]` 保留 `T`，对外必须有明确构造入口（公开工厂或公开字段），使独立公共消费者能手写 adapter；不得提供任意 cast 入口。
- 快照入口返回 `Result[Value, ReflectError]`；`limits` 只能收紧，上界为已冻结兜底限额（深度 64／节点 100000／单节点子项 10000／字符串 1048576 字节）。
- 预算上下文为 opaque 类型加受控方法；每个私有字段在定义包内必须有读取点（`--deny-warn` 约束）。
- 递归前/分配前检查预算；失败不返回部分快照；循环源值以 `LimitExceeded` 终止；会话预算失败路径指向触达节点。
- 只投影 opt-in 公开成员；未公开分支返回 `ProjectionUnavailable`，路径停在最近公开父节点且不含隐藏名称/ID。
- 返回前逐节点对冻结 `registry` 验证结构一致性。
- 通用 walker 只访问 `Value`，使用独立预算域，支持回调错误提前停止；新增类型无需改 walker。

验证入口（待实现后由 QA 建立并固定）：`MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_snapshot.py`，复用锁定 CLI 验收器：fmt/info、wasm-gc/js/native 各 check/debug test/release test/release build、全部既有隔离负例与本批新增负例。交接写 `spec/fixtures/m3-snapshot/handoff.md`，记录退出码、实际测试数、摘要与 NOT RUN 项。

本批不包含 schema 生成器（M4）、原对象写入与动态调用（M6）；完整 M1/M2/M3/M5 验收仍不因此通过。

## 2026-12-09 M3-SNAPSHOT 实现记录

实现基线：`7ebc826`（复合 Value 批次）。新增 `access/`：opaque `Adapter[T]`、`SnapshotLimits`/`SnapshotContext` 预算原语（`limits.mbt`）、opaque `SnapshotSession`（受控标量/复合构造、路径累积、`descend` 递归前深度检查）、`snapshot`、`WalkLimits`、`ValueVisitor`、`WalkOutcome` 与 `walk`。`access` 依赖 core 与 registry；core 仍不依赖 registry。递归 adapter MUST 使用 `SnapshotSession::descend`；`Case` 只累积路径，不额外计深度。

公共消费者新增 `conformance/snapshot_test.mbt` 与 `conformance/moon.pkg` 的 access/debug import；QA 新增 `spec/fixtures/m3-snapshot/`（4 条 compile-fail 负例与 support model）及 `scripts/verify_snapshot.py`。`scripts/verify_identity.py` 仅增加 fixture support 目录物化逻辑，不改变既有负例预期。契约新增实际 API 实现记录，语义未改。

最终命令 `MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin python3 scripts/verify_snapshot.py` exit 0：82 条命令全部 PASS；wasm-gc/js/native 各 check、debug test、release test、release build 通过；每后端 101/101 测试，共 606 个测试实例；21 条隔离负例 × 3 后端 = 63 次实测拒绝。报告 `_build/evidence/snapshot/report.json`，SHA256 `46697abc31dcbd5277883a625652458100588340d8d4e36945e5a136b2f363cd`。精简交接见 `spec/fixtures/m3-snapshot/handoff.md`。

独立实现复审仍待安排；本记录不宣称 review 已通过。生成器（M4）、写入/调用（M6）、完整 M1/M2/M3/M4/M5 与发布验收保持 NOT RUN。
