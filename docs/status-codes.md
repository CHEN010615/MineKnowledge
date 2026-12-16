# MineKnowledge 状态码表（草案）

- 状态：**已批准**（用户 2026-12-07 确认，[提案](proposals/2026-12-07-numeric-status-codes.md)）；取代原 api-v0 §12 的错误码表
- 适用范围：core 对外传递的所有执行结果和状态（方法的错误、任务状态、导入结果、对话轮次、下载状态、向量库状态、测试连接），以及 App 平台适配器返回给 core 的错误

## 1. 编码规则

状态码是一个整数：**`HTTP 状态 × 100 + 序号`**，共 5 位。

- 前三位借用 HTTP 状态码的含义（`code / 100`），例如 `40400` 的前三位 `404` 表示“找不到”，`42900` 的前三位 `429` 表示“被限流”。
- 后两位是同一个 HTTP 状态下的具体原因，`00` 是这一类的通用含义。
- 第一位是大类：

| 大类 | 含义 | 例子 |
|---|---|---|
| `1xxxx` | 还没结束：未开始、排队、执行中、暂停 | `10200` 执行中 |
| `2xxxx` | 成功结束，包括部分成功和“已存在、跳过” | `20000` 成功 |
| `4xxxx` | 需要用户或调用方处理：参数、权限、资源不存在、冲突、文件不能用、被取消 | `40400` 找不到 |
| `5xxxx` | core、系统或外部服务出错，通常稍后重试可能成功 | `50301` 无法连接网络 |

规则：

1. **只传数字，不传描述文字。** core 不生成任何给人看的错误描述；文案由 App 按状态码决定，集中管理（v1-scope.md §6.3 第 4 条）。
2. **App 的处理顺序**：认识这个状态码，用它的专用文案；不认识（core 升了小版本），按 `code / 100` 用这一类 HTTP 状态的通用文案；连这一类也不认识，按第一位大类用通用文案（api-v0 §1.8 的向前兼容）。
3. **是否可重试由 core 给出**（`retryable`），App 不自己查表推断。只有 `4xxxx`、`5xxxx` 可能为真。
   - `retryable` 只回答一个问题：**出错之后，要不要显示通用的“重试”按钮**（重新发起刚才失败的那次操作）。
   - 用户主动取消或停止（49900）、任务取消时还没处理的文件（49901）不是出错，`retryable` 为否，不会有通用的“重试”按钮。但接口为这两种情况**单独定义了由用户发起的操作**，入口按各自的前置条件显示，**不看 `retryable`**（2026-12-08 补充）：
     - `retry_last`（重新生成最后一轮）：最后一轮的状态码是 49900 或 4xxxx、5xxxx 时可用（api-v0 §7.2）；
     - `retry_failed`（重试向量库里失败的成员）：向量库状态是 20600（部分失败）时可用，失败的成员包括被取消的（49900，api-v0 §5.2）；
     - 导入时 49901 的文件没有重试入口，用户重新选择文件即可。
4. **已分配的状态码不改含义、不复用。** 废弃的码保留在表里并标“废弃”。新增状态码属于小版本（architecture.md §7.2）。
5. 新增状态码时，优先放进含义最接近的 HTTP 状态下，序号递增；没有合适的 HTTP 状态时，放进 `x00` 段的通用类（`40000` 或 `50000` 段）。

## 2. 状态码表

“App 文案”是建议的中文界面文字，App 可以改写，不影响接口。“可重试”指原样重试是否可能成功。

### 2.1 未结束（1xxxx）

| 状态码 | 标识 | 含义 | 用在 | App 文案（建议） |
|---|---|---|---|---|
| 10000 | `NotStarted` | 没有进行中的工作 | 文档的向量化状态（没有当前模型的向量）、模型下载状态（未下载） | 未向量化 / 未下载 |
| 10100 | `Queued` | 已排队，等待执行 | 任务、文档的向量化状态 | 排队中 |
| 10200 | `Running` | 正在执行 | 任务、文档的向量化、模型下载、向量库（有成员在处理）、对话轮次（正在生成） | 进行中 |
| 10300 | `PausedBackground` | 已暂停：App 不在前台 | 任务；后台运行的结果（时间用完） | 已暂停，回到 App 后继续 |
| 10301 | `PausedPreempted` | 已暂停：模型切换让位给向量化任务 | 任务 | 等待其他任务完成 |

### 2.2 成功（2xxxx）

