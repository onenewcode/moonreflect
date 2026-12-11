# Value 标量编译边界的消费者验收

任务 M1-VAL-SCALAR-QA，输入契约为8c62338的Value标量编译边界。需求 RF-VAL-01/RF-ERR-01/RF-SAFE-01/RF-BE-01/RF-AGENT-01 的当前子集；目录m3-value为Value验收归档位置，不表示M3已完成。

从仓库根执行 `moon -C tools/moonreflect-dev run src --target native -- value`，保留身份、描述符、registry 的编译负例及 Value opaque 负例。临时模块仅复制 core/registry，公共消费者不接触私有表示。真实命令、退出码、数量及摘要在根 `_build/evidence/value/report.json`；旧 handoff 只作历史。

`runtime/src/conformance/value_test.mbt` 覆盖六标量身份、正确读取与全部30种错误标签读取、空错误路径、Int64超过2^53及极值、NaN/正负Infinity/正负零、Unicode文本和UTF8精确1048576边界与超限、1/2/3/4字节及混合输入、孤立high/low surrogate、高surrogate接普通字符、合法pair及原语言字符串保留。孤立surrogate通过标准库对合法pair进行显式UTF16截取构造，仅用于测试；不涉及对象cast、FFI或布局读取。

本批没有snapshot、Adapter、容器/对象隔离、Value walker或调用者更严格snapshot预算证据。它们必须保持NOT RUN，不能由本批通过推定完成。
