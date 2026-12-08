# MoonBit 反射实现可行性与语言证据

证据核查日：2026-12-08。本文记录语言能力研究和隔离探针，**不是框架实现或 MVP 验收报告**。规范性行为以 [spec/contract.md](../../spec/contract.md) 为准。

## 1. 结论与可信范围

今天可行的最小实现是：显式描述符 + 具体 `Adapter[T]` + 脱离源对象的有限 `Value` 快照 + 显式注册。`Adapter[T]` 保留宿主 `T`，其闭包将数据投影为统一树；消费者只遍历树。注册表只保存描述符，不保存需要恢复为任意 `T` 的异构对象。

本机已在 `wasm-gc`、`js`、`native` 三个后端运行验证以下语言原语：递归 enum、含 `Array[Value]` 的递归载荷、泛型结构体函数值字段、闭包捕获、对象安全 trait 的 `&Trait`、默认 derive，以及 typed error 捕获并转换为 `Result`。这些原语足以支持候选架构，尚未证明完整 `Value` 封装、预算、身份或生成器已实现。

| 证据层级 | 已知情况 | 对设计的影响 |
| --- | --- | --- |
| 实测 | `Adapter[T]` 可包含 `(T) -> Result[Value, ReflectError]` | typed 入口不必依赖任意 cast |
| 实测 | 闭包和 trait object 可保留原对象；修改源可变字段后读取新值 | 它们可以做未来 live handle，但不自动满足 snapshot 语义 |
| 实测 | 递归 enum + `Array[Value]` 能编译运行 | 可用明确 sum type 表达有限快照 |
| 实测 | 默认没有名为 `Any` 的可直接使用类型；自定义 `#derive(Reflect)` 被拒绝 | 不设计依赖内建 Any/downcast 或自定义 derive 的 MVP |
| 实测 + 官方说明 | 可对象化 trait 必须遵守 object safety；返回 `Self` 的 trait 被拒绝 | `&Reflect` 不等于通用 `clone/downcast/decode[T]` 容器 |
| 实测 | `ArrayView` 随底层变化；只读外层数组保留嵌套可变元素 | 封装、递归复制和预算是 M1/M3 必测要求 |
| 未证 | 跨后端任意安全 downcast、可靠对象身份、完整源码 AST 插件接口 | 不纳入 MVP 必需能力，不以字符串 ID 替代类型证明 |

“没有直接可用的 `Any`”仅指本次工具链、默认命名空间和已查核心包；不能据此证明未来或所有外部库都不存在此能力。框架选定路径无需等待它。

## 2. 环境与来源

### 2.1 本机工具链

```text
moon version
moon 0.1.20261126 (ccd306a 2026-11-26)

moonc -v
v1.0.0-rc1+3c0520448 (2026-11-26)
```

执行位置为 macOS `/tmp/moonreflect-feasibility`，`/tmp` 在诊断中规范化为 `/private/tmp`。生成测试模块使用 `moon new ... --user moonreflect --name feasibility`；它产生 `moon.mod` 和 `moon.pkg`，不是 JSON manifest。探针没有添加第三方依赖，源码未使用 FFI、原始指针、布局转换或 unchecked cast。测试执行中使用了绝对 moon 路径以避免临时目录 shell PATH 不同。

`moon check --help`、`moon build --help`、`moon test --help` 均列出 `wasm`、`wasm-gc`、`js`、`native`、`llvm`、`all`。**列出选项不代表本研究已经验证所有后端**；本次运行矩阵只有 `wasm-gc/js/native`。

### 2.2 官方一手资料