| 状态码 | 标识 | 含义 | 用在 | App 文案（建议） |
|---|---|---|---|---|
| 20000 | `Ok` | 成功 | 任务完成、文档已向量化、模型已下载、向量库就绪、文件已导入、回答完成、测试连接成功、后台运行完成 | 完成 |
| 20400 | `Empty` | 完成，但没有内容 | 向量库没有成员 | 还没有文档 |
| 20600 | `PartiallyFailed` | 部分成功：没有进行中的工作，但有成员失败 | 向量库 | 部分文档向量化失败 |
| 20800 | `AlreadyExists` | 已存在，已跳过 | 导入时内容重复的文件 | 已存在，已跳过 |

### 2.3 需要用户或调用方处理（4xxxx）

| 状态码 | 标识 | 可重试 | 含义 | App 文案（建议） |
|---|---|---|---|---|
| 40000 | `InvalidArgument` | 否 | 参数不合法（空名称、空清单、超出范围等） | 输入不正确 |
| 40001 | `LibraryEmpty` | 否 | 向量库没有成员 | 向量库里还没有文档 |
| 40002 | `ContextTooSmall` | 否 | 模型的上下文放不下最少的内容 | 这个模型的上下文太短 |
| 40100 | `ApiKeyInvalid` | 否 | 厂商返回 401 或 403 | API Key 无效 |
| 40101 | `ApiKeyMissing` | 否 | App 未找到密钥或调用时传入空白 Key | 请先设置 API Key |
| 40300 | `NotAllowed` | 否 | 操作不允许（例如删除“未分组”、重新生成已完成的一轮、切换提交后取消） | 不能执行这个操作 |
| 40301 | `FilePermissionDenied` | 否 | 没有读取权限，或权限已失效 | 没有访问这个文件的权限 |
| 40302 | `PrivacyNoticeRequired` | 否 | 用户还没确认联网提示 | （显示联网提示） |
| 40303 | `ChatReadOnly` | 否 | 对话所用的向量库已删除 | 向量库已删除，对话只读 |
| 40400 | `NotFound` | 否 | ID 不存在或已被删除 | 内容不存在或已删除 |
| 40401 | `ProviderModelNotFound` | 否 | 厂商返回模型不存在 | 厂商找不到这个模型 |
| 40402 | `ModelNotConfigured` | 否 | App 找不到当前引用或默认模型 | 请先选择模型 |
| 40403 | `ModelNotDownloaded` | 是 | 需要的向量化模型还没下载 | 请先下载向量化模型 |
| 40900 | `NameConflict` | 否 | 分组或向量库重名 | 名称已存在 |
| 40901 | `JobConflict` | 否 | 已有同类任务在进行 | 已有同类任务在进行 |
| 40902 | `ChatBusy` | 是 | 上一轮还在生成 | 上一个回答还在生成 |
| 41000 | `SourceGone` | 否 | App 被终止后，原来选择的文件无法重新打开，需要重新选择 | 请重新选择文件 |
| 41500 | `NotPdf` | 否 | 不是 PDF 文件 | 不是 PDF 文件 |
| 42200 | `PdfCorrupted` | 否 | 损坏的 PDF（含有页面提取失败的 PDF，第一版整份不导入） | 文件已损坏 |
| 42201 | `PdfEncrypted` | 否 | 加密的 PDF | 文件已加密，暂不支持 |
| 42202 | `PdfNoText` | 否 | 没有文字层（扫描版） | 扫描版 PDF，没有可提取的文字 |
| 42300 | `StorageLocked` | 否 | `data_dir` 已被另一个 `Core` 打开 | （程序错误，显示通用错误） |
| 42500 | `JobNotFinished` | 是 | 任务还没结束 | 任务还没完成 |
| 42900 | `RateLimited` | 是 | 厂商返回 429 | 请求太频繁，请稍后再试 |
| 45100 | `ContentRejected` | 否 | 厂商因内容策略拒绝 | 厂商拒绝了这个请求 |
| 49900 | `Cancelled` | 否 | 用户取消或停止（任务已取消、回答已停止并保留已生成的部分） | 已取消 / 已停止 |
| 49901 | `NotProcessed` | 否 | 任务被取消时这个文件还没处理 | 未处理 |

### 2.4 core、系统或外部服务出错（5xxxx）

