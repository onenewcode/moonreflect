# M1 身份子集 fixture 清单

输入契约：`spec/contract.md` §2、§6、§10；任务 M1-QA。此目录不是完整 M1/MVP 验收记录。

| 场景 ID | 需求 | 消费入口 | 状态 |
| --- | --- | --- | --- |
| nominal-key | RF-ID-01 | conformance 身份测试：namespace/name/version 和结构相等 | 已实现，执行证据见 handoff.md |
| builtin-arity | RF-ID-01、RF-ERR-01 | conformance：所有 BuiltinTag 正确/错误参数数 | 已实现，执行证据见 handoff.md |
| generic-order | RF-ID-01 | conformance：Box[Int]/Box[String]、参数顺序 | 已实现，执行证据见 handoff.md |
| identity-alias-isolation | RF-ID-01、RF-SAFE-01 | conformance：输入与输出参数数组修改 | 已实现，执行证据见 handoff.md |
| depth-boundary | RF-ID-01、RF-ERR-01 | conformance：深度64成功、65为 LimitExceeded | 已实现，执行证据见 handoff.md |
| named-args-boundary | RF-ID-01、RF-ERR-01 | conformance：10000参数成功、10001失败 | 已实现，执行证据见 handoff.md |
| shared-wide-DAG | RF-ID-01、RF-SAFE-01 | conformance：重复10000边子DAG令工作预算超限，返回 LimitExceeded | 已实现，执行证据见 handoff.md |
| error-path-isolation | RF-ERR-01 | conformance：Field/Case/Index 模式匹配与路径复制 | 已实现，执行证据见 handoff.md |
| opaque-ref | RF-ID-01、RF-SAFE-01 | compile-fail 独立临时模块：外包不可读取 TypeRef repr | 已实现，执行证据见 handoff.md |

从仓库根执行 `moon -C tools/moonreflect-dev run src --target native -- identity`。工具使用锁定 CLI，逐个运行 runtime 的三后端 check、debug/release test、release build 与隔离负例；根 `_build/evidence/identity/report.json` 保存命令、退出码、执行数和候选摘要。handoff 中的旧布局记录仅为历史。

完整 M1 中的生成类型独立外部模块可见性、描述符/Value/Adapter 骨架、walker 及事务原型均为 NOT RUN。M2 注册闭包/冲突/原子性、M3 快照隔离、M4 schema/生成和 M5 完整符合性均为 NOT RUN，不能从本子集通过推断其完成。
