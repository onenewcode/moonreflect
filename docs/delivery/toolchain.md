# 实现工具链与重现

M1 身份子集采用本次实际安装的版本；不是继承研究阶段 macOS 的运行结果。

| 工具 | 锁定/实际版本 |
| --- | --- |
| moon | 0.1.20261207 (454d7df 2026-12-07) |
| moonc | v1.0.0-rc2+ca74ebe6d (2026-12-04) |
| 标准库 moonbitlang/core | 1.0.0-rc2+ca74ebe6d（安装目录 moon.mod） |
| moonrun | 0.1.20261207 (454d7df 2026-12-07) |
| Node（本次 JS runner） | v24.20.0 |
| C 编译器（本次 native runner） | Debian cc 14.2.0-19 |
| 系统 | Linux x86_64 |

运行前将安装目录加入 PATH，例如：

```sh
export PATH=/home/onenewcode/.moon/bin:$PATH
python3 scripts/verify_identity.py
```

脚本存在后方可运行。它只验收身份子集，不证明 registry、快照或生成器已实现。版本不匹配应停止并报告；工具链升级需单独审核并重新执行矩阵。`moon.mod`/`moon.pkg` 为真实 manifest 格式，不使用旧 JSON manifest。

本模块无第三方运行时依赖。Python 仅供开发期验收及后续生成器使用，不是普通 `moon build` 的依赖。构建不应隐式下载或运行生成器。精简验收报告提交在 docs/delivery/；完整命令日志存于 _build/evidence/，可由脚本重建。
