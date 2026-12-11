# moonreflect native 开发工具

模块 `moonreflect/dev` 使用 `source = "src"`，只有一个 native executable 包，负责显式生成、验收与候选证据。仓库根的 `moon.work` 同时包含 runtime 成员；工具不进入库的运行依赖。

从仓库根运行：

```sh
moon -C tools/moonreflect-dev test src --target native --deny-warn
moon -C tools/moonreflect-dev run src --target native -- gen --schema ../../tests/fixtures/m4-schema/minimal.json --validate
moon -C tools/moonreflect-dev run src --target native -- schema
moon -C tools/moonreflect-dev run src --target native -- generator
moon -C tools/moonreflect-dev run src --target native -- external-module
moon -C tools/moonreflect-dev run src --target native -- release
moon -C tools/moonreflect-dev run src --target native -- clean-clone
```

`gen` 接收可重复的 `--schema`，必须从 `--validate`、`--emit-ir <file>`、`--out <dir>` 选择一个模式。`--check` 只与 `--out` 组合，不修改目标；成功/一致退出 0，漂移退出 1，输入或生成错误退出 2。`moon -C` 改变 cwd，输入和输出的相对路径以工具成员为基准；`moon run src ...` 从成员目录执行时含义相同。

验收 suite：identity、metadata、registry、value、value-composite、snapshot、schema、generator、external-module、bench、release、clean-clone。可用 `--root <repository>` 与 `--evidence-dir <path>` 指定验收仓库及输出，默认从仓库根或工具成员定位仓库。子程序通过参数数组运行，报告保存日志与实际退出码。release 要求所有子报告绑定相同已提交 revision、contract 和 candidate；clean-clone 从精确 HEAD 重建工具并重跑关键链，子日志保存在其 `children/`。

使用锁定工具链，见[工具链记录](../../docs/delivery/toolchain.md)。工具使用 MoonBit build artifact JSON、标准库宿主/路径/文件 API，支持环境中的 `MOONREFLECT_TOOLCHAIN_BIN`、`MOONREFLECT_DEV` 和 `CC`；自定义 DEV 路径仅影响显式工作树运行，clean-clone 始终重建被克隆工具。PATH/PATHEXT 由宿主配置提供。当前实机为 macOS，Windows/Linux 实机认证未执行。

workspace 内不带包参数的 test/check/build 会选择全部成员，工具自身须指定 `src`，runtime 须指定各 `src/<package>`。当前验证与限制见 [DIR-GATE](../../docs/delivery/dir-gate.md)。
