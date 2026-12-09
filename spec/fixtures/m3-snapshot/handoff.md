# M3-SNAPSHOT QA 交接

任务：M3-SNAPSHOT。需求：RF-VAL-01、RF-VIS-01、RF-ERR-01、RF-SAFE-01、RF-BE-01、RF-AGENT-01，并回归先前已测子集。输入契约：`spec/contract.md`“typed Adapter 与只读快照（M3-SNAPSHOT，候选）”及实现记录中的实际 `access` API。契约 SHA256（本次运行报告 `contract_revision`）：`9c7bdd6d98ce07f6606c973fef42cf5f735500caae475792189bd8923752174c`。

实现写入范围：`access/` 包、`conformance/snapshot_test.mbt`、`conformance/moon.pkg`、`scripts/verify_snapshot.py`、`scripts/verify_identity.py` 的 support fixture 复制逻辑，以及本目录。并发引入的 `access/limits.mbt` 提供 `SnapshotLimits`/`SnapshotContext` 预算原语；路径感知 adapter 上下文为 `SnapshotSession`，包装该预算原语。未修改既有 core/registry 语义或旧测试预期。独立实现复审仍待安排；本交接只记录实现、公共消费者和机器证据。

实际验证命令：

```sh
MOONREFLECT_TOOLCHAIN_BIN=/private/tmp/moonreflect-toolchain/extract/bin \
  python3 scripts/verify_snapshot.py
```

整体 exit 0。运行时间（报告 `started_utc`／`finished_utc`）：2026-12-09T06:14:25.889047+00:00 至 2026-12-09T06:15:15.813545+00:00。源码基线 `source_revision`：`01188ad6103502877923053fbc260cdb74000250`；报告 `source_sha256` 记录实际被测内容。平台：`macOS-27.2.1-arm64-arm-64bit-Mach-O`。

工具链实际匹配 `moon 0.1.20261207 (454d7df 2026-12-07)`、`moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`，`toolchain_status` 为 PASS。Node 版本取 `_build/evidence/snapshot/node-version.log`；`cc` 版本记录于同目录 `cc-version.log`。标准库 module/interface SHA256（报告 `standard_library`）分别为 `530b087d50b070322637a804c940217f22b3436a9c43ec370ddf349e576e59fd` / `2d449783f25d0e726345844f6424dbed950a01254dfede236f4492275afbf5dc`。

| 后端 | check | debug test | release test | release build | 隔离编译负例 |
| --- | --- | --- | --- | --- | --- |
| wasm-gc | exit 0 | exit 0，101/101 | exit 0，101/101 | exit 0 | 21/21，全部实测 exit 1 |
| js | exit 0 | exit 0，101/101 | exit 0，101/101 | exit 0 | 21/21，全部实测 exit 1 |
| native | exit 0 | exit 0，101/101 | exit 0，101/101 | exit 0 | 21/21，全部实测 exit 1 |

共 606 个实际运行测试实例（每后端 101 × 3 后端 × debug/release），与报告 `executed_tests` = 606 一致。`conformance/snapshot_test.mbt` 现有 7 个测试；每轮 101 项还包括既有 identity、metadata、registry inspector、scalar/composite Value 回归及 `access` 白盒测试。

隔离编译负例共 63 次实测拒绝（21 条 × 3 后端），全部匹配预期诊断：既有 17 项（身份 2、metadata 4、registry 3、标量 Value opaque 1、复合 Value opaque 7）+ 本批新增 4 项。`moon fmt --check`、`moon info` 及 API baseline 检查均 exit 0，`api_baseline_status` 为 PASS，公共接口无未审差异。报告共 82 条命令记录（`len(results)` = 82），全部 PASS。

本批新增 4 条 snapshot 负例（`spec/fixtures/m3-snapshot/compile-fail.json`，均先在锁定工具链实际执行 `moon check` 观察诊断后写入正则，三后端一致，实测退出码均为 1）：

