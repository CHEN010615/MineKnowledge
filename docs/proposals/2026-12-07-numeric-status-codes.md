# 提案：执行结果和状态统一用数字状态码传递，代码里不含错误描述文字

- 状态 **已批准**（用户 2026-12-07 确认，第 6 节四项都按建议：程序错误的断言信息保留；不再发布 `0.1.0` 正式版，改完后发 `0.2.0-rc.1`）；api-v0、architecture.md §5.2、AGENTS.md §3 已同步
- 提出：编排者，按用户 2026-12-07 的要求起草
- 状态码表：[docs/status-codes.md](../status-codes.md)
- 涉及：`api`（对外接口、Fake、契约用例、生成的绑定）、`ports`、`domain`、各实现 crate 的错误类型，以及以后的 iOS、Android App
- 版本影响：**大版本变更**（删除字段、改变类型，architecture.md §7.2）。`0.1.0` 只发布过 `rc.1`，App 还没开始写，现在改代价最小；建议不再发布 `0.1.0` 正式版，改完后直接发 `0.2.0-rc.1`

## 动机

用户要求（2026-12-07）：

1. 各类执行结果（未执行、执行失败、执行成功等）以数字形式向外传递，类似 HTTP 状态码（200 成功、401 鉴权失败、404 找不到）。
2. 整理一份状态码表。
3. 代码里不允许包含错误的详细描述字符串。

现状：api-v0 用 `ErrorCode` 枚举表示错误，`ErrorInfo.detail` 带一段“只用于日志的脱敏说明”；任务、导入、对话等状态用各自的枚举；`ports` 的 `PortError` 带英文描述（`thiserror` 的 `#[error("...")]`）；`domain` 构造错误时带描述文字；`AdapterError` 的 `Io`、`Unexpected` 带 `detail` 字符串。

## 1. 状态码

按 [status-codes.md](../status-codes.md)：`HTTP 状态 × 100 + 序号`，5 位整数。第一位是大类（1 未结束、2 成功、4 需要用户或调用方处理、5 core 或外部出错），前三位借用 HTTP 状态的含义，App 不认识某个码时可以按前三位、再按第一位退回通用文案。原 api-v0 §12 的 41 个错误码全部有对应的数字，另外新增 `NotStarted`、`Queued`、`Running`、`PausedBackground`、`PausedPreempted`、`Ok`、`Empty`、`PartiallyFailed`、`AlreadyExists`、`SourceGone`、`NotProcessed`，用来表示原来枚举里的非错误状态。

## 2. 对外接口的修改（api-v0）

1. **`ErrorInfo` 改为 `Status`**：

   ```
   record Status {
     code: u32,         // status-codes.md 的状态码
     retryable: bool,   // 原样重试是否可能成功；只有 4xxxx、5xxxx 可能为 true
   }
   enum CoreError { Failure { status: Status } }   // 只会是 4xxxx、5xxxx
   ```

   删除 `detail`。
2. **原来的状态枚举改为“状态码加数据字段”的记录**，例如：

   ```
   record JobState { status: Status }
   record EmbeddingState { status: Status, done_chunks: Option<i32>, total_chunks: Option<i32> }
   record ImportOutcome { status: Status, doc_id: Option<DocId>, existing_doc_id: Option<DocId>, existing_name: Option<String> }
   ```

   每个数据字段在哪些状态码下必有，写在字段注释里（例如 `doc_id` 在 20000 时必有），由契约测试保证。完整对应关系见 status-codes.md 第 3 节。涉及：`JobState`（含 `PauseReason`）、`EmbeddingState`、`LibraryStatus`、`DownloadState`、`TurnStatus`、`ImportOutcome`、`ConnectionTestResult`、`BackgroundRunOutcome`，以及事件里携带它们的地方（`JobEvent`、`AnswerEvent` 等）。
3. **`AdapterError` 改为 `record AdapterError { code: u32 }`**，取值见 status-codes.md 第 3 节最后一行，删除 `detail`。
4. api-v0 §1.8 的向前兼容规则改为：App 遇到不认识的状态码，按 `code / 100`、再按第一位大类显示通用文案。
5. api-v0 §12 改为引用 status-codes.md。

