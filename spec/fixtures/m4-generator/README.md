# M4 生成器集成 fixture

本目录的 `consumer/` 是独立公共消费者，导入三套生成包：

- `generated_minimal`：来自 `spec/fixtures/m4-schema/minimal.json`。
- `generated_enum`：来自 `spec/fixtures/m4-schema/enum.json`。
- `generated_generic`：来自 `spec/fixtures/m4-schema/generic-enum.json`。
- `generated_recursive`：来自 `spec/fixtures/m4-schema/recursive.json`。

`python3 scripts/verify_generator.py` 会在临时模块中生成三套包、复制 core/registry/access 与 consumer，然后在 wasm-gc/js/native 的 debug/release 下运行消费者测试。消费者通过公开工厂构造源值，通过生成 adapter + 冻结 registry 取样，并验证隐藏字段/分支与递归深度预算。

本 fixture 不代表完整 M4：生成器仍未实现多文件事务回滚、完整漂移历史清理、跨进程确定性以外的发布流程，也未完成独立 review 或 M5 发布矩阵。
