# M1-META QA 交接

任务：M1-META。需求：RF-META-01、RF-ID-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01（identity+metadata 子集）、RF-AGENT-01。

允许写入：conformance/metadata_test.mbt、spec/fixtures/m2-metadata/、scripts/verify_metadata.py；经协调者明确授权，scripts/verify_identity.py 仅参数化共享验证逻辑，保留旧默认行为。未修改 runtime、规范或旧身份证据。未提交 Git。

执行时间：2026-12-08T11:29:00.189397+00:00。契约SHA256：`53fc3d5d2473f0a7b0e0e6a333e635df15f4a0f890f41b68807a692c7f663626`；执行时Git基线：`a0ec3936add6d0f1953984e9bac4fbd5bc77ab3f`，新实现尚待集成提交。以下摘要固定被测内容：

| 文件 | SHA256 |
| --- | --- |
| `core/identity.mbt` | `f7bcfa698c3431e8b04f035bf77f452a413e67a7ed01aac91a9c4477ad7b872a` |
| `core/identity_wbtest.mbt` | `5795c816756c6101a5ca03ca5facde51a2b86972989434bdda2020bc09d98377` |
| `core/metadata.mbt` | `bd414b86b70d37d17765ae2c3d9b8b7f70a8684cec0e7031b8c707a861c58ee4` |
| `core/metadata_wbtest.mbt` | `9386ee2abdeb204467aae92b0085a20cbd13d7efaafac712efda9d1d9de83d07` |
| `core/pkg.generated.mbti` | `279cb6717aa3db02c8b7f72e16cabb5638cf4d39bf5b7c3f922daab34ebfa63c` |
| `conformance/metadata_test.mbt` | `38531efd35388a8f78569f4800a435f53ad6c8ac01d3bae77f14d72cb14f16a6` |
| `scripts/verify_identity.py` | `59958d7b0d708247959473e5684ca8e80a731329013cc1353388e26b7b5eefb6` |
| `scripts/verify_metadata.py` | `894eeaf76ad1c550d67e958be4c2d9a9b97579bc97ae57568db7531e3bf28430` |
| `spec/fixtures/m2-metadata/README.md` | `260982f653445441f96e055aef3ed1f96c162131be4d0d8a598562059c5c524d` |

工具链：moon 0.1.20261207 (454d7df)、moonc v1.0.0-rc2+ca74ebe6d、moonrun 0.1.20261207、Node v24.20.0、Debian cc 14.2.0。CLI检查严格匹配锁定版本；标准库manifest及builtin接口摘要随机器报告记录。

命令：`python3 scripts/verify_metadata.py`；实际 exit 0。参数化共享矩阵运行全模块 identity+metadata，两个独立负例manifest都执行。run记录包含本批完整需求ID，scenario按manifest组名隔离。

| 后端 | check | debug test | release test | release build | compile-fail |
| --- | --- | --- | --- | --- | --- |
| wasm-gc | exit 0 | exit 0，29/29 | exit 0，29/29 | exit 0 | 6/6预期拒绝，各exit 1 |
| js | exit 0 | exit 0，29/29 | exit 0，29/29 | exit 0 | 6/6预期拒绝，各exit 1 |
| native | exit 0 | exit 0，29/29 | exit 0，29/29 | exit 0 | 6/6预期拒绝，各exit 1 |

共174个测试实例：core身份9+描述符5、conformance身份7+描述符8，三个后端各debug/release运行。另18次预期编译拒绝，不计入运行测试数。格式检查、API集合/内容检查均exit 0。编译负例覆盖TypeKey/TypeRef/FieldDesc/CaseDesc/CasePayload/TypeDesc的外包内部表示访问；临时模块隔离，不污染主模块。

描述符黑盒覆盖Unicode名/非法ID/空名、Builtin和Named身份形状、arity与错误优先级、独立重复ID/名称、unit/tuple/named区分、空公开enum、case内部FieldId作用域、成员顺序和结构Eq、输入/出口集合隔离、所有成员集合10000/10001边界、UnknownField/UnknownCase与KindMismatch。

完整日志：`_build/evidence/metadata/report.json`及同目录逐命令日志。报告包含全部相关源码、契约、fixture摘要以及执行命令/退出码/真实测试数。该handoff为执行后生成，不属于被测实现；README已在执行前定稿并纳入摘要。

限制：描述符仅提供本地验证与查询，不证明注册表闭包/冻结/冲突/全图预算。完整M1剩余API/外部生成可见性/walker/事务原型及M2–M5完整验收仍NOT RUN，M6未启用。独立review由contract_review执行后由协调者记录，QA通过本身不是独立审核结论。