| id | 负例意图 | 锁定工具链实际诊断 |
| --- | --- | --- |
| `adapter-type-mismatch` | `Adapter[T]` 编码函数参数类型不匹配 | `[4014]` `Parameter Type Mismatch(parameter other)`，`SnapshotOther` 不能作为 `SnapshotUser` |
| `same-shape-different-name` | 同形不同名源类型传给 `snapshot` | `[4014]` `Expr Type Mismatch`，`SnapshotOther` 不能作为 `SnapshotUser` |
| `forge-adapter` | 外部包用结构体字面量伪造 `Adapter[T]` | `[4036]` `Cannot create values of the read-only type: access.Adapter` + `[4033]` `There is no record definition with the fields: type_ref, encode` |
| `private-source-field` | 外部包读取私有源字段 | `[4091]` `The type model.SnapshotModel has no field secret` |

公共消费者覆盖：struct、enum unit/tuple/named、Array、Option、Result、泛型 `Box[Int]`、合法递归 Tree；源数组、二维嵌套数组与两个字段共享同一源数组的取样后隔离；查询返回集合修改不影响快照内部或源；共享不可变子树按出现位置累计节点；调用者深度/节点/集合/文本限额与固定兜底限额两类先触达；循环源值由 `SnapshotSession::descend` 预算终止；隐藏分支 `ProjectionUnavailable` 路径停在 `[Field(7)]` 或根，完整 Debug 输出不含 `secret-sentinel`/`Hidden`；`UnsupportedType`、未注册 TypeRef、错误根 TypeRef、registry 与节点字段/子类型不一致均失败；walker enter/leave、TypeRef/路径、消费者错误提前停止、独立访问/深度预算，以及通用 inspector 仅用公开 API。

关键被测文件摘要（`shasum -a 256` 实际计算，均为 64 位十六进制）：

| 文件 | SHA256 |
| --- | --- |
| `access/access.mbt` | `0d641dcf4677586348f843653548d8c972aa4ddf8d4e46af57ed6f7d8ea201cb` |
| `access/limits.mbt` | `852d72bfc468ae213debb3b1be59efa38d5f55c6e9ab4f23d60dd38aecd4f8d6` |
| `access/walker.mbt` | `16ddd8bf40f62d31290a68b7b829e87c7ccf8b9af63ba2e2b00af22a11fa14f7` |
| `access/access_wbtest.mbt` | `faf55a757b186c7421cc8f613f67bdde06ada03ebf6967d2a47f59702378c763` |
| `access/pkg.generated.mbti` | `815b1bde65d18b8fc1e60073d42d615f6d48133952a59d4583a4df5d3f93ae24` |
| `conformance/snapshot_test.mbt` | `b8b4cc6fb82ebdc27f2f3ab8d246b9d5928f478d663d6e8491de0029181f8f4a` |
| `conformance/moon.pkg` | `efde3e52648a03cb7045c0b2ffcb9a329ebfb84e1cbac5031f71d18667591423` |
| `scripts/verify_snapshot.py` | `c802733e269716c79323e289b731d676eb00ff6d163b9f8e609b282ccd4ffb64` |
| `scripts/verify_identity.py` | `708fbdd586c0a6a100d7b97dc53d4233595dd80bd2aa682a71a2c74a8b513709` |
| `spec/contract.md` | `9c7bdd6d98ce07f6606c973fef42cf5f735500caae475792189bd8923752174c` |
| `spec/fixtures/m3-snapshot/README.md` | `c65cb1b713a395ce5448c34c25e95e21db7c7aff0df615c6d7939f702e0f43d3` |

机器证据和日志：`_build/evidence/snapshot/report.json`。最终报告 SHA256（对最终 report.json 实际计算）：`6e18e09450490229ce0d578a905dee7695cc4d31f7142e5c7fad859cd444eba2`。报告含 81 个被测源文件摘要；本交接文档在报告生成后更新，因此报告中的本文件摘要对应上一版本，其余 80 项按执行时内容记录。

剩余未运行/未证明（NOT RUN）：独立实现复审；schema 生成器（M4）；原对象写入与动态调用（M6）；完整 M1/M2/M3/M4/M5 与发布验收。snapshot 隔离以取样期间源数据不被并发或回调修改为前提，不是线程安全证明。自定义 adapter 的无限循环或恶意分配不在框架自动约束范围；递归 adapter MUST 使用 `SnapshotSession::descend` 在递归前检查会话深度。
