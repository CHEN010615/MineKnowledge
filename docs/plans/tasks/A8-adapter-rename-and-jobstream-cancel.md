# A8 适配器改名（Kotlin 冲突）与 JobStream 取消修复

- 仓库：`mk-core`
- 分支：新建，例如 `fix/a8-adapter-rename`，**基于合并了 A5 之后的 `main`**
- 规模：S～M
- 依赖的接口：api-v0 修订版（2026-12-02），即 §13.1 的 `finish()` 和 `detail`、§13.2 第 4 条、§10.2 的 `JobStream.cancel`
- 依据：[提案：适配器改名](../../proposals/2026-12-02-adapter-rename-for-kotlin.md)（已批准）
- 共同约定：[README.md](README.md)
- 后续使用方：A6（必须等本任务合并后才能生成并提交 `bindings/`）、B1、B2

## 0. 背景和目标

A5 验收时发现了两个问题，本任务一并修掉，并去掉 A5 为了绕过它们留下的临时措施。

1. **生成的 Kotlin 绑定编译不过。** 适配器的 `close()` 和 UniFFI 生成的 `AutoCloseable.close()` 冲突；`AdapterError` 的 `message` 字段和 `Throwable.message` 冲突。A5 用 `crates/api/contract/kotlin/repair-generated.py` 修补生成的代码，测试才能跑。本任务按提案改名，**删掉修补脚本**，用原始生成的绑定通过编译和测试。
2. **Fake 的 `JobStream.cancel()` 不符合 api-v0 §1.4 第 3 条。** 现在调用 `cancel()` 后，`next()` 直接返回 `None`，已经排队的状态和进度事件被丢掉了。A5 把这种情况记录为 `known_failure`（用例 `job-cancel-drains-queued-events`）。api-v0 §10.2 已经补充说明：`cancel()` 之后，`next()` 先返回已经排队的事件，再返回 `None`，没有单独的结束事件。本任务修好 Fake，并去掉这个 `known_failure`。

## 1. 开工条件

**A5 的 PR 已经合并到 `main`。** 本任务要修改 A5 的执行器、用例和脚本，所以不能和 A5 同时进行。

## 2. 范围

| 可改 | 不可改 |
|---|---|
| `crates/api/src/`；`crates/api/tests/`；`crates/api/contract/`（执行器、用例、`FORMAT.md`，删除 `kotlin/repair-generated.py`）；`scripts/run-contract-kotlin.sh`；`docs/fake-scenarios.md`（如果提到了这几个名字） | `crates/api/fixtures/`；`.github/workflows/`；`bindings/`；提案以外的任何导出项 |

## 3. 要做的事

### 3.1 改名

| 位置 | 旧 | 新 |
|---|---|---|
| `FileSource`、`FolderSource` | `fn close(&self)` | `fn finish(&self)` |
| `AdapterError::Io`、`AdapterError::Unexpected` | `message: String` | `detail: String` |

1. 调用处、`#[error(...)]` 的格式串、所有测试替身（`crates/api/tests/**`、`crates/api/contract/rust/`、`crates/api/contract/kotlin/`）都要同步改。
2. 注释和文档里的“关闭”要改成对应的 `finish()` 说法，比如 `documents.rs` 的注释、`FORMAT.md`。
3. **不要保留旧名字做转发**（AGENTS.md §3.3）。

### 3.2 删掉修补脚本

1. 删除 `crates/api/contract/kotlin/repair-generated.py`。
2. 从 `scripts/run-contract-kotlin.sh` 里删掉调用它的那一步。
3. 删除 `FORMAT.md` 里“UniFFI 0.33 的原始 Kotlin 输出存在两个编译冲突”那一段。
4. 改完以后，原始生成的 Kotlin 绑定必须能直接编译。

如果改名之后还有别的编译冲突，**停下来报告**，不要再写新的修补脚本。

### 3.3 修复 `JobStream.cancel()`

1. 调用 `cancel()` 之后：
   - `next()` 先依次返回调用前已经排队的事件，然后返回 `None`；
   - 之后再调用 `next()`，仍然返回 `None`；
   - 调用之后才产生的新事件，不再发给这个流；
   - 任务本身不受影响，继续运行。
2. 这个流的发送端要从任务的订阅列表里移除，避免一直累积。
3. `ChangeStream` 和 `AnswerStream` 的行为不变：
   - `ChangeStream` 取消后直接结束（api-v0 §1.5）；
   - `AnswerStream` 取消后以 `Finished` 结束（api-v0 §7.2）。
4. 注意：`cancel()` 是同步方法，接收端在一个异步锁后面。实现方式由你决定，但不能用睡眠或轮询等待来凑出正确的结果。

### 3.4 用例

1. 删掉 `job-cancel-drains-queued-events` 的 `known_failure`。这个用例在两个执行器上都要直接通过。
2. 补一个 `HistoryTrimmed` 的用例（A5 验收时发现缺少）：
   - 对话超过上下文预算时，回答流里出现 `HistoryTrimmed`，并带有 `dropped_turns`（api-v0 §7.1）；
   - Fake 在对话超过 8 轮时会发出这个事件；
   - 这个用例标为 `fake_only`，因为具体的触发轮数取决于 Fake 的实现。
3. 新增一个 Rust 集成测试，直接测 `JobStream.cancel()` 的语义：已排队的事件全部返回，然后是 `None`，之后的事件不再收到，任务继续完成。

## 4. 完成标准

| 检查 | 方法 |
|---|---|
| 格式、lint、测试 | `cargo fmt --all --check`；`rustfmt --edition 2021 --check crates/api/src/services/*.rs`；`cargo clippy --workspace --all-targets -- -D warnings`；`cargo test --workspace` |
| 依赖图 | `python3 scripts/check-deps.py` |
| 原始 Kotlin 绑定可编译 | `scripts/run-contract-kotlin.sh` 通过；`git grep -n repair-generated` 没有结果 |
| Swift 绑定可用 | `scripts/build-ios-fake.sh` 成功；另外用一个最小的 Swift 文件，实现 `FileSource` 和 `FolderSource`（包括 `finish()`），和生成的 `mkcore.swift` 一起编译通过 |
| 契约测试 | Rust 和 Kotlin 两个执行器都是 **0 个 `known_failure`、0 个失败**，用例数比 A5 多 1 个（`HistoryTrimmed`）；两个执行器各连续运行 5 次都通过 |
| 绑定差异符合提案 | 生成 `main` 和本分支的 Swift 绑定，用 `diff` 对比，把差异贴在 PR 里。差异只能来自提案里的 4 处改名：方法名、字段名、相关的 FFI 符号和校验和。出现其他差异时，说明原因 |

## 5. 交接

除了 README 要求的内容，PR 描述里还要写：
- 绑定差异的摘要，以及它为什么只来自提案里的改名；
- `JobStream.cancel()` 的实现方式；
- 改名后 Kotlin 和 Swift 两侧有没有出现新的命名问题。
