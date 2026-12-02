# 提案：适配器方法和错误字段改名，避开 Kotlin 冲突

- 日期：2026-12-02
- 状态：**已批准**（用户 2026-12-02 确认）
- 实施任务：[A8](../plans/tasks/A8-adapter-rename-and-jobstream-cancel.md)
- 影响的文档：api-v0 §13.1、§13.2、§13.3、§14.2（已同步）

## 动机

A5 的 Kotlin 契约执行器发现，UniFFI 0.33 为 api-v0 §13.1 生成的 Kotlin 绑定**编译不过**。编排者去掉 A5 的修补脚本后复现了这个问题：

1. `FileSource.close()` 和 `FolderSource.close()`：App 实现的适配器，经 UniFFI 包装后同时实现 `AutoCloseable`，于是有两个同名的 `close()`，编译报 `Conflicting overloads`。
2. `AdapterError::Io { message }` 和 `Unexpected { message }`：生成的 Kotlin 异常类继承 `Throwable`，`message` 字段和 `Throwable.message` 重名，编译报 `Conflicting declarations` 和 `'message' hides member of supertype`。

A5 现在是先修补生成的代码，再编译，所以测试能跑。但发布的 AAR（A6）和 Android App（B2）都要用原始绑定。之前 `FolderSource.open` 改名为 `open_file`，也是因为生成的 Swift 头文件有冲突，这次是同一类问题。

## 新旧签名

| 位置 | 旧 | 新 |
|---|---|---|
| `FileSource` | `fn close()` | `fn finish()` |
| `FolderSource` | `fn close()` | `fn finish()` |
| `AdapterError::Io` | `Io { message: String }` | `Io { detail: String }` |
| `AdapterError::Unexpected` | `Unexpected { message: String }` | `Unexpected { detail: String }` |

语义不变：
- `finish()` 表示 core 不再读这个来源，App 释放文件句柄和安全作用域。`FileSource` 恰好调用一次；`FolderSource` 在它打开的所有 `FileSource` 都 `finish()` 之后才调用（§13.2 第 4 条）。
- `detail` 和 `ErrorInfo.detail` 一样，只用于日志，不对外透传（A2 已经保证适配器的原始信息不会进入 `ErrorInfo.detail`）。

**为什么用 `finish` 而不是别的名字：**
- `close` 和 `destroy` 会和 UniFFI 生成的 `AutoCloseable` / `Disposable` 冲突。
- `release` 会和 `SourceResolver.release(token)` 混淆，那个方法是释放持久权限，语义不同。
- `finish` 在 Swift、Kotlin 和 UniFFI 生成的代码里都没有冲突。A8 要用原始绑定能编译来证明这一点。

## 版本

0.1.0 还没有发布，也没有任何 App 依赖这些名字（iOS App 和 Android App 都还没开工），所以直接修改冻结的 api-v0，不升版本号。0.1.0 发布之后再有这类改动，就属于大版本变更（architecture.md §7.2）。

## 对各方的影响

| 对象 | 影响 |
|---|---|
| `mk-core` | `adapters.rs` 改名，调用处和测试替身同步修改；A5 的 Rust 和 Kotlin 执行器、修补脚本、`FORMAT.md` 同步修改；修补脚本删除 |
| iOS App（B1） | 实现 `FileSource`、`FolderSource` 时，方法名用 `finish()`；`AdapterError` 的关联值名是 `detail`。还没开工，没有改动成本 |
| Android App（B2） | 同上，Kotlin 侧。还没开工 |
| A6 发布流水线 | 必须在 A8 合并之后才能生成并提交 `bindings/`；不得引入任何修补生成代码的脚本 |
