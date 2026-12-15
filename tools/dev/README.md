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

`identity / metadata / registry / value / value-composite / snapshot` 保留累积场景语义，执行 runtime 与独立 tests 的三后端 check、debug/release test、release build，再运行统一 manifest 的负例和匹配正对照。矩阵从实际 `src/**/moon.pkg` 枚举所有包，包含 `runtime/src/access/internal/budget`、`runtime/src/core/internal/summary` 与 `runtime/src/registry/internal/transition`。

`snapshot` 使用 [39 个模板](../../tests/fixtures/compile-fail/manifest.json)，合计 44 个拒绝点。原 23 个模板的 28 点含 `private-access-fields` 的六个独立检查。`m6-w` 新增 7 点检查源类型、授权、候选、重建上下文和私有字段，`m6-c` 新增 9 点检查四个泛型参数、同形异名接收者、入口、授权和私有字段。三后端分别执行全部 44 次预期拒绝及匹配正对照。隔离目录只复制 core、registry、access 和本组所需的 mutation 或 callable 子树，另加清单列明的业务模型。

`api-baseline` 检查所选 runtime 和 tests 包的每一份 `pkg.generated.mbti`。`moon info` 同时指定 `wasm-gc`、`js` 和 `native`，缺失基线或重新生成后出现差异都会使验收失败。每个编译拒绝点与正对照使用同一隔离目录、相同目标后端和同一条 `moon check consumer --target <backend>` 命令。报告聚合同时检查这三项、场景 ID、退出码与预期诊断。新增场景须同步工具中的固定 ID 集和统一清单。`snapshot` 要求清单中的所有场景逐点执行。

生成相关 suite 每次用 `moon -C tools/gen build src/cmd/main --target native --release --deny-warn --output-json` 构建，并只接受 `onenewcode/moonreflect_gen/cmd/main` 的唯一 native 绝对产物路径，不通过 PATH 或旧内嵌实现选择生成器。报告记录 artifact SHA256。生成器按实际清单的全部九包参与 unit tests，包含 schema measure、codegen render 与 identity proof 内包。五类真实 schema（含单独的 `Array[Int]` 根） 的消费者分别执行三后端完整矩阵，保留所有权、确定性与 `--check` 的不修复行为。`gen` 是至少到 0.2.0 通知期保留的薄转发，继承调用 cwd、stdout/stderr 与退出码。

suite 接受 `--root PATH` 和 `--evidence-dir PATH`。默认从当前目录向上寻找仓库；路径和进程参数使用数组，不拼 shell。证据默认写 `_build/evidence/<suite>/report.json` 和逐命令日志；所有版本、实际执行数、原始退出码、诊断、日志摘要、HEAD 与源文件摘要均记录。未提交字节标 `draft-worktree`，不能用于 release 或精确 clone 签收。源摘要覆盖 runtime、全部 tests 源/fixture、两个工具和工作区/契约配置。

依次跑完十个 suite 后执行 `release`，它要求每个子报告来自相同已提交候选、catalog 行集合完整、退出码正确、日志/诊断/实际测试总数相符。`clean-clone` 复制精确 HEAD 后重新执行所有十个 suite，保留 children 报告和日志。两个命令只建立可执行证据，不代表独立审查、七项 proof、许可证或发布完成。

Windows/Linux 主机执行未由 macOS 的三后端测试替代。实际运行结果及仍未执行的 gate 见 [v2 验收表](../../docs/refactoring-v2/09-acceptance-status.md)。

复跑器 `moon -C tools/dev run src/cmd/main --target native -- <mode>` 记录每条 argv、cwd、退出码、stdout/stderr 日志与 SHA256。`matrix` 按实际包清单检查两个 native 工具、runtime 与独立 tests 的三后端。`suites` 执行完整十套。`forward` 用实际两个 release artifact 验证 16 对流、退出码与 cwd，包括 11 对基础场景和 5 对参数及输出所有权拒绝场景。`reproduce` 要求同一已提交候选的 release 与精确 clone。`prove` 的范围见下文。可用 `--evidence-dir PATH` 为本轮顶层命令记录选择独立目录，既有同模式台账追加，日志不覆盖。suite 子报告仍按 dev CLI 的证据路径约定保存。

`generator` 的完整清单新增八行。真实 CLI 先生成无重复的基准输出，再对根置换、重复根执行只读 `--check`。两个结构身份不同的根可映射到相同适配器名称。该样例在 schema 校验和 IR 导出时通过，在生成和检查时均须报告 `DescriptorConflict` 并退出 2。最后用基准输入确认原输出未变。

在干净检出根目录独立执行 `python3 tools/gen/evidence/finish.py documentation` 即可复验生成文档。命令先按实际清单检查 gen 全包的 native 接口，再为 `minimal`、`recursive`、`enum`、`generic-enum`、`extended`、`nested`、`builtin` 七组输入重新生成包并执行消费者三后端矩阵，最后检查渲染文档和本地链接。无需先运行 `matrix` 或 `consumers`。完整命令与退出码写入 `MOONREFLECT_GEN_EVIDENCE` 指定目录的 `documentation-commands.json`。

`prove` 逐一选择 runtime/gen 实际 `proof_enabled = true` 的包，各执行数学与机器整数 prelude，保存原始 JSON、日志和摘要。gen 的六个证明包覆盖内建序号、解析预算、闭合身份深度、声明排序、重复根分组边界、引用标识符比较和渲染光标等局部性质。每个启用证明的包必须有成功、非零 valid 报告且其他分类均为零。后端选择失败、缺报告和零目标均使模式非零退出。gen 的纯内部包支持证明命令选择的 wasm，CLI 仍是 native-only。solver 由锁定环境提供，本模式不下载或升级工具。局部证明通过也不关闭七项完整框架证明。

2026-12-12 的 Linux 新树复跑：全包 `matrix` 的 35 条命令退出码均为 0，debug/release 合计执行 1002 次测试；源码包发现包含新增 internal 包。`prove` 发现六包并实际尝试两种 prelude 共 12 次，全部退出 255：runtime 缺少 SMT solver，gen 被锁定 CLI 的 wasm 后端选择拒绝。顶层退出 1，结果为 NOT PROVED；没有证明目标被签收，V2-FV 仍为 0/7。proof 失败及空目标的退出门使用显式异常，Python `-O` 优化模式不能消除；无构建回归另覆盖命令失败、缺报告、零目标及零 valid。原始日志与逐命令退出码见 `_build/evidence/v2-sync/A/`。这些运行不代表视觉验收、许可或发布通过。

`moon -C tools/dev run src/cmd/main --target native -- legacy-callers --check` 读取当前检出的 `tools/dev/evidence/legacy-public-seams.json`，核对冻结的完整 SHA256，并从 Git 逐项读取 `3377b18`（或在重写后的主线历史中读取对应源码树提交 `ad4179e`）的源码。运行时需要保留对应源码提交的历史。清单缺失、指向符号链接、字节漂移或已有审计报告与重算结果不符时退出 1。`--check` 只读，去掉该参数会在 `_build/evidence/legacy-callers/` 写出检查结果。

384 个候选中 298 次绑定到旧 dev API（296 个源行），86 次排除为同名命中（82 个源行）。同一行多次出现按顺序分别保留。旧顶层 `run` 仅确认 `main.mbt:3` 的调用。`Report::run`、`@process.run`、其他类型的 `to_string` 和独立旧 generator lib 调用均保留绑定依据。范围限于冻结候选，不覆盖字符串插值、高阶引用、类型／常量使用或仓库外消费者。