**代价**：Swift、Kotlin 里不再能对状态做穷举的 `switch`，状态和数据字段的对应关系靠注释和契约测试保证，而不是靠类型。好处是状态和错误统一成一种表示，App 的文案和日志都只处理数字。

## 3. 代码里不含错误描述文字

适用范围（建议，待用户确认，见第 6 节第 3 项）：

1. **对外传递的错误和状态**（`Status`、`CoreError`、`AdapterError`、事件）：只有状态码和 `retryable`，没有文字。
2. **core 内部的错误类型**（`ports` 的 `PortError`、各 crate 的内部错误、`domain` 的错误）：可以继续用 Rust 枚举表示（类型安全），但每个变体对应一个状态码（`fn code(&self) -> u32`），`Display` 只输出状态码（例如 `E50201`），删除所有 `#[error("…")]` 描述和构造错误时传入的描述字符串。携带的非文字数据（例如 `io::ErrorKind`、页号）可以保留。
3. **日志**：只记录状态码和不敏感的标识（任务 ID、文档 ID），不记录描述文字。core 现在没有日志输出，以后加时按这条做。
4. **不在范围内**（建议）：
   - 测试代码和一致性套件里的断言信息（例如 `SuiteError::Violation("…")`），它们不进入产品，只帮助定位测试失败；
   - 构建脚本（`build.rs`、`scripts/`）的报错；
   - **程序错误的断言**（`expect("…")`、`precondition`、`check`）：AGENTS.md §3.1 要求内部约定被破坏时用 `expect("具体原因")` 报错，这类信息只在程序崩溃时出现，不是“错误的描述”，去掉会让崩溃难以定位。如果用户希望连这类也去掉，改为 `expect` 只写状态码，同时修改 AGENTS.md §3.1。

## 4. 实施顺序（AGENTS.md §2.2 第 2 条）

1. 本提案和 status-codes.md 评审通过，编排者同步 api-v0（§1.6、§1.8、§3～§11 里用到状态枚举的地方、§12、§13、§15）和 architecture.md §5.2。
2. `api`：类型修改、状态码常量表（只有一份，`retryable` 也在这里定义）、Fake、契约用例（`crates/api/contract/cases/` 里的错误码名字改为数字）、Kotlin 和 Rust 执行器、重新生成绑定、版本号改为 `0.2.0`（绑定变化必须伴随版本号变化，见 `scripts/check-bindings-version.sh`）。
3. `ports`：`PortError` 去掉描述文字，加 `code()`；同步一致性套件。
4. `domain`（B3e）：错误构造去掉描述字符串，内部错误到状态码的映射只做一次（在 `domain` 边界）；M2 的实现直接按新接口写。
5. `pdf`、`embed`、`index`、`llm`：检查自己 crate 里的错误描述字符串并去掉（按第 3 节的范围）。
6. 发布 `0.2.0-rc.1`，iOS App（B1）按新接口开发。

## 5. 不选的做法

| 做法 | 问题 |
|---|---|
| 只把错误码改成数字，状态枚举保持不变 | 不满足“未执行、执行成功等状态也以数字传递”的要求；App 要同时处理两套表示 |
| 枚举保留，额外加一个数字 `code` 字段 | 同一个状态有两种表示，可能不一致 |
| 完全照搬 HTTP 的三位数状态码 | 同一个 HTTP 状态下有多个不同原因（例如 422 下的损坏、加密、没有文字层），三位数不够区分；五位数的前三位仍然是 HTTP 状态 |
| 保留 `detail` 但只放英文 | 不满足“代码里不含错误描述”的要求；排查问题靠状态码和测试，不靠日志文字 |

## 6. 需要用户确认的事项

1. 编码结构（`HTTP 状态 × 100 + 序号`）和 status-codes.md 第 2 节的分配。
2. 状态枚举也改为状态码（第 2 节第 2 项），接受 Swift、Kotlin 里失去穷举检查的代价。
3. “不含错误描述文字”的范围（第 3 节），特别是程序错误的断言信息是否保留。
4. 不再发布 `0.1.0` 正式版，改完后发 `0.2.0-rc.1`。
