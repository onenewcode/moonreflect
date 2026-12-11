# typed Adapter、只读快照与 walker 验收

任务 M3-SNAPSHOT。输入为 `spec/contract.md` 中经独立 contract_review 审核的“typed Adapter 与只读快照（M3-SNAPSHOT，候选）”章节，以及实现批次记录的实际 `access` API 语法。本目录保存独立公共消费者与隔离编译负例证据，不代表生成器、写入、调用或完整 M3/M5 已通过。

执行：

```sh
moon -C tools/moonreflect-dev run src --target native -- snapshot
```

从仓库根执行上述命令。验收继承 runtime 三后端 debug/release 矩阵，并在 `runtime/src/conformance/snapshot_test.mbt` 经 `access` 公共 API 检查：

- struct、enum unit/tuple/named、Array、Option、Result、泛型实例和合法递归类型；
- 源数组与二维嵌套数组取样后修改源不影响快照，查询返回集合的修改不影响快照内部或源；
- 共享源数组不保留 alias，共享不可变子树按每次出现累计节点；
- 调用者更严格限额（深度、节点、集合、文本）与固定兜底限额两类先触达观察，失败不返回部分快照；
- 循环源值由 `SnapshotSession::descend` 的会话深度预算终止；
- 未公开 enum 分支返回 `ProjectionUnavailable`，路径停在最近公开父节点，完整 Debug 输出不含私有哨兵或隐藏名称；
- `UnsupportedType`、未注册 TypeRef、错误根 TypeRef、registry 与节点字段/子类型不一致均失败；
- walker enter/leave 顺序、TypeRef 与相对路径、消费者错误提前停止、独立访问/深度预算，以及通用 inspector 不需要业务类型代码。

`compile-fail.json` 含 4 条 snapshot 专用负例：`Adapter[T]` 参数类型不匹配（`E4014`）、同形不同名类型混用（`E4014`）、外部包结构体字面量伪造 `Adapter[T]`（`E4036`/`E4033`）、外部包访问私有源字段（`E4091`）。连同既有 17 条负例，每个后端共 21 条隔离编译负例；全部预期 `moon check` 非零退出并匹配锁定工具链实际诊断。

旧 handoff 的 101 测试/82 命令属于历史批次；当前实际数量以根 `_build/evidence/snapshot/report.json` 为准。工具链必须是 `moon 0.1.20261207 (454d7df 2026-12-07)` 与 `moonc v1.0.0-rc2+ca74ebe6d (2026-12-04)`。

生成器（M4）、原对象写入与动态调用（M6）、完整 M1/M2/M3/M4/M5 验收仍为 NOT RUN。snapshot 的隔离保证以取样期间源数据不被并发或回调修改为前提，不代表线程安全。自定义 adapter 的无限循环或恶意分配不属于框架可自动约束范围；递归 adapter MUST 使用 `SnapshotSession::descend` 在递归前检查会话深度。
