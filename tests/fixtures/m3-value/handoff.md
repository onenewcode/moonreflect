# M1-VAL-SCALAR-QA 交接

任务：M1-VAL-SCALAR-QA。输入契约：8c62338 的 Value 标量编译边界；契约 SHA256 `b1d664b590fb769dae2aaecf92e43ccf595ecc629c659f4caab4791c48218857`。需求 RF-VAL-01/RF-ERR-01/RF-SAFE-01/RF-BE-01/RF-AGENT-01 的当前子集，并回归已有身份、描述符、注册表。

独立QA负责 `conformance/value_test.mbt`、`spec/fixtures/m3-value/`、`scripts/verify_value.py`。未修改runtime、契约、旧测试预期或既有验证脚本，未提交Git；获协调者授权执行moon fmt。runtime由另一agent编写，独立代码审查由review agent执行，本交接不替代审核结论。

命令：`PATH=/home/onenewcode/.moon/bin:$PATH python3 scripts/verify_value.py`，整体 exit 0。运行时间 2026-12-08T13:23:19.905268Z 至 13:23:29.327328Z；执行时Git基线 `8c62338f5c5dcbbf705453019cd08a1bc23c82f4`，本批实现和fixture尚待协调者集成。工具链版本检查严格匹配锁定moon/moonc，实际版本与标准库摘要随机器报告保存。

| 后端 | check | debug test | release test | release build | opaque compile-fail |
| --- | --- | --- | --- | --- | --- |
| wasm-gc | exit 0 | exit 0，67/67 | exit 0，67/67 | exit 0 | 10/10，各预期 exit 1 |
| js | exit 0 | exit 0，67/67 | exit 0，67/67 | exit 0 | 10/10，各预期 exit 1 |
| native | exit 0 | exit 0，67/67 | exit 0，67/67 | exit 0 | 10/10，各预期 exit 1 |

共402个实际运行测试实例：旧58＋Value白盒4＋Value公共消费者5，每后端各debug/release。另30次预期编译拒绝，不计为运行测试；其中包含旧三份负例manifest全部条目及Value新负例。`moon fmt --check`、`moon info`均 exit 0，公共API与已生成基线一致；未新增runtime依赖。

公共消费者验证六标量固定Builtin身份／Scalar kind、原值正确读取、全部30种错误标签查询返回TypeMismatch且空路径；Int64正负超过2^53的相邻整数和64位边界；NaN、正负Infinity、负零符号；ASCII及2/3/4字节字符、2/3/4混合字符串精确1048576 UTF8字节与超出1字节。另独立验证孤立high/low surrogate、high接普通ASCII和重组合法pair的原字符串保留与精确边界。文本负例返回LimitExceeded且空路径。外包负例读取真实私有字段Value.payload，严格要求CLI `[4028]` abstract type诊断。

完整证据：`_build/evidence/value-scalar/report.json`（49条命令记录及同目录日志），报告SHA256 `c53f3b3e168a573f7b6d01206d693d87ca217b1869e2d880e129d35332aabab0`。执行完成后全部 `source_sha256` 与当前文件匹配；随后仅新增本交接文档。关键摘要如下：

| 文件 | SHA256 |
| --- | --- |
| `core/value.mbt` | `85d07eed453b7dba2822ad8a08f5b06ca527540e9629c8d54feb1cc7f27e3216` |
| `core/value_wbtest.mbt` | `a9c255c313e7e7459b5abcc942fc6f3154e1f35f99d46771c7b489b0c0f7b7b9` |
| `core/pkg.generated.mbti` | `e5d1e74a5c57e19386b3b7444cb8fb400d7168354fd74fb62f5bead35d0a4ab9` |
| `conformance/value_test.mbt` | `da7d90e18ec8157e1429a3099b2cf2cc93c51226e55d3e4cb0262c887322ef3e` |
| `scripts/verify_value.py` | `bd40b7208b3a7c86f4c79ab9858adaf9a100afde7e6b7e62d4f4be686fb980fb` |
| `spec/fixtures/m3-value/opaque-value.mbt.txt` | `0ec0c3a3219ec52504c6253d4effa1d960dec7e0a478c013b72cd6c6fa67f190` |
| `spec/fixtures/m3-value/compile-fail.json` | `b9ed7e9945375251bd2090734c207400696f02558a6ff914cf8c27b6f821d7ad` |

限制：仅Value标量编译边界及既有子集。snapshot、typed Adapter、源可变集合递归隔离、容器／struct／enum Value、Value walker、调用者更严格snapshot预算和返回前registry一致性校验均 NOT RUN。完整M1/M2前置门、M3–M5验收尚未完成；M6未启用。目录名m3-value和全部后端通过不能扩大为完整M3或发布支持承诺。
