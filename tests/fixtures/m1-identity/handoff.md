# M1-QA 身份子集交接

任务：M1-QA；需求：RF-ID-01、RF-ERR-01、RF-SAFE-01、RF-BE-01（身份子集）、RF-AGENT-01。

QA 写入范围：`scripts/`、`conformance/`、`spec/fixtures/`；没有修改 runtime、规范、golden 或提交代码。公共 API 未由 QA 扩展。

执行时间：2026-12-08T11:15:53.923074+00:00。契约 SHA256：`0d553f5e2d41b6a083e7ae04f2a8acd7a44ed3ca2b2e5506ed8ed9fcddca45f7`。执行时 Git 基线：`06914df936047e3875e3503319efbca0879a9e9e`，实现当时尚待协调者提交；以下文件摘要固定被测实现。

| 被测文件 | SHA256 |
| --- | --- |
| `core/identity.mbt` | `f7bcfa698c3431e8b04f035bf77f452a413e67a7ed01aac91a9c4477ad7b872a` |
| `core/identity_wbtest.mbt` | `9bb8895b99bac780d4c839c525e7057257ffab445f06373cfd61a0c62008db0c` |
| `conformance/identity_test.mbt` | `b8f4242b60eb9e43efb77e612890491ea0b264648945f5068313656696187f37` |
| `scripts/verify_identity.py` | `74bebe3bb95a2aa35955bc9fcbdd5017c580ab76b03a932109cd8256c5af7f8a` |

工具链：moon 0.1.20261207 (454d7df)、moonc v1.0.0-rc2+ca74ebe6d、moonrun 0.1.20261207、Node v24.20.0、Debian cc 14.2.0。CLI 与研究中的旧基线不同，所有下述结果均重新执行。标准库来自同一安装，记录摘要：

- lib/core/moon.mod：`530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd`
- builtin/pkg.generated.mbti：`2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc`

可复现命令：`python3 scripts/verify_identity.py`；实际退出码 0。脚本锁定 moon/moonc 版本，运行 format/API 检查和以下完整矩阵。

| 后端 | check | debug test | release test | release build | opaque-ref/key compile-fail |
| --- | --- | --- | --- | --- | --- |
| wasm-gc | exit 0 | exit 0，16/16 | exit 0，16/16 | exit 0 | 各 exit 1，均符合 abstract type 拒绝 |
| js | exit 0 | exit 0，16/16 | exit 0，16/16 | exit 0 | 各 exit 1，均符合 abstract type 拒绝 |
| native | exit 0 | exit 0，16/16 | exit 0，16/16 | exit 0 | 各 exit 1，均符合 abstract type 拒绝 |

实际执行 96 个测试实例（9 个 core 白盒 + 7 个独立公共消费者测试，各执行三个后端、debug/release）。另有 6 次隔离临时模块编译负例，未计入运行测试数。`moon fmt --check`、`moon info` 均 exit 0，接口文件集合和内容无漂移。

黑盒覆盖 token/版本、Builtin 所有标签 arity、Builtin/Named 分离、泛型顺序和结构相等、参数输入/输出集合隔离、深度64/65、Named参数10000/10001、结构化错误路径复制，以及重复宽DAG工作预算1000301被 LimitExceeded 拒绝。core 白盒另覆盖规范节点/边/工作预算恰好达到及超出边界。

日志与机器报告：`_build/evidence/identity/report.json` 及同目录逐命令 `.log`；构建证据不提交，使用上述脚本可重建。报告含每条命令、原始退出码、实际测试数、工具链/源码摘要。编译负例只匹配稳定 abstract type 语义，不逐字匹配完整诊断。

限制：公共消费者为独立包，尚非生成器所要求的独立外部消费模块；负例使用隔离临时模块复制 core 后进行真实 import。M1 其余完整骨架/生成可见性/walker/事务原型以及 M2–M5 完整验收均 NOT RUN。M6 未启用。本批通过不能宣称完整 M1 或 MVP 完成。独立最终审查由 contract_review 完成，协调者维护审查记录。