官方站点读取返回 403，改读官方 GitHub 文档仓库原文，未采用第三方教程代替能力证明。读取 `main` 后核实当时提交为 [`da4ccae3f7eec8aeabecf5ea5a0382c2cb339def`](https://github.com/moonbitlang/moonbit-docs/commit/da4ccae3f7eec8aeabecf5ea5a0382c2cb339def)，提交时间 2026-12-04；下面固定至该提交供重查。文档比本机工具链新，因此存在差异时，以锁定工具链的实测界定当前实施基线。

| 来源 | 本文使用的事实 |
| --- | --- |
| [Methods / trait objects](https://github.com/moonbitlang/moonbit-docs/blob/da4ccae3f7eec8aeabecf5ea5a0382c2cb339def/next/language/methods.md) | `&Trait` 擦除具体类型；object safety 要求 `Self` 仅出现为第一参数；`impl` 不自动提供任意 dot 方法 |
| [Deriving traits](https://github.com/moonbitlang/moonbit-docs/blob/da4ccae3f7eec8aeabecf5ea5a0382c2cb339def/next/language/derive.md) | `#derive` 的内建支持集合、`Default::default()`、Debug 以及 enum 默认分支约束 |
| [Fundamentals](https://github.com/moonbitlang/moonbit-docs/blob/da4ccae3f7eec8aeabecf5ea5a0382c2cb339def/next/language/fundamentals.md) | 泛型、闭包、enum、`Result`、集合可变性；view 自身只读不意味着底层不变 |
| [Packages / visibility](https://github.com/moonbitlang/moonbit-docs/blob/da4ccae3f7eec8aeabecf5ea5a0382c2cb339def/next/language/packages.md) | 默认抽象类型、`pub` 只读、`pub(all)`、字段 `priv`、同包访问边界 |
| [Package configuration / Rule and dev_build](https://github.com/moonbitlang/moonbit-docs/blob/da4ccae3f7eec8aeabecf5ea5a0382c2cb339def/next/toolchain/moon/package.md) | `moon.pkg`、开发期生成命令；依赖消费时不触发预构建，应提交生成文件；路径语义与本机存在差异，见第 6 节 |
| [官方 core](https://github.com/moonbitlang/core) 与本机 `.moon/lib/core/builtin/traits.mbt`、`readonlyarray.mbt` | 实际 `&Logger`、泛型 `impl`、`ReadOnlyArray` API 的存在；本地实现只作为当前分发内容证据 |

官方 error-handling 页面及 GitHub 原文分别遇到 403／超时，本研究不将其当作已读来源；错误能力由第 4 节完整探针和本机编译运行证明。文档网络状态不能当作语言能力缺失。

## 3. 可重建的核心探针

下面是实际运行源码。`TypeRef.id : String` 和裸 `Value` 构造器只为缩小语言实验；它们**不符合框架正式身份与封装契约**。正式实现使用结构化 TypeRef、每节点身份、opaque Value 和受控构造器。`Unsupported` 也是本探针自有错误，与规范要求的错误全集无等价声明。

创建一个新临时模块，把代码放入根包 `feasibility_wbtest.mbt`，清空 `moon new` 生成的示例白盒测试（只操作这份新建临时模块）。不要把该实验模块的自动生成 Git 仓库或 `_build` 提交到本项目。

```sh
moon new /tmp/moonreflect-feasibility-repro --user moonreflect --name feasibility
cd /tmp/moonreflect-feasibility-repro
# 用下列代码替换 feasibility_wbtest.mbt
moon test feasibility_wbtest.mbt --target wasm-gc
moon test feasibility_wbtest.mbt --target js
moon test feasibility_wbtest.mbt --target native
```

```moonbit
///|
#derive(Eq)
struct TypeRef {
  id : String
}

///|
enum Value {
  I(Int)
  S(String)
  Sequence(Array[Value])
  Record(TypeRef, Array[(String, Value)])
}

///|
enum ReflectError {
  Unsupported(String)
}

///|
struct Adapter[T] {
  type_ref : TypeRef
  encode : (T) -> Result[Value, ReflectError]
}

///|
#derive(Eq, Default)
struct User {
  name : String
  mut age : Int
}

///|
trait Readable {
  read(Self, String) -> Result[Value, ReflectError]
}

///|
impl Readable for User with fn read(self, key) {
  match key {
    "name" => Ok(S(self.name))
    "age" => Ok(I(self.age))
    _ => Err(Unsupported(key))
  }
}

///|
struct LiveView {
  read : (String) -> Result[Value, ReflectError]
}

///|
fn[T : Readable] make_live(value : T) -> LiveView {
  { read: fn(key) { value.read(key) } }
}

///|
fn[T] make_adapter(id : String, f : (T) -> Value) -> Adapter[T] {
  { type_ref: { id, }, encode: fn(value) { Ok(f(value)) } }
}
///|
test "recursive values typed adapters trait objects captured value" {
  let user = User::{ name: "Ada", age: 20 }
  let live = make_live(user)
  let obj : &Readable = user
  let adapter : Adapter[User] = make_adapter("moonreflect/feasibility.User", fn(u) {
    Record({ id: "moonreflect/feasibility.User" }, [("name", S(u.name)), ("age", I(u.age)), ("other", Sequence([I(1), S("x")]))])
  })
  let snapshot = (adapter.encode)(user)
  user.age = 21
  assert_true(match snapshot {
    Ok(Record(_, fields)) => match fields[1].1 { I(age) => age == 20; _ => false }
    _ => false
  })
  assert_true(match (live.read)("age") { Ok(I(age)) => age == 21; _ => false })
  assert_true(match obj.read("age") { Ok(I(age)) => age == 21; _ => false })
  assert_eq(adapter.type_ref.id, "moonreflect/feasibility.User")
  let d : User = Default::default()
  assert_eq(d.age, 0)
  assert_eq(d.name, "")
}
```

三条命令分别返回 exit 0，摘要均为 `Total tests: 1, passed: 1, failed: 0.`。实际断言证明：

1. `snapshot` 持有原始 `age == 20` 的投影；将源 `age` 改为 21 不改变这个已复制的标量。
2. 闭包 `LiveView` 和 `&Readable` 再读时得到 21；因此 trait object／closure 是保留能力的工具，不是自动快照或不可变保证。
3. generic `Adapter[User]` 可以捕获编码函数并递归构造数据。
4. `#derive(Eq, Default)` 能生成实现，默认 `User` 的名字为空、年龄为 0。

现代语法需注意：泛型函数写成 `fn[T] make_adapter`；函数值字段调用写成 `(adapter.encode)(value)`；`adapter.encode(value)` 会尝试找同名方法而报 E4015。没有 `extend` 时 `User::default()` 也被拒绝，应使用带预期类型的 `Default::default()`。旧 `} derive(...)` 和 `derive(Show)` 在本工具链发出 deprecated 警告；生成器应输出 `#derive`，调试测试优先 `Debug`，不要把调试文本当身份或稳定协议。

## 4. 错误处理与只读反例

### 4.1 业务错误可以转为显式 Result

文件 `error_probe_wbtest.mbt`：

```moonbit
///|
suberror ProbeFailure {
  Missing(String)
}

///|
fn might_fail(flag : Bool) -> Int raise ProbeFailure {
  if flag { raise Missing("field") }
  42
}

///|
test "typed error adaptation" {
  let converted : Result[Int, String] = try {
    Ok(might_fail(true))
  } catch {
    Missing(name) => Err(name)
  }
  assert_eq(converted, Err("field"))
}
```

执行 `moon test error_probe_wbtest.mbt --target wasm-gc`，再分别改为 `js`、`native`，均 exit 0、1/1 通过。候选架构可选择普通 enum `ReflectError` 作为 `Result` 的错误值，在接入会 `raise` 的业务 getter 时进行显式转换。正式适配器仍需遵循错误路径和泄露约束，不把任意异常文本直接向外透传。此例不承诺 FFI trap、panic 或资源耗尽可被正常错误捕获。

### 4.2 只读容器不是深度不可变证明

文件 `array_probe_wbtest.mbt`：

```moonbit
///|
test "readonly view does not freeze nested mutable state" {
  let source = [1, 2]
  let view : ArrayView[Int] = source[:]
  source[0] = 9
  assert_eq(view[0], 9)
  let nested = [[1]]
  let outer_copy = ReadOnlyArray::from_array(nested[:])
  nested[0][0] = 8
  assert_eq(outer_copy[0][0], 8)
}
```

三后端分别执行 `moon test array_probe_wbtest.mbt --target <backend>`，均 exit 0、1/1 通过。

第一项确认 `ArrayView` 引用的底层数组仍可变化；第二项确认即使外层转换为 `ReadOnlyArray`，嵌套数组仍保持引用。因此下列方案不满足规范：仅把 `Array` 包成 view、只复制顶层、对外公开内部 `Array[Value]`。M1/M3 必须证明入口递归取样、内部节点封装和出口集合访问不能泄露可变别名。不可变 scalar 的成功实验不等价于这项完整保证。

### 4.3 enum 可以直接表达具名 payload

以下完整 `enum_probe_wbtest.mbt` 在 `wasm-gc/js/native` 分别运行，均 exit 0、1/1 通过，无需辅助 struct 才能表达具名分支。`name~ : String` 声明标签，`name="Ada"` 构造，`Named(name~, count~)` 解构。辅助 struct 也是可行的后备实现，但反射描述不能无意增加一层 payload。

```moonbit
///|
enum NamedEvent {
  Empty
  Tuple(Int, String)
  Named(name~ : String, count~ : Int)
}

///|
struct NamedPayload {
  name : String
  count : Int
}

///|
enum WrappedEvent {
  Wrapped(NamedPayload)
}

///|
test "enum named payload and auxiliary struct" {
  assert_true(NamedEvent::Empty is Empty)
  assert_true(NamedEvent::Tuple(1, "x") is Tuple(1, "x"))
  let named = NamedEvent::Named(name="Ada", count=3)
  assert_true(match named { Named(name~, count~) => name == "Ada" && count == 3; _ => false })
  let wrapped = WrappedEvent::Wrapped({ name: "Ada", count: 3 })
  assert_true(match wrapped { Wrapped(payload) => payload.name == "Ada" && payload.count == 3 })
}
```

用 `moon test enum_probe_wbtest.mbt --target <backend>` 重建本项结果。生成器可以直接将 schema 的 unit／tuple／named 三种 payload 映射为这三种构造器形态；生成标识符合法性和重名仍由 M4 严格校验。

## 5. 编译负例与包权限

负例放入独立子包，每个含空 `moon.pkg`，用 `moon check <子包>` 选择性执行；不能把负例混入日常必须通过的框架包。以下退出均非零，错误号码是这次编译器的观察值；后续工具链可改变诊断格式，框架验收应以预期拒绝语义为主。

### 5.1 Any 不是默认可用的动态顶类型

```moonbit
pub fn erased(value : Any) -> Any { value }
```

`moon check bad_any`：E4032，`The type Any is undefined.`。本机核心公开 `.mbti` 的相关检索未发现可用通用 Any/downcast API；`Bench::keep[Any]` 中的 `Any` 只是类型参数名称，不能误读为全局 Any 类型。不能从这个负例推出“类型擦除不可能”；第 3 节已经证明 trait object 擦除可用，但恢复任意具体类型尚无已证基础。

### 5.2 返回 Self 的 trait 不能直接对象化

```moonbit
trait Clone {
  clone(Self) -> Self
}
fn not_object_safe(x : &Clone) -> Unit { ignore(x) }
```

`moon check bad_object`：E4038，`Trait object for Clone is not allowed: Self occur in the return type of method clone`。对象安全 trait 只暴露既定方法，不提供任意类型相等见证；泛型 typed adapter 和 erased visitor 必须分开设计。

### 5.3 普通库不能凭 trait 名获得自定义 derive

```moonbit
trait Reflect {
  reflect(Self) -> String
}
#derive(Reflect)
struct Model {
  x : Int
}
```

`moon check bad_derive`：E4077，`Don't know how to derive trait Reflect for type Model`。MVP 应生成普通 `.mbt`，不能把 `#derive(Reflect)` 写进用户示例却没有可用编译器扩展。

### 5.4 私有字段访问是包边界，不是源文件边界

同一个 `privacy` 包中的 `user.mbt`：

```moonbit
pub struct User {
  priv secret : String
  name : String
}
pub fn create() -> User { { secret: "hidden", name: "Ada" } }
```

同包另一个文件 `user.reflect.mbt`：

```moonbit
pub fn authorized_secret(user : User) -> String { user.secret }
```

`moon check privacy`：exit 0。外包 `consumer/moon.pkg` 声明 `import { "moonreflect/feasibility/privacy" }` 后尝试：

```moonbit
pub fn unauthorized(user : @privacy.User) -> String { user.secret }
```

`moon check consumer`：E4091，`User has no field secret`。可见性由所在包的编译权限决定；从同包读取也只证明“可以”，不意味着反射应默认公开它。正式生成器首版只生成 schema 自有类型，私有字段必须经过显式投影授权。既有外部包类型只能用其公开 API 或由类型所属包提供适配器，schema 配置不能绕过编译器权限。

默认抽象类型适合隐藏 `Value` 内部表示；`pub` 表示外包可读取表示但不可直接构造／修改，不等于深度 freeze。`pub(all)` 会扩大构造／修改能力，应由 M1 的独立消费包负例验证最终封装边界。

## 6. 生成器、构建与版本差异

本机通过下面的 `buildprobe/moon.pkg` 运行了最小生成实验：

```moonbit
rule(name: "copy", command: "cat $input > $output")
dev_build(rule: "copy", input: "model.txt", output: "model.generated.mbt")
```

包内 `model.txt` 内容是 `pub fn generated_answer() -> Int { 42 }`，白盒／外部测试调用生成函数断言得到 42。`moon test buildprobe --target wasm-gc` 返回 exit 0、1/1 通过。真实实验为黑盒测试未限定导入名产生过一项 test_unqualified_package warning，能力验证未使用 `--deny-warn`；正式生成产物不得照搬这个警告。

**文档与工具链有一个已观察到的差异**：固定的官方文档说 `dev_build` 输入／输出路径相对 module root；本机将 `input: "buildprobe/model.txt"` 实际解析为 `/tmp/.../buildprobe/buildprobe/model.txt`，且拒绝把相同前缀的输出加入包编译。改为包内 `model.txt`／`model.generated.mbt` 成功。未来集成 hook 前须对锁定版本再测，不能直接把当前文档语义当所有历史版本事实。

官方文档还明确：下游作为依赖消费包时不触发开发期预构建。因此建议：

- M4 用显式宿主命令运行 schema 生成器，生成普通 `.mbt` 并提交产物；普通消费者 `moon build` 不要求 Python 或下载工具。
- 生成器提供确定性的 `--check` 漂移检查，由 CI 显式调用；hook 仅作为作者本地便利选项，不是正确性的唯一来源。
- 第一期 schema 生成自有类型、描述符和 `Adapter[T]`，保留手写 adapter 接入现有类型；无需实现通用 MoonBit 解析器。
- `.mbti` 可帮助检查外部公开 API，不能据此恢复隐藏字段、完整注解或生成未授权 accessor；不解析 `.mi` 或编译器内部布局。
- 锁定 `moon/moonc` 版本并记录 manifest 格式。本机基线使用 `moon.mod`／`moon.pkg`；迁移与支持旧 JSON 格式不是 MVP 的隐含要求。

未实测完整编译器扩展 API、未来自定义 derive 机制或 IDE 输出长期稳定性；它们不是本方案的构建前提。

## 7. MVP 能力、延期能力与阻塞时降级

| 能力 | 当前可实施路径 | 验收前必须补的证据 | 阻塞时的范围选择 |
| --- | --- | --- | --- |
| 结构化类型身份 | 自有 `TypeKey/TypeRef` 数据，递归参数列表 | 单独测试泛型闭合实例、相等／冲突、跨后端一致性 | 不用 name/hash/string 当 cast 证明 |
| 元数据图 | 以 TypeRef 引用；冻结前验证有限图 | 批次原子性、互递归、未解析引用和预算 | M2 可单独交付 metadata 子集，但不能称值反射已完成 |
| 值读取 | `Adapter[T]` 产生受控快照 | opaque 封装、逐节点类型检查、深度复制与路径错误 | typed 普通函数是语法备选，不能退化为任意 cast |
| 泛型 | typed adapter 组合 + 具体实例描述符 | 子 adapter 参数和生成实例化的一致性 | 不提供动态重建任意 `T` |
| 字段写入 | 后续 typed command 或 decode/rebuild | 可变别名、权限、失败原子性、所有后端 | MVP 明确无原对象写入 |
| 动态调用 | 未来显式生成调用表 | 参数类型、返回值、异常与可选参数规则 | MVP 不发布占位成功的 invoke API |
| 循环值 | 在共享上下文中限制深度／节点，返回 `LimitExceeded` | 自循环、互循环、巨大树都能在分配前按预算终止 | 不承诺精确 CycleDetected 或图身份保持 |
| 多后端 | 核心避免 FFI／布局，逐后端测试 | 完整契约矩阵与大 Int64、NaN 等边界 | 失败需修复或公开 ADR 缩减承诺，不能用单条 all 结果替代 |

深度根为 0、节点包括根、共享子对象复制重复计数、UTF-8 文本预算、正好达到阈值可成功，均跟随规范。不能先无界建完整树再事后检查预算。源码任意第三方闭包可无限循环或分配，普通库没有自动沙箱化保证；内置／生成 adapter 必须使用受控构造上下文。

## 8. 给架构与验收 agent 的讨论结论

本轮与主架构和交付 agent 已对齐以下取舍：

1. `&Trait` 和 closure 的存在不等于具有可恢复任意 `T` 的 Any；MVP 明确采用 typed adapter + detached Value。活对象句柄另立 ADR。
2. `snapshot` 必须是架构的真实行为：源可变字段／源数组／嵌套数组变化均不影响快照，出口集合也不能修改内部值。仅元数据或只读 view 不能作为 M3 完成证据。
3. 没有可靠跨后端 object identity 时循环输入以 `LimitExceeded` 终止；类型图循环则通过 TypeRef 与 visited 集支持，不能混同为值循环禁用所有递归类型。
4. 先手写 adapter 证明完整契约，再做 schema 生成；自定义 derive、源码扫描和编译器插件均不成为第一版关键路径。
5. 文档与本机工具链的预构建路径差异支持“显式生成命令 + 提交产物 + 漂移检查”的交付选择；后续 agent 不应默默依赖未锁版本的 hook。

M1 尚须提供真实多包封装和完整预算原型；M3 尚须实现真实快照；M4 尚须编译生成产物；M5 尚须运行完整后端矩阵。本文中的语言探针通过不替代这些开发验收门禁。
