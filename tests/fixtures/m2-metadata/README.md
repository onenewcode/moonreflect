# M1-META 描述符子集 fixture 清单

任务 M1-META，输入为 `spec/contract.md` 的“描述符接口细化”。对应 RF-META-01、RF-ID-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01（子集）。下列场景已由公共消费者与隔离编译负例执行；具体命令、数量和摘要见 handoff.md。

| 场景 ID | 必须观察的行为 | 状态 |
| --- | --- | --- |
| field-case-validation | 正 ID、Unicode 非空公开名称合法；零/负 ID、空名称为 InvalidDescriptor | PASS，见 handoff.md |
| payload-shapes | unit、非空tuple、空named彼此有区别；空tuple无效；不适用查询为KindMismatch | PASS，见 handoff.md |
| declaration-shape | Named struct/enum合法；传Builtin为InvalidDescriptor；负/不匹配arity为InvalidArity | PASS，见 handoff.md |
| builtin-descriptors | 六标量与三容器kind固定；传Named为InvalidDescriptor | PASS，见 handoff.md |
| duplicate-members | struct fields、named payload fields、enum cases分别检查重复ID和重复名称，报DuplicateMember | PASS，见 handoff.md |
| public-empty-enum | 空公开enum合法，不添加虚假case；查询缺case为UnknownCase | PASS，见 handoff.md |
| local-field-scope | 两case可复用FieldId，各case内部仍分别验证唯一性 | PASS，见 handoff.md |
| ordered-structural-equality | 完整ref、arity、有序成员和payload形状都参与Eq；成员顺序保留 | PASS，见 handoff.md |
| descriptor-isolation | 构造后修改原fields/cases/items数组、查询后修改返回数组，不影响描述符 | PASS，见 handoff.md |
| metadata-query-errors | struct/enum/payload不适用查询为KindMismatch；有效形状未知ID为UnknownField/UnknownCase | PASS，见 handoff.md |
| metadata-collection-boundaries | struct fields、enum cases、named fields、tuple items每集合10000成功，10001为LimitExceeded | PASS，见 handoff.md |
| opaque-metadata | 独立临时模块的消费者不能读取描述符内部表示 | PASS，见 handoff.md |

描述符无registry行为；注册图解析、冻结/冲突/累计预算、Value/Adapter、生成器及完整M1/M2退出门均 NOT RUN。源schema非空enum与公开投影空enum的约束不同，本批仅检验runtime公开描述符。

从仓库根执行 `moon -C tools/moonreflect-dev run src --target native -- metadata`，复用参数化身份矩阵，运行 runtime 测试和身份/描述符隔离负例。根证据目录为 `_build/evidence/metadata/`；handoff 内旧布局数量及命令仅作历史。
