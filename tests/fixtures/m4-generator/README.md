# M4 生成器集成 fixture

本目录的 `consumer/` 是独立公共消费者，导入四套生成包：

- `generated_minimal`：来自 `tests/fixtures/m4-schema/minimal.json`。
- `generated_enum`：来自 `tests/fixtures/m4-schema/enum.json`。
- `generated_generic`：来自 `tests/fixtures/m4-schema/generic-enum.json`。
- `generated_recursive`：来自 `tests/fixtures/m4-schema/recursive.json`。

从仓库根执行 `moon -C tools/moonreflect-dev run src --target native -- generator`，在临时模块生成四套包、复制 runtime 与 consumer，分别运行每组的三后端 check/debug test/release test/release build，共 48 行。`external-module` suite 验证独立模块导入。消费者通过公开工厂、adapter、冻结 registry 和 Value 查询断言隐藏字段/分支与递归预算。

事务回滚、所有权与漂移检查在工具测试及 generator suite 中执行；当前实际数量见根 `_build/evidence/` 和 [DIR-GATE](../../../docs/delivery/dir-gate.md)。执行通过不代替最终独立 review 或 M5 发布签收。
