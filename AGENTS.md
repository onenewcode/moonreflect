# moonreflect 协作约定

当前仓库是 MoonBit 反射框架的设计包；框架实现从 M1 开始，尚无可运行的完整 runtime。先读 [README.md](README.md)，再读 [spec/contract.md](spec/contract.md) 和 [多 agent 开发计划](docs/architecture/04-agent-delivery-plan.md)。不得把规划 API、生成器路径或验收模板当作已实现功能。

开展后续实现时采用多 agent 分工：协调／契约、runtime、adapter、generator、QA。按可用并发容量安排先后；同一文件同时只允许一名写入负责人。具体任务必须包含契约修订、需求 ID、允许写入路径、依赖、验证命令及交接证据。

- 规范优先级：`spec/contract.md` → 已接受 ADR → 架构说明 → 任务示例。schema 细则由 `spec/schema-format.md` 细化。公共行为改动先更新契约并独立审查，再改实现和 fixture。
- 按 M1 → M2 → M3 → M4 → M5 推进；先手写元数据／适配器，再生成。schema 解析与验收准备可按依赖图并行。写入和调用是 M6 的两个独立扩展。
- 核心路线是显式结构反射、typed adapter 和只读快照。TypeKey 不是 cast 证明；禁止通过任意 cast、布局、FFI 或后端属性扫描补齐反射。
- 值快照必须递归隔离源可变状态，内部表示和集合不能泄漏可变别名。ArrayView、只复制顶层、闭包保留源对象均不能当作快照实现。
- 语言事实、设计建议、探针证据和框架验收分开记录。没有运行的场景记 NOT RUN；不得把改 golden 或减少测试作为修复。
- 使用锁定版本的实际 CLI。当前研究基线使用 `moon.mod`／`moon.pkg`，不要照抄旧 JSON manifest。先阅读可行性文档中的语法和 dev_build 差异。
- 生成器显式执行并检查漂移，生成文件由 schema／工具维护；未经约定不手改产物，不删除其他 agent 文件和清单外代码。
- 运行与变更相称的检查；公共 API、身份、可见性、Value 或生成器变更按验收要求运行跨后端矩阵。最终交接列出命令、退出码、实际执行数量、限制和证据位置。

若仓库根有 `.codegraph/`，理解或定位代码时先使用 CodeGraph；没有索引时跳过，不自行决定为用户建立索引。不得覆盖其他 agent 未提交工作；有 Git 后可采用隔离 worktree，但公共契约仍须单一负责人集成。
