# 实现工具链与重现

M1 身份子集采用本次实际安装的版本；不是继承研究阶段 macOS 的运行结果。

| 工具 | 锁定版本 | 本机实际（2026-12-09） |
| --- | --- | --- |
| moon | 0.1.20261207 (454d7df 2026-12-07) | 0.1.20261207 (454d7df 2026-12-07) |
| moonc | v1.0.0-rc2+ca74ebe6d (2026-12-04) | v1.0.0-rc2+ca74ebe6d (2026-12-04) |
| 标准库 moonbitlang/core | 1.0.0-rc2+ca74ebe6d（安装目录 moon.mod） | 同锁定版本；`moon.mod` SHA256 `530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd`，`builtin/pkg.generated.mbti` SHA256 `2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc` |
| moonrun | 0.1.20261207 (454d7df 2026-12-07) | 0.1.20261207 (454d7df 2026-12-07) |
| Node（JS runner） | 记录实际版本 | v24.14.1 |
| C 编译器（native runner） | 记录实际版本 | Apple clang 21.0.0 (clang-2100.3.34.2)，arm64-apple-darwin27.2.0 |
| 系统 | 记录实际平台 | macOS-27.2.1-arm64-arm-64bit |

运行前必须使用锁定安装目录，不要使用仓库默认 PATH 中可能存在的旧版本（本机 `~/.moon/bin` 为 `moon 0.1.20261126`，属于研究基线，不是验收工具链）。通过环境变量指定：

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_value_composite.py
```

`scripts/verify_*.py` 读取 `MOONREFLECT_TOOLCHAIN_BIN`（缺省值为 `/home/onenewcode/.moon/bin`），并校验 `moon version` 与 `moonc -v` 是否等于锁定版本，不匹配即停止并报告 FAIL。工具链升级需单独审核并重新执行矩阵。`moon.mod`/`moon.pkg` 为真实 manifest 格式，不使用旧 JSON manifest。

`--deny-warn` 会把 `unused_mut`、`unused_field`、`missing_priv` 等警告当作错误；实现与测试需避免未使用可变性与未使用字段。`moon fmt --check` 覆盖全仓库，新增测试后需先格式化再验收。

本模块无第三方运行时依赖。Python 仅供开发期验收及后续生成器使用，不是普通 `moon build` 的依赖。构建不应隐式下载或运行生成器。精简验收报告提交在 docs/delivery/；完整命令日志存于 _build/evidence/，可由脚本重建。
