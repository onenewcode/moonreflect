# M2-REG-QA 验收交接

任务：M2-REG-QA；需求 RF-REG-01、RF-META-01、RF-ID-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01、RF-AGENT-01 的身份／描述符／注册表子集。输入契约为 `spec/contract.md` 注册表编译边界细化；契约 SHA256：`988584d1242beaf1adc885edcd039f76f710456eb8272f168aa398ad85fcd52c`。

QA 独立执行，未修改runtime、测试预期或验收脚本，未提交 Git。初始允许写入范围为本 fixture 目录的文档及 `docs/delivery/registry-handoff.md`；协调者后续授权强化registry封装负例与manifest（读取真实私有字段index/nodes，仅匹配实际CLI的[4028] abstract type诊断）并执行moon fmt。inspector保留字修复由协调者完成；独立代码审查由另一 reviewer 负责，QA 结果不替代其结论。

执行命令：`PATH=/home/onenewcode/.moon/bin:$PATH python3 scripts/verify_registry.py`，整体 exit 0。执行时间为 2026-12-08T12:51:45.093194Z 至 12:51:52.864735Z；被测 Git 基线 `fd7c52c362c4fbee527874c3432611af3c024476`。锁定 moon/moonc 版本检查通过；工具版本见 `docs/delivery/toolchain.md`，标准库 manifest 与 builtin 接口摘要记录于机器报告。

| 后端 | check | debug test | release test | release build | 独立封装负例 |
| --- | --- | --- | --- | --- | --- |
| wasm-gc | exit 0 | exit 0，58/58 | exit 0，58/58 | exit 0 | 9/9 预期拒绝，各 exit 1 |
| js | exit 0 | exit 0，58/58 | exit 0，58/58 | exit 0 | 9/9 预期拒绝，各 exit 1 |
| native | exit 0 | exit 0，58/58 | exit 0，58/58 | exit 0 | 9/9 预期拒绝，各 exit 1 |

实际共 348 个测试实例：每次 core 身份10＋描述符5、registry白盒6、conformance身份7＋描述符8＋registry21＋inspector1，共58，三个后端各执行 debug/release。另27次预期编译拒绝不计入运行测试。`moon fmt --check` 和 `moon info` 均 exit 0，生成接口与基线完全相同。负例覆盖 TypeKey、TypeRef、FieldDesc、CaseDesc、CasePayload、TypeDesc、RegistryBuilder、Registry、GraphLimits 的外包内部表示访问；诊断已逐份保留，隔离临时模块不污染主模块。

独立公共消费者覆盖 batch 原子性、幂等与冲突、Builtin 拒绝、按输入项执行的错误优先级、Frozen 别名、freeze失败后补充缺失引用重试、有限自递归与容器闭包、公开泛型 args 引用边、声明 arity/骨架一致性、unit/空 named 区分、局部 FieldId、输入和出口集合隔离、规范化排序及共享 DAG 压力。严格小预算分别验证常驻六个 scalar、合成节点、重复引用边、enum payload 和类型参数边；默认预算以9994个Named＋6 scalar精确达到10000节点，增加一个节点 freeze失败且保持Open；10个各10000字段的根达到100000边，再增加一条边在 add_batch 原子拒绝。batch长度10000/10001有精确边界；共享DAG排序及Hash/Eq构造历史一致性有独立场景。

机器报告：`_build/evidence/registry/report.json`，SHA256 `33cdcb33c8a5e6cdece77721f0457ec74109aee85d01f8322f35a1190756f608`。46条命令记录包含命令、退出码、实际测试数、需求ID及日志位置；执行完成后立即核对报告内所有源码摘要均与文件匹配。以下为本批关键文件摘要：

| 文件 | SHA256 |
| --- | --- |
| `core/identity.mbt` | `2858b7246db6d4ae8f674adff5e0f7ff7fe210beff061f39f0318a7fbd6c7191` |
| `core/identity_wbtest.mbt` | `7cbabb9f8cec8ed1e33c4aad656d33a3fadb727cc1cf1a205e649606e52c4049` |
| `core/pkg.generated.mbti` | `de61a551cc1aa821172d967c45577041d201bd5518dc8f2f2f87287b1779fe33` |
| `registry/registry.mbt` | `c097e5fe03ef1bdfa6760a8ff2b1779cd49e4993c4ad7b04a66d9abea5d96c89` |
| `registry/registry_wbtest.mbt` | `c918c7f246da5dd40c70977197c0c4828488672d6e0e83547ea3e76e6b8e00d2` |
| `registry/pkg.generated.mbti` | `975b2e0265f9000b44cb694462c7f15b885aeeb60e2e544b1e12a0c847e43e38` |
| `conformance/registry_test.mbt` | `680d63413d21e81f63c4dc1316a9cd49fc1120fb68bb8c3799b56ea3a585f5d8` |
| `conformance/inspector_test.mbt` | `ec53cdffbcc3e203d223a8f1190283fdf6828800226c063e27c8a3ea1dfbb8c8` |
| `scripts/verify_identity.py` | `e0e6bca0c986795033438eaaa76b28a1940b5e7100f8acfe930a343e20309ded` |
| `scripts/verify_registry.py` | `68043be72a14c643d4997e542c92bb33d608fb9978fc26c3e5008434114ed63a` |

限制：本批证明当前注册表编译边界，不完成完整M1/M2前置门；Value／typed Adapter／walker、独立外部模块生成可见性、M4生成器和M5完整发布验收均 NOT RUN，M6未启用。本次含通用metadata inspector，验证新增enum/generic/container及互递归metadata后无需修改inspect函数，并比较不同注册顺序的统计结果。该例是元数据消费者，不代替M3 Value walker。此 handoff 是执行后生成的交接文档，不属于被测实现。

追溯：首次仅注册表验收57/57通过。加入inspector及强化负例后的首轮失败（reserved_keyword member、未格式化及负例误匹配E4028，而真实CLI为[4028]），完整失败日志保留在 `_build/evidence/registry-first-inspector-attempt/`；修复上述实际问题后才执行本交接记录的最终58/58矩阵，未删除断言或放宽行为预期。handoff在最终执行前的旧内容纳入机器报告摘要，本文执行后更新，属于证据文档更新而非被测代码修改。
