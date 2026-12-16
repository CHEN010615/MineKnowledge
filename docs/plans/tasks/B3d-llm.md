# B3d `llm`：用 reqwest 实现 `ChatClient` 和 `Downloader`

- 仓库：`mk-core`
- 分支：新建，例如 `feat/b3d-llm`
- 依赖的接口：api-v0 §15 的 `ChatClient`、`ChatEventStream`、`Endpoint`、`ChatRequest`、`ChatEvent`、`Downloader`（以合并后的 `crates/ports` 为准），语义见 [ports 缺口提案](../../proposals/2026-12-02-ports-gaps.md)第 3、4、9 条；两种 API 格式见 api-v0 §11.2；错误码见 api-v0 §12；网络规则见 architecture.md §6
- 共同约定：[README.md](README.md)，特别是“B3 真实 core 的共同约定”
- **开工条件**：见 README
- 后续使用方：`domain`（B3e）的对话、测试连接、模型下载；`api` 组合根（B3f）

## 0. 目标

`crates/llm` 提供两个类型（例如 `HttpChatClient`、`HttpDownloader`），用 reqwest + rustls + rustls-platform-verifier 实现：

- `ChatClient`：OpenAI 和 Anthropic 两种格式的流式调用、SSE 解析、错误映射；
- `Downloader`：带断点续传的文件下载。

两者都对着本 crate 里的本地测试服务通过 `chat_client_suite` 和 `downloader_suite`。

这是 core 里唯一联网的 crate。整合仓库的模拟厂商服务（B4）用于端到端测试，不替代本 crate 的测试服务。

## 1. 开工前要确认的事

1. **Android 上的系统证书校验**：rustls-platform-verifier 在 Android 上要通过 JNI 拿到 `Context` 初始化，还要求 App 打包它附带的 Kotlin 组件。先查清楚具体要求，写成一段说明交给编排者：初始化需要什么参数、谁来调用、AAR 里要加什么。这会影响 `api` 的组合根（B3f）、发布用的 Android 工程（`android/`）和 Android App（B2），这些都不在本任务范围内。本任务只负责让 `llm` 提供初始化入口，并在 Linux 上测通。
2. **同步接口和异步客户端**：`ports` 的接口是同步的，reqwest 是异步的。建议每个客户端在构造时建一个自己的 tokio 运行时（固定的少量线程），不要每次调用都新建运行时，也不要用 `reqwest::blocking`（它取消不了正在等待的读取）。如果有更好的做法，开工前提出来。

## 2. 要做的事

### 2.1 请求

| 格式 | 地址 | 认证 | 要点 |
|---|---|---|---|
| OpenAI | `{base_url}/chat/completions`；`base_url` 含版本路径，例如 `https://api.openai.com/v1` | `Authorization: Bearer <key>` | `stream: true`；`max_tokens` 用 `max_output_tokens`；消息按原顺序发送 |
| Anthropic | `{base_url}/v1/messages`；`base_url` 不含版本路径 | `x-api-key: <key>`，`anthropic-version: 2023-06-01` | `stream: true`；`system` 角色的消息放到请求顶层的 `system` 字段 |

- Anthropic 格式只接受最多一条 `system` 消息，并且必须在第一条；否则返回 `InvalidArgument`（这是 `domain` 组装请求时的程序错误，不做合并）。
- 拼接 `base_url` 时不要假设它有没有结尾的 `/`：去掉结尾的 `/` 再拼，这是对用户输入格式的统一处理，不是兜底。`base_url` 的合法性由 `domain` 在保存厂商配置时校验。

### 2.2 SSE 解析

1. 按 SSE 规范解析：一个事件可能跨多个 TCP 包，一个包里也可能有多个事件；多字节 UTF-8 字符可能被拆开；行尾可能是 `\n` 或 `\r\n`；忽略注释行和不认识的字段。
2. OpenAI：`data: {...}` 里取 `choices[0].delta.content`，空内容不产生事件；`data: [DONE]` 结束。流里出现 `error` 对象时按 §2.3 映射。
3. Anthropic：处理 `content_block_delta`（`text_delta`）、`message_stop`；忽略 `ping`、`message_start`、`content_block_start` 等；`error` 事件按 §2.3 映射。
4. 不产生 `Usage` 事件（缺口提案第 3 条已删除）。
5. 正常结束产生 `Finished`。连接在结束标记之前断开，返回 `NetworkInterrupted`。

### 2.3 错误映射（api-v0 §12）

| 情况 | `PortError` |
|---|---|
| 401、403 | `ApiKeyInvalid` |
| 429 | `RateLimited` |
| 厂商明确表示模型不存在（OpenAI 的 `model_not_found`，Anthropic 的 `not_found_error` 且指向模型） | `ProviderModelNotFound` |
| 只有 404、没有上述标识（例如 `base_url` 写错） | `ProviderError` |
| 内容策略拒绝（OpenAI 的 `content_policy_violation` 或 `finish_reason: content_filter`；Anthropic 的 `stop_reason: refusal`） | `ContentRejected` |
| 5xx；Anthropic 的 529 和流里的 `overloaded_error` | `ProviderUnavailable` |
| 其他 4xx、无法解析的响应 | `ProviderError` |
| DNS 失败、连接被拒绝 | `NetworkUnavailable` |
| 连接超时、两次收到数据之间超过 `timeout` | `NetworkTimeout` |
| 收到响应头之后连接断开 | `NetworkInterrupted` |
| 证书校验失败 | `TlsError` |
| 取消 | `Cancelled` |

