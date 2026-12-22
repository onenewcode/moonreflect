# moonreflect 维护者工具

`moonreflect/dev@0.2.1` 仅用于仓库内部验收与矩阵验证，不对外发布。`runtime` 与 `tools/gen` 均不依赖本模块。

## 检查与单元测试

```sh
moon -C tools/dev check --target native --deny-warn
moon -C tools/dev test --target native --deny-warn
```

## 可用命令

```sh
moon -C tools/dev run src/cmd/main --target native -- <suite-or-mode> [--root PATH] [--evidence-dir PATH]
```

- **验证套件**：
  - `runtime`：检查 `runtime` 与 `tests` 的格式化、`pkg.generated.mbti` 基线，并在 `wasm-gc` / `js` / `native` 上执行 `check`、`test`、`test --release`、`build --release`
  - `schema`：运行 `tools/gen` 单元测试、正负 schema 校验与规范 IR 确定性比对
  - `generator`：生成五组 schema（`minimal`、`enum`、`generic-enum`、`recursive`、`builtin`），检查格式化、三后端编译、事务所有权、只读 `--check` 漂移检测、确定性与根规范化
  - `bench`：执行 `tests/src/benchmarks`
  - `release` / `clean-clone`：聚合或从精确 HEAD 克隆重跑上述套件
- **矩阵与协议模式**：
  - `matrix`：动态发现全部四个成员的源码包并执行跨后端矩阵
  - `suites`：顺序运行 `runtime`、`schema`、`generator`、`bench`
  - `forward`：验证 `dev gen` 兼容转发与独立 `tools/gen` 产物在退出码与输出流上完全一致
  - `reproduce`：执行 `release` 与 `clean-clone`
  - `prove`：对启用 `proof_enabled = true` 的包运行 `moon prove`
- **验证辅助**：
  - `fv-runtime` / `fv-gen`：运行静态分析、SMT、typed-tree 与变异回归；形式化证明由 MoonBit 原生 `moon prove` 执行
- **兼容转发**：
  - `gen <args...>`：透传调用源码构建的 `tools/gen` 原生产物

输出默认写入 `_build/evidence/<suite>/`（已加入 `.gitignore`）。
