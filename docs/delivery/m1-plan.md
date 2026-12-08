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
