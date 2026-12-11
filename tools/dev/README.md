# Moonreflect 维护者工具

`moonreflect/dev@0.1.0` 只用于仓库验收，不发布。源码包依赖保持 `cmd/main → internal/verify → internal/evidence → internal/host`，verify 也使用 host；evidence 不读取场景目录、不导入 verify。runtime 不依赖本工具。

从仓库根构建和执行：

```sh
moon -C tools/dev check src/internal/host src/internal/evidence src/internal/verify src/cmd/main --target native --deny-warn
moon -C tools/dev test src/internal/host src/internal/evidence src/internal/verify src/cmd/main --target native --deny-warn
moon -C tools/dev run src/cmd/main --target native -- snapshot
moon -C tools/dev run src/cmd/main --target native -- schema
moon -C tools/dev run src/cmd/main --target native -- generator
moon -C tools/dev run src/cmd/main --target native -- external-module
moon -C tools/dev run src/cmd/main --target native -- bench
```

`identity / metadata / registry / value / value-composite / snapshot` 保留累积场景语义，执行 runtime 与独立 tests 的三后端 check、debug/release test、release build，再运行统一 manifest 的负例和匹配正对照。snapshot 包含 23 模板、28 拒绝点；private-access-fields 六点逐一隔离。矩阵显式包含 `runtime/src/access/internal/budget` 与 `runtime/src/core/internal/summary`；隔离消费者复制完整 access 子树。

生成相关 suite 每次用 `moon -C tools/gen build src/cmd/main --target native --release --deny-warn --output-json` 构建，并只接受 `moonreflect/gen/cmd/main` 的唯一 native 绝对产物路径，不通过 PATH 或旧内嵌实现选择生成器。报告记录 artifact SHA256；生成器全部五包参与 unit tests。四类真实 schema 的消费者分别执行三后端完整矩阵；所有权、确定性与 `--check` 的不修复行为仍保留。`gen` 是至至少 0.2.0 通知期保留的薄转发，继承调用 cwd、stdout/stderr 与退出码。

suite 接受 `--root PATH` 和 `--evidence-dir PATH`。默认从当前目录向上寻找仓库；路径和进程参数使用数组，不拼 shell。证据默认写 `_build/evidence/<suite>/report.json` 和逐命令日志；所有版本、实际执行数、原始退出码、诊断、日志摘要、HEAD 与源文件摘要均记录。未提交字节标 `draft-worktree`，不能用于 release 或精确 clone 签收。源摘要覆盖 runtime、全部 tests 源/fixture、两个工具和工作区/契约配置。

依次跑完十个 suite 后执行 `release`，它要求每个子报告来自相同已提交候选、catalog 行集合完整、退出码正确、日志/诊断/实际测试总数相符。`clean-clone` 复制精确 HEAD 后重新执行所有十个 suite，保留 children 报告和日志。两个命令只建立可执行证据，不代表独立审查、七项 proof、许可证或发布完成。

Windows/Linux 主机执行未由 macOS 的三后端测试替代。实际运行结果及仍未执行的 gate 见 [V2-QA 交接](../../docs/delivery/v2-qa-integration.md)。旧目录已按登记清单删除；迁移继承者、摘要与结果见最终集成记录。

复跑器 `python3 tools/dev/evidence/validate.py matrix|suites|forward|reproduce` 记录每条 argv、cwd、退出码、stdout/stderr 日志与 SHA256。`matrix` 检查两个 native 工具全部包和独立 tests 三后端；`suites` 执行完整十套；`forward` 用实际两个 release artifact 验证 11 对流/退出码/cwd；`reproduce` 要求同一已提交候选的 release 与精确 clone。完整生成器 proof 和产品归档另按其门执行，不由这些复跑模式替代。

`python3 tools/dev/evidence/legacy_callers.py --check` 检查旧 public 接缝清单中已保存的 384 次调用候选：298 次确认绑定至旧 dev API（296 个源行），86 次保留为排除的词法命中（82 个源行）；同一行多个出现次数分别保留，候选集合由固定 SHA256 检查。旧顶层 `run` 仅确认 `main.mbt:3` 一个调用；`Report::run`、`@process.run`、其他类型的 `to_string` 和独立旧 generator lib 的调用均单列其绑定依据。这是对既有候选的审计，未覆盖字符串插值中的调用、高阶引用、类型／常量使用或仓库外消费者；不能据此推断没有外部兼容承诺。续任验证的来源、命令与限制见 [QA 续任证据](evidence/v2-qa-continuation.md)。
