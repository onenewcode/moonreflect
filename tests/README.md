# 独立公共消费者与测试资产

本模块 `moonreflect/tests@0.1.0` 显式依赖 `onenewcode/moonreflect`，源码根为 `src`：

- `src/conformance`：通过 `core` / `registry` / `access` 公共接口验证身份、元数据、注册冻结、值快照隔离、预算与遍历行为
- `src/mutation`：独立测试 `mutation` 扩展的授权重建、私有状态隔离、预算边界与失败原子性
- `src/callable`：独立测试 `callable` 扩展的签名注册、参数解码、权限、执行收据与预算边界
- `src/benchmarks`：保留基准测试

`fixtures/schema/` 仅存放 `tools/gen` 的最小正负样例 schema 输入（`minimal`、`enum`、`generic-enum`、`recursive`、`builtin` 及无效/超限回归样例）。

## 运行测试

```sh
moon -C tests test --target wasm-gc --deny-warn
moon -C tests test --target js --deny-warn
moon -C tests test --target native --deny-warn
```

追加 `--release` 运行 release 模式测试；完整矩阵可由 `moon -C tools/dev run src/cmd/main --target native -- matrix` 统一驱动。
