# moonreflect 协作约定

同时注意必须维护文档所有的文档必须随着代码的修改而修改，必须维护最新的，同时你应该在迭代时删除过时的文档
当前仓库是 MoonBit 反射框架的设计包；

开展后续实现时采用多 agent 分工：协调／契约、runtime、adapter、generator、QA。按可用并发容量安排先后；同一文件同时只允许一名写入负责人。具体任务必须包含契约修订、需求 ID、允许写入路径、依赖、验证命令及交接证据。

- 开发前必须阅读并遵循 [Git 工作流](docs/development/vcs-workflow.md)。
- MUST follow [Public API Documentation and Testing Rules](docs/development/public-api-docs-and-tests.md) for every public and generated API. Keep source documentation and executed public behavior tests current with API changes; missing documentation, missing tests, or unexecuted required checks block completion and release acceptance.
- 同时必须尽量使用moonbit开发 非必要不要引入其他编程语言。
- 核心路线是显式结构反射、typed adapter 和只读快照。TypeKey 不是 cast 证明；禁止通过任意 cast、布局、FFI 或后端属性扫描补齐反射。
- 值快照必须递归隔离源可变状态，内部表示和集合不能泄漏可变别名。ArrayView、只复制顶层、闭包保留源对象均不能当作快照实现。
- 语言事实、设计建议、探针证据和框架验收分开记录。没有运行的场景记 NOT RUN；不得把改 golden 或减少测试作为修复。
- 使用锁定版本的实际 CLI。当前研究基线使用 `moon.mod`／`moon.pkg`，不要照抄旧 JSON manifest。先阅读可行性文档中的语法和 dev_build 差异。
- 生成器显式执行并检查漂移，生成文件由 schema／工具维护；未经约定不手改产物，不删除其他 agent 文件和清单外代码。
- 运行与变更相称的检查；公共 API、身份、可见性、Value 或生成器变更按验收要求运行跨后端矩阵。最终交接列出命令、退出码、实际执行数量、限制和证据位置。
