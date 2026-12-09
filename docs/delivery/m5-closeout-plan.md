# M5 审阅与发布门收敛任务单

日期：2026-12-09。协调负责人：root。输入基线：`e789b0833cc331196016bc68e7921c7ff6461e9a`，契约 `draft-0.1`（SHA256 `9c7bdd6d98ce07f6606c973fef42cf5f735500caae475792189bd8923752174c`）。先 fetch 并核对上游祖先关系，再按完成块提交；不将未跟踪的 access 测试纳入交付。

## 分工与依赖

| 任务 | 负责人 | 需求 | 允许写入 | 依赖与交接 |
| --- | --- | --- | --- | --- |
| M5-API-REVIEW | api_review 独立 agent | RF-ID-01 / RF-VIS-01 / RF-GEN-01 / RF-SAFE-01 / RF-AGENT-01 | 只读；临时目录探针 | 读取契约、schema、公共 API、generator、既有修复与证据，交付带行号的发现或明确批准及核查命令；root 保存原始结论 |
| M5-RUNTIME-REVIEW | runtime_review 独立 agent | RF-VAL-01 / RF-ERR-01 / RF-SAFE-01 / RF-AGENT-01 | 只读；临时目录探针 | 核对 core/registry/access 与 adapter/walker、现有已提交测试，交付发现、范围和结论；不改写实现 |
| M5-QA-GATE | qa_review 独立 agent | RF-BE-01 / RF-GEN-01 / RF-AGENT-01 | 只读；临时目录探针 | 审查 release/clean-clone 的签收、新鲜度和实际测试计数，交付可复现失败及验收建议 |
| M5-GATE-IMPL | root | RF-AGENT-01 / RF-BE-01 | `scripts/verify_release.py`、`scripts/verify_clean_clone.py`、发布门测试、`docs/delivery/`、`docs/acceptance/02-release-checklist.md`、README.md | 根据独立发现实现可验证签收与证据链；不修改 runtime、generator 或生成物；涉及规范行为变更先修订契约并独立审阅 |

所有 agent 先读 README、契约、开发计划；同一文件只有 root 可写。若审阅发现 runtime/generator 需要修复，由协调者另行分配文件所有权。公共 API、schema 输入和快照语义在本任务保持已批准契约；发布门不可因 CLI 布尔开关或任意现存文件即签收。

## 验证与失败案例

- 锁定工具链：`MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin`；实际版本必须匹配 `docs/delivery/toolchain.md`。
- `python3 -m unittest discover -s tools/moonreflect-gen/tests -p 'test_*.py'`；新增发布门测试另列实际入口。
- `python3 scripts/verify_clean_clone.py`：从已提交代码重跑三后端 snapshot/schema/generator、外部 consumer 与 benchmark，不将主工作区未跟踪文件当作证据。
- `python3 scripts/verify_release.py --strict-release`：缺审阅、错误/陈旧/损坏回执、陈旧 bench/external/clean-clone、子套件失败均不得 READY；完整有效证据才可 exit 0。
- 若修复涉及 runtime/adapter/generator，执行对应三后端 debug/release、编译负例、API 基线与漂移检查；不能修改 golden 或减少既有断言接受回归。

## 完成门与证据

每块提交附实际命令、退出码、运行数量、范围与未运行项；完整机器证据留在 `_build/evidence/`，精简交接和独立审阅结论保存在 `docs/delivery/`。发布状态由最终候选代码与真实审阅回执推导；文档提交与受测代码提交分别记录。M6 写入/调用、包发布与远端推送不属于本任务。