| 状态码 | 标识 | 可重试 | 含义 | App 文案（建议） |
|---|---|---|---|---|
| 50000 | `Internal` | 否 | core 内部错误 | 出现内部错误 |
| 50001 | `FileUnreadable` | 是 | 读取用户选择的文件失败 | 读取文件失败 |
| 50002 | `EmbeddingFailed` | 是 | 向量化推理出错 | 向量化失败 |
| 50003 | `StorageCorrupted` | 否 | 数据库损坏 | 数据已损坏 |
| 50004 | `ModelChecksumMismatch` | 是 | 下载的模型文件校验不通过，已删除 | 模型文件校验失败，请重新下载 |
| 50200 | `ProviderError` | 否 | 厂商返回的其他错误 | 厂商返回错误 |
| 50201 | `ModelDownloadFailed` | 是 | 模型下载失败 | 模型下载失败 |
| 50300 | `ProviderUnavailable` | 是 | 厂商返回 5xx 或过载 | 厂商服务暂时不可用 |
| 50301 | `NetworkUnavailable` | 是 | 无法连接 | 无法连接网络 |
| 50302 | `SecretUnavailable` | 是 | App 读取系统安全存储时暂不可用（例如设备重启后尚未解锁）。适配器返回值的转换见 api-v0 §13.2 | 安全存储未解锁时提示「请先解锁设备」，其他来源提示「暂时不可用，请稍后重试」 |
| 50303 | `FileNotDownloaded` | 是 | 云端文件（例如 iCloud）未能下载到本机 | 文件还没下载到本机 |
| 50400 | `NetworkTimeout` | 是 | 超时 | 网络超时 |
| 50401 | `NetworkInterrupted` | 是 | 连接中断（包括后台时间用完、App 被终止） | 连接中断 |
| 50700 | `StorageFull` | 是 | 设备空间不足 | 存储空间不足 |
| 50701 | `OutOfMemory` | 是 | 内存不足 | 内存不足 |
| 52600 | `TlsError` | 否 | 证书校验失败 | 无法验证服务器的安全证书 |

## 3. 原接口里的状态与状态码的对应

原 api-v0 里用枚举表示的状态，改为状态码加上必要的数据字段（见提案第 2 节）。

| 原类型 | 原取值 | 状态码 | 附带的数据 |
|---|---|---|---|
| `JobState` | `Queued` / `Running` / `Completed` / `Cancelled` | 10100 / 10200 / 20000 / 49900 | — |
| | `Paused { Background }` / `Paused { Preempted }` | 10300 / 10301 | — |
| | `Failed { error }` | 错误的状态码（4xxxx、5xxxx） | — |
| `EmbeddingState`（文档） | `NotEmbedded` / `Queued` / `Embedded` | 10000 / 10100 / 20000 | — |
| | `Embedding { done_chunks, total_chunks }` | 10200 | `done_chunks`、`total_chunks` |
| | `Failed { error }` | 错误的状态码 | — |
| `LibraryStatus` | `Empty` / `Ready` | 20400 / 20000 | — |
| | `Embedding { done_docs, total_docs }` | 10200 | `done_docs`、`total_docs` |
| | `PartiallyFailed { failed_docs }` | 20600 | `failed_docs` |
| `DownloadState` | `NotDownloaded` / `Downloaded` | 10000 / 20000 | — |
| | `Downloading { done_bytes, total_bytes }` | 10200 | `done_bytes`、`total_bytes` |
| `TurnStatus` | `InProgress` / `Complete` / `Stopped` | 10200 / 20000 / 49900 | — |
| | `Failed { error }` | 错误的状态码 | — |
| `ImportOutcome` | `Imported { doc_id }` | 20000 | `doc_id` |
| | `Skipped { existing_doc_id, existing_name }` | 20800 | `existing_doc_id`、`existing_name` |
| | `Interrupted` / `NotProcessed` | 41000 / 49901 | — |
| | `Failed { error }` | 错误的状态码 | — |
| `ConnectionTestResult` | `ok: true` / `ok: false` + `error` | 20000 / 错误的状态码 | `latency_ms` |
| `BackgroundRunOutcome` | `Finished` / `Stopped` | 20000 / 10300 | — |
| `AdapterError`（App → core） | `NotFound` / `PermissionDenied` / `NotDownloaded` / `Unavailable` / `Io` / `Unexpected` | 40400 / 40301 / 50303 / 50302 / 50001 / 50000 | 仅有 `Failure { code }`。这些是回调输入值，未声明的数字当作 50000。真实版导入将 50302 映射到 50001，后台调度保留 50302（api-v0 §13.2） |
