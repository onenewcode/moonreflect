# Registry 子集的独立消费者验收

任务 M1-REG-QA；契约为 `cea4410` 注册表细化。覆盖 RF-REG-01、RF-ID-01、RF-META-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01 的当前子集；不表示完整 M1/M2/MVP 已完成。

执行 `python3 scripts/verify_registry.py`。脚本使用锁定 CLI，检查 fmt 和已提交公共 API 基线，分别执行 wasm-gc/js/native 的 check、debug/release test、release build，以及身份、描述符、registry 的独立临时模块封装负例。不得把编译失败计为运行测试，报告记录真实测试数、退出码、被测源码/契约摘要与日志路径。

`conformance/registry_test.mbt` 从外部包只用公共 API，包含原子性、幂等、Frozen 别名、可修复失败、闭包与递归、泛型 arity/骨架、输入/出口隔离、顺序、严格预算、默认节点/边精确边界及共享 DAG 排序压力。compile-fail fixture 检查 opaque Builder/Registry/GraphLimits 的内部表示不可访问，不依赖其实际私有字段名存在。

证据写入 `_build/evidence/registry/report.json`。实际执行状态与限制见同目录日志及本目录 handoff；未执行前不得记 PASS。