- 哪些错误在 `stream()` 返回、哪些在 `next()` 返回，按缺口提案第 4 条第 1 项。
- 不重试。是否重试由 `domain` 按 `retryable` 决定（api-v0 §1.6）。
- 厂商返回的错误正文**不放进** `PortError`，也不写日志（可能含有用户的问题）。

### 2.4 超时和取消（缺口提案第 4 条）

1. `Endpoint.timeout` 是连接超时，以及两次收到数据之间的最长间隔，不是整次请求的总时长。
2. 取消后，`next()` 在 100 ms 内返回 `Cancelled` 并关闭连接，即使厂商一个字节都没发（architecture.md §11）。`CancelToken` 是轮询式的，`next()` 等待数据时要以较短的间隔（例如 20 ms）检查取消。
3. `stream()` 等待响应头期间也要能取消。

### 2.5 `Downloader`（缺口提案第 9 条）

1. `dest` 已有 `offset` 字节时，发 `Range: bytes=<offset>-`；服务器返回 206 时追加，返回 200 时清空 `dest` 从头写。
2. 写文件失败：空间不足 → `StorageFull`，其他 → `Io`。HTTP 非 2xx → `ModelDownloadFailed`。网络错误同 §2.3。
3. 取消时保留已写入的部分，返回 `Cancelled`。
4. 每写入一定字节数（例如 1 MiB）调用一次 `progress`；总长度取 `Content-Length` 或 `Content-Range`，拿不到时为 `None`。
5. 写入后 `flush`；不在这里校验 SHA-256，那是 `domain` 的事。
6. 下载的超时：连接超时和两次收到数据之间的最长间隔，由构造参数给出，不限总时长（0.6 GB 的文件要下载很久）。

### 2.6 测试服务和测试

1. 在 `tests/` 里写一个本地测试服务（可以用 `hyper` 或直接用 tokio 的 TCP），按脚本返回：流式回答、各种 HTTP 状态、流中错误、发完响应头后不再发数据、中途断开、把一个事件或一个 UTF-8 字符拆到多个包里、206 和 200 的续传响应。
2. TLS：用自签名证书的测试服务验证 `TlsError`。
3. `chat_client_suite` 和 `downloader_suite` 通过（含缺口提案新增的用例）。
4. 本 crate 自己的测试：§2.3 表格的每一行、§2.2 的每种拆包情况、Anthropic 的 `system` 处理、取消后连接在 100 ms 内关闭（在测试服务一侧观察到连接断开）。
5. 新增 `.github/workflows/llm.yml`：Linux 上跑测试和 clippy；交叉编译两个 Android ABI。

## 3. 容易踩的坑

- `Endpoint` 故意没有实现 `Debug`，不要为了打日志给它加上，也不要把请求头、请求体、响应体写进日志或错误。
- reqwest 的 `timeout()` 是整次请求的总时长，流式回答会被它截断。要的是连接超时加读取间隔超时。
- 不要开启 reqwest 的默认 TLS（native-tls / OpenSSL），只用 rustls；检查 `cargo tree` 里没有 `openssl-sys`。
- 有的 OpenAI 兼容厂商在最后一个包里同时发内容和 `finish_reason`，不要丢掉这个包里的内容。
- 有的兼容厂商不发 `[DONE]`，直接关闭连接。按规范这算中断，返回 `NetworkInterrupted`，不要猜测为正常结束；遇到具体厂商的问题，记下来交给编排者。

## 4. 完成标准

| 检查 | 方法 |
|---|---|
| 一致性测试 | `cargo test -p mk-llm`，`chat_client_suite`、`downloader_suite` 通过 |
| 本 crate 测试 | §2.6 第 4 项全部通过 |
| 无 OpenSSL | `cargo tree -p mk-llm -i openssl-sys` 没有结果 |
| lint | `cargo clippy -p mk-llm --all-targets -- -D warnings` |
| 依赖图 | `python3 scripts/check-deps.py` |
| Android | `cargo ndk -t arm64-v8a -t x86_64 build -p mk-llm --release` |
| iOS | 编排者在 Mac 上验证 |
| CI | `llm.yml` 在 PR 上通过 |

## 5. 交接

除了 README 要求的内容，PR 描述里还要写：

- Android 上 rustls-platform-verifier 的初始化要求（§1 第 1 项），以及需要 B3f、A6 的 `android/` 工程和 B2 做什么；
- 运行时的做法和线程数；
- 用真实厂商手动试过哪些（不提交 API Key，不写进 PR），结果如何；没试过就写“未验证”。
