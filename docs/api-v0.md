# MineKnowledge core 接口 v0

- 日期：2026-11-29
- 状态：已冻结（2026-11-29）；修订：2026-12-02 适配器的 `close()` 改名为 `finish()`、`AdapterError` 的 `message` 改名为 `detail`（[提案](proposals/2026-12-02-adapter-rename-for-kotlin.md)）
- 相关文档：[v1-scope.md](v1-scope.md)（功能与规则）、[architecture.md](architecture.md)（架构）

本文定义 `mk-core` 的 v0 接口：§1～§14 是 App 与 core 之间的对外接口（`api` crate，经 UniFFI 生成 Swift 与 Kotlin 绑定），包括平台适配器（§13）和 Fake 版 core（§14）；§15 是 core 内部各 crate 之间的接口（`ports` crate）。冻结后发布只包含 Fake 实现的 `mk-core` 0.1.0（architecture.md §9 第 2 步）。

签名用接近 Rust 的伪代码书写，表达名称、参数、返回值和语义；Rust 侧的拼写在 0.1.0 实现时可以微调，但不改变含义和 App 看到的形状。标注“（设计方的判断）”的条目可以在评审中修改。

## 1. 通用约定

### 1.1 绑定方式

| 项目 | 约定 | Swift | Kotlin |
|---|---|---|---|
| 服务 | UniFFI 对象（`uniffi::Object`） | `class` | `class` |
| 数据 | UniFFI 记录（`uniffi::Record`），不可变 | `struct` | `data class` |
| 枚举 | UniFFI 枚举，可以带字段 | `enum` | `sealed class` / `enum class` |
| 错误 | `CoreError` 枚举（§1.6） | `throws`，`catch CoreError.failure(let info)` | 抛出 `CoreException.Failure` |
| 平台适配器 | UniFFI 外部实现 trait（`with_foreign`），由 App 实现 | `protocol` | `interface` |
| 整数 | 一律用有符号整数：计数、页码、偏移用 `i32`，字节数、时间、ID 序号用 `i64` | `Int32` / `Int64` | `Int` / `Long` |

不使用无符号整数：Kotlin 的 `UInt`、`ULong` 和 Compose、标准库配合很差。

### 1.2 同步与异步

- 除下表列出的方法外，所有方法都是异步方法（Swift `async throws`，Kotlin `suspend`）。可以在主线程调用，耗时工作在 core 内部执行。
- 同步方法只做内存操作，立即返回：

| 同步方法 | 位置 |
|---|---|
| `core_version()` | §2 |
| `Core` 上取各服务的方法 | §2 |
| `watch_changes()`、`watch_job()` | §1.5、§10 |
| 各流对象的 `cancel()` | §1.4 |
| `JobService::suspend_streams()` | §10 |

- **异步方法不可取消。** UniFFI 不保证把 Swift Task 或 Kotlin 协程的取消传到 Rust，两端行为也不一致。所以约定：取消 Swift Task 或 Kotlin 协程不会停止 core 里的工作；要停止工作，只能调用流对象的 `cancel()`、`ChatService::stop()` 或 `JobService::cancel_job()`。
- 实现约定：导出的异步方法都转交给 core 自己的 tokio 运行时执行，线程数受 `DeviceProfile.max_threads` 控制。

### 1.3 标识与时间

- 所有 ID 都是不透明字符串，App 不解析、不拼接，只用来比较和回传。类型名只为了可读：`DocId`、`GroupId`、`LibraryId`、`ChatId`、`TurnId`、`SearchId`、`JobId`、`ProviderId`、`ChatModelId`、`EmbeddingModelId`。
- 时间是 Unix 毫秒（`i64`）。
- 页码从 0 开始，App 显示时加 1。
- **文本范围一律按 UTF-16 码元计数**，与 Swift 的 `NSString` / `NSAttributedString` 和 Kotlin 的 `String` 一致，由 core 负责换算。

### 1.4 长任务与流

| 类型 | 用于 | 机制 |
|---|---|---|
| 任务（Job） | 导入、向量化、模型下载、模型切换 | 方法立即返回 `JobId`；进度通过 `JobService` 观察（§10）。任务在 core 里持久化，App 离开页面、甚至被系统终止后都可以继续 |
| 流（Stream） | 一轮联网回答（`AnswerStream`）、任务进度（`JobStream`）、数据变化通知（`ChangeStream`） | 流对象提供 `async fn next() -> Option<事件>` 和 `fn cancel()` |

所有流对象遵守同一套规则：

1. **单个消费者**：同一个流对象不能并发调用 `next()`；需要多处观察时，各自再取一个流。
2. `next()` 返回 `None` 表示流已结束，之后再调用也返回 `None`。
3. `cancel()` 之后，`next()` 先返回已经排队的事件和一个表示结束的事件（各流分别说明），然后返回 `None`。
4. **释放流对象不等于取消**：释放只是不再接收事件，core 里的工作照常进行。例如用户离开对话页，回答继续生成，回来后可以重新接上（§7.2）。

各 App 的非 UI 模块把流对象包装成 `AsyncThrowingStream`（Swift）或 `Flow`（Kotlin）。包装层在终止时（`onTermination` / `awaitClose`）只释放流对象，不调用 `cancel()`；需要停止工作时由页面显式调用停止方法。

### 1.5 数据变化通知

列表页面不轮询，而是订阅变化后重新查询：

```
Core
  fn watch_changes() -> ChangeStream          // 可以多处订阅，每次调用返回一个新的流

enum DataChange {
  Documents,                 // 文档的增删改、向量化状态变化
  Groups,
  Libraries,                 // 向量库的增删改、成员、状态变化
  History,                   // 对话和检索记录的增删改
  Providers,                 // 三方模型配置变化
  EmbeddingModels,           // 下载状态、当前模型变化
  Jobs,                      // 任务的新增和状态变化（进度变化不发，进度看 watch_job）
}
```

- 通知只说明“哪一类数据变了”，App 收到后重新调用对应的查询方法（设计方的判断）。
- 同一类变化在 100 毫秒内合并为一次通知。
- `ChangeStream` 的 `cancel()` 后直接结束，没有结束事件。

### 1.6 错误

```
record ErrorInfo {
  code: ErrorCode,       // §12 的错误码，App 按它决定文案
  retryable: bool,       // 原样重试是否可能成功
  detail: String,        // 只用于日志的脱敏说明，不显示给用户，不含 API Key、文档正文、用户问题
}

enum CoreError {         // 所有方法抛出的错误
  Failure { info: ErrorInfo },
}
```

- 方法出错时抛出 `CoreError::Failure`。
- 事件和记录里需要携带错误时（任务失败、回答失败、测试连接失败），使用普通记录 `ErrorInfo`，不使用 `CoreError`。
- 只有一个变体是有意的：App 只需要一种捕获方式，按 `info.code` 区分。

### 1.7 分页

UniFFI 不支持泛型，每种分页结果单独定义，结构相同：

```
record PageRequest { cursor: Option<String>, limit: i32 }   // cursor 为空表示第一页；limit 取 1～200
record XxxPage { items: Vec<Xxx>, next_cursor: Option<String> }   // next_cursor 为空表示没有下一页
```

只有文档列表和历史列表分页，其余列表规模很小，一次返回全部。

### 1.8 向前兼容

- 小版本可以给枚举（事件、错误码、状态）增加新值。App 处理这些枚举时必须有默认分支，遇到不认识的值时：事件忽略，错误码显示通用错误文案，状态显示为“未知”。
- 小版本可以给记录增加字段。
- 删除或改变已有方法、字段、枚举值的含义，属于大版本变更（architecture.md §7.2）。

### 1.9 命名

导出的类型名避开 Swift、SwiftUI、Kotlin 标准库和 Compose 里的常用名称，例如用 `DocGroup` 而不是 `Group`（SwiftUI），用 `CharRange` 而不是 `TextRange`（Compose）；带字段的枚举变体名不与独立的记录类型同名，避免 Kotlin 的 `sealed class` 嵌套类遮住顶层类型。

## 2. 初始化

```
fn core_version() -> String                   // core 的语义版本号，例如 "0.1.0"

async fn open_core(
  config: CoreConfig,
  secret_store: SecretStore,
  background_scheduler: BackgroundScheduler,
  source_resolver: SourceResolver,
) -> Result<Core>

Core
  // 各服务；Core 存活期间返回同一个实例
  fn documents() -> DocumentService
  fn groups() -> GroupService
  fn libraries() -> VectorLibraryService
  fn search() -> SearchService
  fn chats() -> ChatService
  fn history() -> HistoryService
  fn providers() -> ProviderService
  fn embedding_models() -> EmbeddingModelService
  fn jobs() -> JobService
  fn watch_changes() -> ChangeStream

record CoreConfig {
  data_dir: String,              // App 私有目录的绝对路径；core 在里面存放 PDF 副本、数据库、模型文件
  cache_dir: String,             // 可被系统清理的缓存目录（下载中的临时文件等）
  device: DeviceProfile,
  fake: Option<FakeOptions>,     // 只在 Fake 版 core 中生效（§14）；真实版忽略
}

record DeviceProfile {
  max_threads: i32,              // 手机默认 4（architecture.md §4.4）
  memory_budget_mb: i32,         // 检索与向量化可用的内存预算
  embed_batch_size: i32,
}
```

- 用顶层函数而不是静态方法或异步构造器：UniFFI 对后两者的支持随版本变化，顶层函数在所有版本都可用。适配器作为独立参数传入，不放进记录。
- 一个进程里只打开一个 `Core`。同一个 `data_dir` 不能被两个 `Core` 同时打开，第二个返回 `StorageLocked`。
- `open_core` 会打开数据库、执行必要的数据迁移，并恢复上次未完成的任务。恢复的任务处于 `Paused { Background }` 状态，直到 App 调用 `jobs().enter_foreground()`。
- `data_dir` 和 `cache_dir` 是 App 自己的私有目录，由组合根传入，不属于 architecture.md §5.2 所说的“用户选择的文件路径”。

| 平台 | `data_dir` | `cache_dir` |
|---|---|---|
| iOS | `Application Support/MineKnowledge`，设置“排除 iCloud 备份” | `Caches/MineKnowledge` |
| Android | `Context.filesDir/mineknowledge`，在备份规则中排除（§13.3） | `Context.cacheDir/mineknowledge` |

## 3. DocumentService

### 3.1 数据

```
record Document {
  id: DocId,
  name: String,                     // 显示名称，默认取文件名去掉 .pdf
  group_id: GroupId,
  page_count: i32,
  file_size: i64,                   // 字节
  imported_at: i64,
  embedding: EmbeddingState,
  library_count: i32,               // 属于几个向量库
}

enum EmbeddingState {
  NotEmbedded,                      // 没有当前模型的向量（从未进过向量库，或切换模型后尚未重算）
  Queued,
  Embedding { done_chunks: i32, total_chunks: i32 },
  Embedded,                         // 已有当前模型的向量
  Failed { error: ErrorInfo },
}

record DocumentQuery {
  group_id: Option<GroupId>,        // 为空表示全部分组
  name_contains: Option<String>,
  sort: DocumentSort,
}
enum DocumentSort { ImportedAtDesc, ImportedAtAsc, NameAsc, NameDesc }

record DocumentPage { items: Vec<Document>, next_cursor: Option<String> }
```

### 3.2 方法

```
DocumentService
  async fn import_files(files: Vec<FileSource>, group_id: GroupId) -> Result<JobId>
  async fn import_folder(folder: FolderSource, group_id: GroupId) -> Result<JobId>
  async fn list_documents(query: DocumentQuery, page: PageRequest) -> Result<DocumentPage>
  async fn get_document(id: DocId) -> Result<Document>
  async fn rename_document(id: DocId, name: String) -> Result<Document>
  async fn move_documents(ids: Vec<DocId>, group_id: GroupId) -> Result<()>
  async fn delete_documents(ids: Vec<DocId>) -> Result<()>
  async fn pdf_file_path(id: DocId) -> Result<String>
```

| 方法 | 规则 |
|---|---|
| `import_files` / `import_folder` | 立即返回导入任务的 ID；进度和每个文件的结果通过 `JobService` 观察，任务结束后可以取到汇总（`JobResult::Import`）。规则见 v1-scope.md §3.1.1 |
| `rename_document` | 名称去掉首尾空白后不能为空，长度上限 200 个字符；文档之间可以重名（设计方的判断） |
| `delete_documents` | 规则见 v1-scope.md §3.1.2 第 4 条。正在向量化的文档先从任务里移除 |
| `pdf_file_path` | 返回 PDF 副本在 `data_dir` 里的绝对路径，App 只能读取，不能修改、移动或删除 |

**PDF 副本用文件路径交给 UI**（设计方的判断）：PDFKit 的 `PDFDocument(url:)` 和 Android 的 `PdfRenderer`（需要 `ParcelFileDescriptor`）都直接读文件、按需加载页面；改成传字节的话，大文件要整个读进内存，Android 还得先写临时文件。路径位于 App 自己的私有目录，不涉及平台类型泄漏。

**导入的过程**：

1. **复制阶段**：按顺序逐个读取用户选择的文件，边复制到 `data_dir` 的暂存区边计算 SHA-256；内容重复的文件丢弃副本，记为“跳过”。
2. **提取阶段**：对复制完成的文件提取文本、分块、写入词法索引。复制阶段全部完成后才开始提取（设计方的判断），让依赖用户文件访问权限的时间尽量短。
3. **被终止后恢复**：导入开始时，core 向每个 `FileSource` 取一个持久令牌（`persistent_token()`，§13.1）并保存。App 被系统终止后，下次启动时 core 用 `SourceResolver` 按令牌重新打开还没复制的文件，从中断处继续（v1-scope.md §3.1.1 第 9 条）。取不到令牌、或者令牌已失效的文件，在导入结果里记为 `Interrupted`，提示用户重新选择。
4. 复制完成后，core 通过 `SourceResolver.release(token)` 通知 App 释放持久权限。

## 4. GroupService

```
record DocGroup {
  id: GroupId,
  name: String,
  document_count: i32,
  is_default: bool,                // “未分组”
}

GroupService
  async fn list_groups() -> Result<Vec<DocGroup>>          // “未分组”排第一，其余按名称排序
  async fn create_group(name: String) -> Result<DocGroup>
  async fn rename_group(id: GroupId, name: String) -> Result<DocGroup>
  async fn delete_group(id: GroupId) -> Result<()>         // 其中的文档移到“未分组”
```

- 分组名称不能重复，重复时返回 `NameConflict`（设计方的判断）。
- “未分组”不能改名或删除，否则返回 `NotAllowed`。“未分组”的显示文字由 App 决定，core 只标记 `is_default`。

## 5. VectorLibraryService

### 5.1 数据

```
record LibrarySummary {
  id: LibraryId,
  name: String,
  member_count: i32,
  status: LibraryStatus,
  created_at: i64,
  updated_at: i64,
}

enum LibraryStatus {
  Empty,                                          // 没有成员
  Ready,                                          // 所有成员都已有当前模型的向量
  Embedding { done_docs: i32, total_docs: i32 },  // 有成员在排队、下载模型或正在向量化
  PartiallyFailed { failed_docs: i32 },           // 没有进行中的工作，但有成员向量化失败
}

record LibraryMember {
  doc_id: DocId,
  name: String,
  embedding: EmbeddingState,
}

record LibraryDetail {
  summary: LibrarySummary,
  members: Vec<LibraryMember>,                    // 按名称排序
}

enum MemberSelection {
  Document { id: DocId },
  Group { id: GroupId },                          // 按调用那一刻分组里的文档展开
}

record MembershipChange {
  library: LibrarySummary,
  download_job: Option<JobId>,                    // 当前模型还没下载时，先下载模型的任务
  embed_job: Option<JobId>,                       // 有成员需要向量化时的任务
}
```

### 5.2 方法

```
VectorLibraryService
  async fn list_libraries() -> Result<Vec<LibrarySummary>>      // 按更新时间倒序
  async fn get_library(id: LibraryId) -> Result<LibraryDetail>
  async fn create_library(name: String, selection: Vec<MemberSelection>) -> Result<MembershipChange>
  async fn add_members(id: LibraryId, selection: Vec<MemberSelection>) -> Result<MembershipChange>
  async fn remove_members(id: LibraryId, doc_ids: Vec<DocId>) -> Result<LibrarySummary>
  async fn rename_library(id: LibraryId, name: String) -> Result<LibrarySummary>
  async fn delete_library(id: LibraryId) -> Result<()>
  async fn retry_failed(id: LibraryId) -> Result<MembershipChange>
```

| 方法 | 规则 |
|---|---|
| `create_library` | `selection` 展开、去重后不能为空，否则返回 `InvalidArgument`。成员里没有当前模型向量的文档进入向量化任务；当前模型还没下载时，先创建下载任务（v1-scope.md §3.2 第 4、5 条） |
| `add_members` | 已经是成员的文档忽略 |
| `remove_members` / `delete_library` | 只改成员表，不删除向量（v1-scope.md §3.2 第 9 条）。向量化任务里只属于这个库的文档移出任务 |
| `retry_failed` | 把向量化失败的成员重新加入任务；下载失败时重新创建下载任务；没有失败的成员时两个任务 ID 都为空。用 `cancel_job` 取消向量化任务后，尚未完成的成员记为失败（错误码 `Cancelled`），也可以用 `retry_failed` 重新开始（2026-12-07 补充） |

- 向量库名称不能重复，重复时返回 `NameConflict`（设计方的判断）。
- 建库前，App 可以用 `embedding_models().current_model()` 查看模型是否已下载，没下载时先提示下载量（§9）。

## 6. SearchService

### 6.1 数据

```
record PdfRect { x: f32, y: f32, width: f32, height: f32 }

record Location {
  page: i32,
  rects: Vec<PdfRect>,             // 未旋转的 PDF 用户空间，原点为 MediaBox 原点，单位为点，y 向上
  crop_box: PdfRect,               // 同一坐标系下的裁剪框
  rotation: i32,                   // 页面 /Rotate，顺时针：0、90、180、270
  display_rects: Vec<PdfRect>,     // 已应用裁剪框和旋转、原点在左上角、按页面显示尺寸归一化到 0～1
}

record CharRange { start: i32, end: i32 }   // 在 snippet 里的范围，按 UTF-16 码元计数，左闭右开

enum MatchKind { Lexical, Semantic, Both }

record Hit {
  doc_id: DocId,
  doc_name: String,                // 文档的当前名称
  snippet: String,                 // 片段文本
  highlights: Vec<CharRange>,      // 关键词命中的位置；只有语义命中时为空
  location: Location,
  score: f32,                      // 融合后的分数，只用于排序和调试，不显示给用户
  matched_by: MatchKind,
}

record SearchCoverage {
  total_docs: i32,                 // 向量库成员数
  semantic_docs: i32,              // 其中已有当前模型向量、参与了语义检索的文档数
}

record SearchResult {
  search_id: SearchId,             // 这次检索已保存为历史记录
  query: String,
  hits: Vec<Hit>,
  coverage: SearchCoverage,        // semantic_docs < total_docs 时，App 提示“部分文档仍在向量化”
}
```

### 6.2 方法

```
SearchService
  async fn search(library_id: LibraryId, query: String, limit: i32) -> Result<SearchResult>
```

- 关键词检索和本地语义检索合并排序，只在向量库成员中查找，不联网（v1-scope.md §3.3）。
- `limit` 取 1～100，App 通常传 20。
- 由用户提交触发，不随输入实时检索：每次成功的调用都会写入一条历史记录（设计方的判断），包括零命中和只做了关键词检索的情况；返回错误或被取消的调用不写历史（2026-12-07 补充）。
- 查询超过当前模型的最大 token 数时只做关键词检索，`coverage.semantic_docs` 为 0（用户 2026-12-07 确认）。
- 融合：关键词和语义两路各取 `max(50, limit)` 个候选，用 RRF 融合（`k = 60`，名次从 1 起，两路等权），取前 `limit` 个；同一个分块同时出现在两路候选里时 `match_kind` 为 `Both`（用户 2026-12-07 确认）。
- 当前模型还没下载时只做关键词检索，`coverage.semantic_docs` 为 0。
- 向量库为空时返回 `LibraryEmpty`。
- **首次语义检索可能要几秒**：App 启动后第一次语义检索需要把向量化模型加载进内存（默认模型约 0.6 GB）。App 可以在进入检索或对话页面时调用 `embedding_models().preload()` 提前加载；界面不能按毫秒级响应设计首次检索。

### 6.3 坐标与高亮

- **分块不跨页**（设计方的判断）：分块在页面边界处断开，所以每个片段只在一页上，`Location` 只有一个 `page`。代价是跨页的句子会被切成两块，对检索质量的影响很小。这条已同步到 architecture.md §6 的分块规则（§16）。
- `rects` 由 core 按行合并：同一行的字符合并成一个矩形，一个片段通常只有几个矩形。
- **`rects` 用字符的完整字形框（loose box）合并**（设计方的判断）：取框用 pdfium 的 `FPDFText_GetLooseCharBox`，不用只包住墨迹的紧框（`FPDFText_GetCharBox`）。紧框有两个问题：行末的“，”“。”等标点，墨迹偏在字的左下角，合并出的矩形只到标点墨迹的右边缘，漏掉标点的一部分；同一行里各字符的框高度也不一致，高亮参差不齐。验收方法：用 PDFKit 在 `rects` 范围内取文字，去掉空白后应等于片段原文。这只影响 `rects` 的取值，不改变导出的类型和字段。Fake 的示例 PDF 夹具和真实的 `pdf` crate 都按这条规则取框。
- `rects` 与 pdfium 的字符框、PDFKit 的页面坐标是同一个坐标系，iOS 可以直接使用。
- `display_rects` 已经处理了裁剪框和旋转，乘以渲染出的位图尺寸就是像素位置，Android 直接使用。

| 平台 | 高亮的做法 |
|---|---|
| iOS | 用 `rects` 创建 highlight 类型的 `PDFAnnotation`，添加到对应的 `PDFPage`；用 `PDFView.go(to:on:)` 滚动到第一个矩形 |
| Android | `PdfRenderer` 渲染出的位图已应用裁剪框和旋转；`display_rects` 的每个值乘以位图宽高，得到要叠加的半透明矩形 |

## 7. ChatService

### 7.1 数据

```
record ModelRef { provider_id: ProviderId, model_id: ChatModelId }

record ChatSummary {
  id: ChatId,
  title: String,
  library_id: Option<LibraryId>,   // 向量库已删除时为空
  library_name: String,            // 向量库的当前名称；删除后保留最后的名称
  model: ModelRef,                 // 下一轮使用的模型
  read_only: bool,                 // 向量库已删除时为 true
  turn_count: i32,
  created_at: i64,
  updated_at: i64,
}

record Citation {
  index: i32,                      // 回答文本里的 [n]
  source: Option<Hit>,             // 来源片段的快照；来源文档已删除时为空（显示“文档已删除”）
}

record CitationSpan {
  range: CharRange,                // [n] 标记在 answer 里的位置（UTF-16）
  index: i32,
}

enum TurnStatus {
  InProgress,                      // 正在生成
  Complete,
  Stopped,                         // 用户停止，已生成的部分保留
  Failed { error: ErrorInfo },
}

record Turn {
  id: TurnId,
  question: String,
  answer: String,                  // 已规范化的回答文本，引用标记统一为 [n]
  citations: Vec<Citation>,
  citation_spans: Vec<CitationSpan>,
  model: ModelRef,
  status: TurnStatus,
  created_at: i64,
}

record ChatDetail {
  summary: ChatSummary,
  turns: Vec<Turn>,                // 按时间顺序
}
```

### 7.2 方法

```
ChatService
  async fn create_chat(library_id: LibraryId, model: Option<ModelRef>) -> Result<ChatSummary>   // 为空时用默认模型
  async fn get_chat(id: ChatId) -> Result<ChatDetail>
  async fn ask(id: ChatId, question: String) -> Result<AnswerStream>
  async fn retry_last(id: ChatId) -> Result<AnswerStream>
  async fn watch_active_turn(id: ChatId) -> Result<Option<AnswerStream>>   // 重新接上正在生成的回答
  async fn stop(id: ChatId) -> Result<()>                                   // 停止正在生成的回答
  async fn switch_model(id: ChatId, model: ModelRef) -> Result<ChatSummary>
  async fn rename_chat(id: ChatId, title: String) -> Result<ChatSummary>

AnswerStream
  async fn next() -> Option<AnswerEvent>
  fn cancel()                       // 等同于 stop：停止生成

enum AnswerEvent {
  Started { turn_id: TurnId, question: String },
  Retrieved { hit_count: i32, coverage: SearchCoverage },
  HistoryTrimmed { dropped_turns: i32 },      // 超出预算，丢弃了最早的几轮（v1-scope.md §3.4.3）
  Delta { text: String },                     // 已规范化的增量文本
  CitationAdded { citation: Citation },       // 回答里第一次出现 [n] 时发出
  Finished { turn: Turn },                    // 这一轮已保存，状态为 Complete、Stopped 或 Failed
}
```

| 规则 | 说明 |
|---|---|
| 首次提示 | 用户还没确认联网提示时，`ask` 返回 `PrivacyNoticeRequired`；App 显示提示，用户确认后调用 `providers().acknowledge_privacy_notice()` 再重试（v1-scope.md §3.4.1 第 3 条） |
| 流的结束 | 每个 `AnswerStream` 都以一个 `Finished` 事件结束，然后返回 `None`。失败也通过 `Finished`（状态为 `Failed`）告知，`next()` 本身不抛错 |
| 停止 | `stop` 或 `cancel()` 之后，流先返回已排队的事件，再返回 `Finished`（状态为 `Stopped`） |
| 离开页面 | 释放 `AnswerStream` 不会停止生成（§1.4）。回到对话页时调用 `watch_active_turn`：有正在生成的一轮时，返回的新流先发 `Started` 和一个包含已生成全部文本的 `Delta`，再继续推送；没有时返回 `None` |
| 引用标记 | core 在系统提示里给片段编号，要求模型用 `[n]` 引用。core 识别 `[n]`、`[n, m]`、`[n][m]`、`【n】` 这几种写法，统一规范化成逐个的 `[n]` 后再输出；`citation_spans` 给出每个标记的位置，App 不需要自己解析。编号不存在的标记保留为普通文字，不出现在 `citation_spans` 里 |
| 只读对话 | `read_only` 为 true 时，`ask`、`retry_last`、`switch_model` 返回 `ChatReadOnly` |
| 同时只能有一轮 | 上一轮还在生成时调用 `ask` 或 `retry_last`，返回 `ChatBusy` |
| 重新生成 | `retry_last` 只能用于状态为 `Stopped` 或 `Failed` 的最后一轮：删除这一轮，用同一个问题生成新的一轮（新的 `TurnId`）。最后一轮是 `Complete` 时返回 `NotAllowed` |
| 对话标题 | 创建时为空字符串，第一轮提问后自动设为问题的前 30 个字符（设计方的判断） |
| 边生成边保存 | 生成过程中，core 定期把已生成的文本写入数据库，状态为 `InProgress`。App 被终止后，下次打开时这些轮次改为 `Failed { NetworkInterrupted }`，已生成的部分保留 |
| 离开前台 | 见 §10 的前后台规则 |

## 8. HistoryService

```
record SearchSummary {
  id: SearchId,
  query: String,
  library_name: String,            // 快照
  hit_count: i32,
  created_at: i64,
}

enum HistoryItem {
  Chat { chat: ChatSummary },          // 联网
  Search { search: SearchSummary },    // 不联网
}

record HistoryPage { items: Vec<HistoryItem>, next_cursor: Option<String> }

record SearchRecord {
  summary: SearchSummary,
  hits: Vec<Option<Hit>>,          // 保存时的命中片段；来源文档已删除的位置为空
}

HistoryService
  async fn list_history(page: PageRequest) -> Result<HistoryPage>   // 按最近使用时间倒序
  async fn get_search(id: SearchId) -> Result<SearchRecord>
  async fn delete_chat(id: ChatId) -> Result<()>                    // 正在生成时先停止
  async fn delete_search(id: SearchId) -> Result<()>
```

- 打开对话用 `chats().get_chat`。
- 历史里的片段是保存时的快照（v1-scope.md §3.5 第 4 条），`Hit.doc_name` 返回文档的当前名称。删除文档时，core 清除所有来自它的快照，对应位置返回空。

## 9. EmbeddingModelService

```
record EmbeddingModelInfo {
  id: EmbeddingModelId,
  name: String,
  dimensions: i32,
  download_size: i64,              // 字节
  languages: Vec<String>,          // BCP 47 语言标签，例如 ["zh", "en"]
  is_default: bool,
  is_current: bool,
  download: DownloadState,
}

enum DownloadState {
  NotDownloaded,
  Downloading { done_bytes: i64, total_bytes: i64 },
  Downloaded,
}

record SwitchEstimate {
  download_bytes: i64,             // 新模型还需下载的字节数
  extra_storage_bytes: i64,        // 切换期间额外占用的空间：新模型文件 + 新向量
  docs_to_embed: i32,              // 需要重新向量化的文档数
}

EmbeddingModelService
  async fn list_models() -> Result<Vec<EmbeddingModelInfo>>
  async fn current_model() -> Result<EmbeddingModelInfo>
  async fn download_current() -> Result<Option<JobId>>            // 已下载时返回空
  async fn preload() -> Result<()>                                // 把当前模型加载进内存；未下载时直接返回
  async fn estimate_switch(id: EmbeddingModelId) -> Result<SwitchEstimate>
  async fn switch_model(id: EmbeddingModelId) -> Result<JobId>    // 规则见 architecture.md §6.4
```

- 第一版的目录：Qwen3-Embedding-0.6B（默认）、multilingual-e5-small（architecture.md §6.4）。
- `switch_model` 的目标就是当前模型时返回 `InvalidArgument`；已有切换任务在进行时返回 `JobConflict`；剩余空间不够 `extra_storage_bytes` 时返回 `StorageFull`。
- 新模型还没下载时，`switch_model` 先创建下载任务，切换任务排在它后面；两个任务都会出现在 `list_jobs` 里。
- 取消切换用 `jobs().cancel_job`。切换已经提交（当前模型已换成新模型）、正在清理旧向量和旧模型文件时，取消返回 `NotAllowed`（2026-12-07 补充）。

## 10. JobService

### 10.1 数据

```
enum JobKind {
  Import { group_id: GroupId },
  Embed,                                   // 一个任务可能服务多个向量库
  DownloadModel { model_id: EmbeddingModelId },
  SwitchModel { to: EmbeddingModelId },
}

enum JobState {
  Queued,
  Running,
  Paused { reason: PauseReason },
  Completed,
  Failed { error: ErrorInfo },
  Cancelled,
}
enum PauseReason {
  Background,                              // App 不在前台
  Preempted,                               // 切换模型让位给向量化任务
}

record JobProgress {
  done: i64,
  total: i64,
  unit: ProgressUnit,
  eta_seconds: Option<i32>,                // 估计不出来时为空
}
enum ProgressUnit { Files, Chunks, Bytes }

record JobInfo {
  id: JobId,
  kind: JobKind,
  state: JobState,
  progress: JobProgress,
  created_at: i64,
  finished_at: Option<i64>,
}

enum ImportOutcome {
  Imported { doc_id: DocId },
  Skipped { existing_doc_id: DocId, existing_name: String },
  Failed { error: ErrorInfo },
  Interrupted,                              // 被终止后无法重新打开，需要重新选择（§3.2）
  NotProcessed,                             // 任务被取消时还没处理
}
record ImportItem {
  relative_path: String,                    // 选文件时为文件名；选文件夹时为相对于该文件夹的路径
  outcome: ImportOutcome,
}

enum JobResult {
  Import { items: Vec<ImportItem> },
  Embed { failed_docs: Vec<DocId> },
  DownloadModel,
  SwitchModel,
}

enum JobEvent {
  StateChanged { state: JobState },
  ProgressChanged { progress: JobProgress },
  ImportItemDone { item: ImportItem },      // 导入任务每处理完一个文件发一次
}
```

### 10.2 方法

```
JobService
  async fn list_jobs() -> Result<Vec<JobInfo>>        // 未结束的任务，加上结束后还没被 dismiss 的任务
  async fn get_job(id: JobId) -> Result<JobInfo>
  fn watch_job(id: JobId) -> JobStream
  async fn job_result(id: JobId) -> Result<JobResult> // 任务结束（含失败、取消）后才能取，否则返回 JobNotFinished
  async fn cancel_job(id: JobId) -> Result<()>
  async fn dismiss_job(id: JobId) -> Result<()>       // 用户看过结果后调用，之后不再出现在 list_jobs

  async fn enter_background() -> Result<()>           // App 进入后台时调用
  async fn enter_foreground() -> Result<()>           // App 回到前台时调用
  fn suspend_streams()                                // 系统给的后台时间即将用完时调用

  // 以后的后台执行（Android WorkManager、iOS 持续后台任务）使用；第一版的 iOS 不调用
  async fn run_in_background(work: BackgroundWork) -> Result<BackgroundRunOutcome>
  fn stop_background_run()

enum BackgroundRunOutcome { Finished, Stopped }

JobStream
  async fn next() -> Option<JobEvent>                 // 先发一次当前状态和进度；任务结束后发最终状态，然后返回 None
  fn cancel()                                         // 只停止观察，不取消任务；取消任务用 cancel_job。之后 next() 先返回已经排队的事件，再返回 None（§1.4 第 3 条，没有单独的结束事件）
```

### 10.3 规则

| 规则 | 说明 |
|---|---|
| 两条队列 | 导入任务一条队列；向量化、下载模型、切换模型一条队列。两条队列同时运行（v1-scope.md §3.2 第 10 条） |
| 向量化队列的顺序 | 下载模型排在依赖它的任务前面。`Embed` 优先于 `SwitchModel`：切换模型进行中出现新的向量化需求时，切换任务在当前批次结束后让出，状态为 `Paused { Preempted }`，`Embed` 用当前模型完成后切换任务继续，并把这些文档也用新模型重算（v1-scope.md §3.2 第 10 条） |
| 下载失败 | 依赖它的任务以 `Failed { ModelDownloadFailed }` 结束；用户通过 `retry_failed` 或 `download_current` 重试 |
| 合并 | 已有排队中的 `Embed` 任务时，新的向量化需求并入这个任务，返回同一个 `JobId`（设计方的判断） |
| 进入后台 | `enter_background()` 让所有运行中的任务停止提交新的工作（iOS 后台禁止提交 Metal 命令），等正在进行的批次结束、进度写入数据库后才返回。App 应在系统的短时后台执行（iOS `beginBackgroundTask`）中等待它返回。进入后台之后出现的推理错误按暂停处理，不记为失败 |
| 回到前台 | `enter_foreground()` 让暂停的任务继续。`open_core` 之后，App 启动完成时也要调用一次 |
| 后台中的回答 | 进入后台后，正在生成的回答继续，直到系统给的后台时间用完。App 在 `beginBackgroundTask` 的到期回调里调用 `suspend_streams()`：core 立即停止所有生成，把已生成的部分以 `Failed { NetworkInterrupted }` 保存后返回。core 不自己计时 |
| 保持屏幕常亮 | 有 `Embed`、`DownloadModel`、`SwitchModel` 任务处于 `Running` 时，App 保持屏幕常亮（iOS `isIdleTimerDisabled`，Android `FLAG_KEEP_SCREEN_ON`），没有时恢复 |
| 进度频率 | `ProgressChanged` 最多每 250 毫秒发一次 |
| 结束的任务 | 结束后保留到 App 调用 `dismiss_job`，最长保留 30 天，便于用户之后查看导入结果（设计方的判断） |

## 11. ProviderService

### 11.1 数据

```
enum ApiFormat { OpenAi, Anthropic }

record ChatModel {
  id: ChatModelId,
  name: String,                     // 发给厂商的模型名，例如 "gpt-4o"
  context_window: i32,              // token
  max_output: i32,                  // token
  is_builtin: bool,                 // 内置厂商预置的模型不能删除，但可以修改上下文长度
  fits_rag: bool,                   // 上下文是否放得下系统提示、检索片段和预留的回答长度（v1-scope.md §3.4.3 第 4 条）
}

enum ProviderKind { Builtin { vendor: String }, Custom }

record Provider {
  id: ProviderId,
  kind: ProviderKind,
  name: String,
  api_format: ApiFormat,
  base_url: String,
  has_api_key: bool,                // 只返回是否已设置；任何接口都不返回 API Key 本身
  models: Vec<ChatModel>,
}

record CustomProviderInput {
  name: String,
  api_format: ApiFormat,
  base_url: String,
}

record ChatModelInput {
  name: String,
  context_window: Option<i32>,      // 为空时用保守的默认值 8192
  max_output: Option<i32>,          // 为空时用 2048
}

record ConnectionTest {
  api_format: ApiFormat,
  base_url: String,
  api_key: Option<String>,          // 为空时使用 provider_id 对应的已保存 Key
  provider_id: Option<ProviderId>,
  model_name: String,
}

record ConnectionTestResult {
  ok: bool,
  error: Option<ErrorInfo>,         // ok 为 false 时的原因
  latency_ms: Option<i32>,
}
```

### 11.2 方法

```
ProviderService
  async fn list_providers() -> Result<Vec<Provider>>        // 总是列出全部内置厂商（含未设置 Key 的），自定义的按创建时间排在后面
  async fn create_custom_provider(input: CustomProviderInput) -> Result<Provider>
  async fn update_custom_provider(id: ProviderId, input: CustomProviderInput) -> Result<Provider>
  async fn delete_custom_provider(id: ProviderId) -> Result<()>
  async fn set_api_key(id: ProviderId, key: String) -> Result<()>
  async fn clear_api_key(id: ProviderId) -> Result<()>
  async fn add_model(id: ProviderId, input: ChatModelInput) -> Result<ChatModel>
  async fn update_model(id: ProviderId, model_id: ChatModelId, input: ChatModelInput) -> Result<ChatModel>
  async fn remove_model(id: ProviderId, model_id: ChatModelId) -> Result<()>
  async fn test_connection(test: ConnectionTest) -> Result<ConnectionTestResult>
  async fn default_model() -> Result<Option<ModelRef>>
  async fn set_default_model(model: ModelRef) -> Result<()>
  async fn privacy_notice_acknowledged() -> Result<bool>
  async fn acknowledge_privacy_notice() -> Result<()>
```

| 规则 | 说明 |
|---|---|
| 测试连接 | 不需要先保存：用页面上正在编辑的地址、格式、Key 和模型名发一个极短的请求，超时 15 秒（v1-scope.md §3.6.1 第 4 条）。连接本身的失败放在 `ConnectionTestResult.error` 里，只有参数不合法时才抛出 `CoreError` |
| API Key | `set_api_key` 经 `SecretStore` 适配器写入系统安全存储；core 的数据库和日志里都不出现 API Key |
| 请求地址 | 必须是 `https://`；为方便调试本机或局域网的服务，`http://` 只允许 `localhost`、`127.0.0.1` 和私有网段地址（设计方的判断） |
| OpenAI 格式 | 调用 `{base_url}/chat/completions`，流式（SSE）；`base_url` 例如 `https://api.openai.com/v1`。DeepSeek 等兼容厂商归入这一格式 |
| Anthropic 格式 | 调用 `{base_url}/v1/messages`，流式（SSE） |
| 删除 | 删除厂商或模型时，正在使用它的对话保留；下次提问前需要 `switch_model`，否则返回 `ModelNotConfigured`。默认模型被删除时变为空 |
| 内置厂商名单 | 由 core 内置，随 core 版本更新；具体名单和预置模型在实现时确定（v1-scope.md §8） |

## 12. 错误码

| 分类 | 错误码 | 可重试 | 含义 |
|---|---|---|---|
| 通用 | `Internal` | 否 | core 内部错误 |
| | `Cancelled` | 否 | 被取消 |
| | `NotFound` | 否 | ID 不存在或已被删除 |
| | `InvalidArgument` | 否 | 参数不合法（空名称、空清单、超出范围等） |
| | `NameConflict` | 否 | 分组或向量库重名 |
| | `NotAllowed` | 否 | 操作不允许（例如删除“未分组”、重新生成已完成的一轮） |
| | `StorageFull` | 是 | 设备空间不足 |
| | `StorageLocked` | 否 | `data_dir` 已被另一个 `Core` 打开 |
| | `StorageCorrupted` | 否 | 数据库损坏 |
| | `SecretUnavailable` | 是 | 系统安全存储暂时不可用（例如设备重启后尚未解锁） |
| 导入 | `FileUnreadable` | 是 | 读取用户选择的文件失败 |
| | `FilePermissionDenied` | 否 | 没有读取权限，或权限已失效 |
| | `FileNotDownloaded` | 是 | 云端文件（例如 iCloud）未能下载到本机 |
| | `NotPdf` | 否 | 不是 PDF 文件 |
| | `PdfEncrypted` | 否 | 加密的 PDF |
| | `PdfCorrupted` | 否 | 损坏的 PDF |
| | `PdfNoText` | 否 | 没有文字层（扫描版） |
| 向量化 | `ModelNotDownloaded` | 是 | 需要的向量化模型还没下载 |
| | `ModelDownloadFailed` | 是 | 下载失败 |
| | `ModelChecksumMismatch` | 是 | 下载的文件校验不通过，已删除 |
| | `EmbeddingFailed` | 是 | 推理出错 |
| | `OutOfMemory` | 是 | 内存不足 |
| 任务 | `JobConflict` | 否 | 已有同类任务在进行 |
| | `JobNotFinished` | 是 | 任务还没结束 |
| 检索与对话 | `LibraryEmpty` | 否 | 向量库没有成员 |
| | `ChatReadOnly` | 否 | 对话所用的向量库已删除 |
| | `ChatBusy` | 是 | 上一轮还在生成 |
| | `PrivacyNoticeRequired` | 否 | 用户还没确认联网提示 |
| | `ModelNotConfigured` | 否 | 对话或默认模型不存在 |
| | `ContextTooSmall` | 否 | 模型的上下文放不下最少的内容 |
| 三方模型 | `ApiKeyMissing` | 否 | 没有设置 API Key |
| | `ApiKeyInvalid` | 否 | 厂商返回 401 或 403 |
| | `RateLimited` | 是 | 厂商返回 429 |
| | `ProviderModelNotFound` | 否 | 厂商返回模型不存在 |
| | `ContentRejected` | 否 | 厂商因内容策略拒绝 |
| | `ProviderUnavailable` | 是 | 厂商返回 5xx |
| | `ProviderError` | 否 | 厂商返回的其他错误 |
| 网络 | `NetworkUnavailable` | 是 | 无法连接 |
| | `NetworkTimeout` | 是 | 超时 |
| | `NetworkInterrupted` | 是 | 连接中断（包括后台时间用完、App 被终止） |
| | `TlsError` | 否 | 证书校验失败 |

## 13. 平台适配器

由 App 实现，UniFFI 生成 Swift `protocol` 和 Kotlin `interface`。

### 13.1 定义

```
enum AdapterError {                                     // 适配器方法的错误
  NotFound,
  PermissionDenied,
  NotDownloaded,                                        // 云端文件未下载到本机
  Unavailable,                                          // 暂时不可用（例如安全存储未解锁）
  Io { detail: String },                                // 只用于日志，不透传到 ErrorInfo.detail
  Unexpected { detail: String },
}
// Rust 侧为 AdapterError 实现 From<UnexpectedUniFFICallbackError>：App 抛出未声明的错误时转成 Unexpected，不会导致崩溃

trait FileSource {
  fn name() -> String                                   // 文件名，含扩展名
  fn size() -> Option<i64>                              // 拿不到时为空（例如部分云盘的 content provider）
  fn read(max_len: i32) -> Result<Vec<u8>, AdapterError>   // 顺序读取；返回空数组表示读完
  fn persistent_token() -> Option<String>               // 供 App 被终止后重新打开（§3.2）；做不到时为空
  fn finish()                                           // core 不再读这个来源（§13.2 第 4 条）；不叫 close：Kotlin 绑定里会和 AutoCloseable.close() 冲突
}

trait FolderSource {
  fn name() -> String
  fn list_entries() -> Result<Vec<FolderEntry>, AdapterError>   // 文件夹（含子文件夹）里的 PDF
  fn open_file(relative_path: String) -> Result<FileSource, AdapterError>   // 不叫 open：UniFFI 0.33 生成的 Swift 的 C 头文件会把关键字 open 带上反引号，导致编译失败
  fn persistent_token() -> Option<String>
  fn finish()
}
record FolderEntry { relative_path: String, size: Option<i64> }

trait SourceResolver {                                  // 按持久令牌重新打开文件或文件夹
  fn resolve_file(token: String) -> Result<FileSource, AdapterError>
  fn resolve_folder(token: String) -> Result<FolderSource, AdapterError>
  fn release(token: String)                             // core 不再需要这个令牌，App 释放持久权限
}

trait SecretStore {
  fn get(key: String) -> Result<Option<String>, AdapterError>
  fn set(key: String, value: String) -> Result<(), AdapterError>
  fn delete(key: String) -> Result<(), AdapterError>
  fn list_keys() -> Result<Vec<String>, AdapterError>   // 只列出 core 写入的键，用于清理孤立条目
}

trait BackgroundScheduler {
  fn request_run(work: BackgroundWork) -> Result<(), AdapterError>   // 请求系统在后台执行；系统允许时 App 调用 run_in_background
  fn cancel(work: BackgroundWork) -> Result<(), AdapterError>
}
enum BackgroundWork { Import, Embed }
```

### 13.2 调用约定

1. core 只在自己的阻塞线程池里调用适配器，不在 App 的主线程上调用，也不阻塞 core 的异步线程。
2. **同一个适配器对象不会被并发调用；不同对象之间可能并发。** Swift 实现标注为 `@unchecked Sendable`，Kotlin 实现不需要额外同步，只要不同对象之间不共享可变状态。
3. **访问权限在第一次读取时获取**：`FolderSource.open_file` 和 `list_entries` 只返回描述，不打开文件描述符，也不申请访问权限；`FileSource` 在第一次 `read` 时才打开。
4. **每个 `FileSource` 恰好调用一次 `finish()`**，包括读取失败和任务取消的情况；`FolderSource` 在它打开的所有 `FileSource` 都 `finish()` 之后才 `finish()`。
5. `SecretStore` 的键都以 `mk.` 开头，例如 `mk.provider.<provider_id>`。`open_core` 时 core 用 `list_keys` 找出数据库里已经没有对应厂商的键并删除。

### 13.3 各平台的实现

| 适配器 | iOS | Android |
|---|---|---|
| `FileSource` | `UIDocumentPickerViewController`（`asCopy: false`）返回的安全作用域 URL。第一次 `read` 时调用 `startAccessingSecurityScopedResource()`，并用 `NSFileCoordinator` 协调读取，这会触发 iCloud 文件的下载；下载失败返回 `NotDownloaded`。`finish()` 时停止访问 | `ACTION_OPEN_DOCUMENT` 返回的 content URI。第一次 `read` 时用 `ContentResolver.openInputStream` 打开，顺序读取（部分 provider 返回的是管道，不能定位，所以只用顺序读）；`size()` 取 `OpenableColumns.SIZE`，可能为空 |
| `FolderSource` | 选择文件夹得到安全作用域 URL，用 `FileManager.enumerator` 递归枚举，未下载的 iCloud 占位文件（`.名称.pdf.icloud`）按 `名称.pdf` 列出；子文件的访问依赖文件夹的安全作用域，所以文件夹最后 `finish()` | `ACTION_OPEN_DOCUMENT_TREE` 返回的树 URI，用 `DocumentsContract.buildChildDocumentsUriUsingTree` 递归查询，按扩展名或 MIME 类型 `application/pdf` 筛选 |
| 持久令牌 | `persistent_token` 返回 URL 的 `bookmarkData()`（Base64）；`resolve_*` 用 `URL(resolvingBookmarkData:bookmarkDataIsStale:)` 还原，失效时返回 `PermissionDenied` | 调用 `takePersistableUriPermission` 后返回 URI 字符串；`release` 时调用 `releasePersistableUriPermission`，避免占满系统对持久授权数量的上限。选文件夹时只持久化树 URI |
| `SecretStore` | Keychain，`kSecClassGenericPassword`，可访问性 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，不同步到 iCloud；设备重启后首次解锁前返回 `Unavailable` | Android Keystore 生成的 AES-GCM 密钥加密后存入 App 私有存储；密文文件和 `data_dir` 都在备份规则（`dataExtractionRules`）中排除，因为 Keystore 的密钥不会随备份恢复；解密失败时当作没有这个键 |
| `BackgroundScheduler` | 第一版空实现，直接返回成功（v1-scope.md §3.7）；以后用 `BGContinuedProcessingTask`，任务开始时调用 `run_in_background`，到期时调用 `stop_background_run` | 以后用 WorkManager：`Worker.doWork` 里调用 `run_in_background`，`onStopped` 时调用 `stop_background_run`；第一版只有占位实现 |

iOS 卸载 App 后 Keychain 条目仍会保留；重装后由第 5 条的清理逻辑删除孤立的键。

## 14. Fake 版 core

### 14.1 构建与切换

- 用 `fake` 构建特性构建，接口与真实版完全相同，不包含 pdfium 和 llama.cpp（architecture.md §5.5）。
- 真实版和 Fake 版**在构建期切换**，不能在运行时切换：两个产物导出相同的符号，不能同时链接进一个 App。
  - iOS：`mk-core` 的 `Package.swift` 提供两个 product（`MKCore`、`MKCoreFake`），模块名相同；`mk-app-ios` 用两个 App target 分别依赖它们，例如 `MineKnowledge` 和 `MineKnowledge Fake`。做法已在最小工程里验证（Xcode 27.1、Swift 6.4、iOS 27.0 模拟器）：
    - 两个 product **共用同一个 Swift target `MKCore`**（放生成的 Swift 绑定），所以模块名天然相同；SwiftPM 不允许同一个包里有两个同名 target，也不允许用 `moduleAliases` 让两个模块在使用方都叫 `MKCore`，这两条路都走不通；
    - 真实版和 Fake 版的原生实现各是一个二进制 target（两个静态 XCFramework，归档文件名不同、导出相同的 C 符号），分别放进各自的 product；
    - C 头文件和 modulemap 放在一个公共的声明模块（`systemLibrary` target）里，两个 XCFramework **都不带头文件**，否则 Xcode 把同名的 `module.modulemap` 复制到同一个输出目录，报 `Multiple commands produce`；
    - 一个 App target 只依赖其中一个 product，保证只链接一个实现。
  - Android：用两个 Gradle product flavor，分别依赖 `com.mineknowledge:core` 和 `com.mineknowledge:core-fake`。

### 14.2 行为

```
record FakeOptions {
  scenario: String,              // 场景名，见 14.3
  speed: f32,                    // 进度推进速度倍数，1.0 为默认节奏，测试时可以调大
  persist: bool,                 // 为 true 时状态写入 data_dir，重启后保留，用于测试任务恢复
}
```

- **有状态**：Fake 是一个完整的内存实现。增删改之后，查询结果和 `watch_changes` 通知都会相应变化，行为与真实版一致；只是 PDF 提取、向量化和问答用夹具代替。
- **导入**：真的调用 `FileSource` 的 `read` 和 `finish`，按真实规则计算 SHA-256 去重；复制后不解析 PDF，页数固定为 10，分块文本来自夹具。`pdf_file_path` 返回复制的原文件，所以用户自己的 PDF 也能打开，但检索结果的高亮位置只对夹具自带的示例 PDF 有意义。
- **向量化、下载、切换**：按 `speed` 推进进度，遵守两条队列和抢占规则；支持暂停、继续、取消。
- **检索与问答**：按夹具返回命中片段；问答逐字输出夹具里的回答和引用，不发起任何网络请求。
- **首次语义检索延迟**：默认模拟 2 秒的模型加载，便于界面处理这种情况。

### 14.3 场景

0.1.0 至少提供以下场景，随产物一起发布场景说明（每个场景里有哪些数据）：

| 场景 | 内容 |
|---|---|
| `default` | 3 个分组、20 个文档、2 个向量库（其中 1 个正在向量化）、5 条历史记录、2 个已配置的厂商 |
| `empty` | 首次安装：没有文档、没有厂商、模型未下载 |
| `errors` | 每个错误码都有一个触发方式，在场景说明中列出 |
| `large` | 2000 个文档、20 个向量库、500 条历史记录，用于测试分页和列表性能 |

**示例 PDF**：夹具附带几份示例 PDF 及其片段坐标，覆盖普通页面、旋转 90 度的页面、裁剪框原点不为 0 的页面，以及跨多行的片段。

### 14.4 契约测试

同一批夹具也在真实版 core 上校验（architecture.md §5.5 第 4 条），真实版的结果必须与夹具描述的事件序列一致；问答类用例对接整合仓库的模拟厂商服务。

## 15. 内部接口（ports）

`domain` 只依赖这些 trait；每个 trait 都有 Fake 实现和一致性测试套件（architecture.md §4.2）。内部接口不导出给 App。

```rust
// 共用类型
struct DocId(String);
struct ChunkId(String);            // 由文档内容哈希、chunker_version、字符偏移决定（architecture.md §6.3）
struct DocSet(..);                 // 文档 ID 集合，检索范围
struct CancelToken(..);            // 取消令牌，各实现在页、批次、分块之间检查

trait ByteSource: Send + Sync {    // data_dir 里 PDF 副本的随机读取
    fn size(&self) -> Result<u64>;
    fn read_at(&self, offset: u64, buf: &mut [u8]) -> Result<usize>;
}

trait PdfExtractor: Send + Sync {
    fn open(&self, source: Arc<dyn ByteSource>) -> Result<Box<dyn PdfDocument>>;
    fn extractor_version(&self) -> u32;
}
trait PdfDocument: Send {
    fn page_count(&self) -> u32;
    fn page_geometry(&self, page: u32) -> Result<PageGeometry>;   // MediaBox、CropBox、旋转
    fn extract_page(&self, page: u32, cancel: &CancelToken) -> Result<PageText>;
}
struct PageText { text: String, chars: Vec<CharBox> }             // 每个字符的偏移和完整字形框（loose box，用户空间，§6.3）
// pdfium 自动生成的字符（没有对应字形）：生成的空格保留；生成的 CRLF 和单独的 CR 统一为一个 LF。
// 它们照常占一个字符偏移，loose_box 是全零矩形，domain 合并高亮框时跳过。改这条规则要提升 extractor_version。
// 需要用户密码返回 PdfEncrypted；pdfium 打不开的其他情况一律返回 PdfCorrupted；read_at 的 I/O 错误原样返回 Io。
// 不是 PDF 的文件：domain 在 open 之前检查开头的 %PDF- 标记并返回 NotPdf，pdf 不做这个检查。
// 没有文字层由 domain 按“全部页面的文字去掉空白后都为空”判定（pdfium 会给扫描页生成空白字符）

trait Embedder: Send + Sync {
    fn profile(&self) -> EmbeddingProfile;          // 模型标识、SHA-256、维度、最大 token 数、前缀、池化、量化、预处理版本
    // 调用方只传正文原文；embed 先对正文做预处理（preprocessing_version 1：NFC，再去首尾空白，对所有模型相同），
    // 再给 embed_documents 加 document_prefix、给 embed_query 加 query_prefix；count_tokens 对预处理后的正文计数。
    // 预处理后正文为空返回 InvalidArgument。
    // 正文超过 profile.max_tokens 返回 InvalidArgument，不截断。
    fn embed_documents(&self, texts: &[&str], cancel: &CancelToken) -> Result<Vec<Vector>>;
    fn embed_query(&self, text: &str, cancel: &CancelToken) -> Result<Vector>;
    fn count_tokens(&self, text: &str) -> usize;    // 只数正文，不含前缀和特殊 token
}
// EmbeddingProfile.max_tokens：正文 token 数的上限，文档和查询共用；
// 已扣除较长的前缀、特殊 token 和余量，由 embed 在真实模型上验证
// EmbeddingProfile.preprocessing_version：embed 对正文做的预处理的版本，不同版本生成的向量不可比；
// index 按 profile 的全部字段区分向量，所以它自然参与区分
trait EmbedderFactory: Send + Sync {
    // descriptor.profile.preprocessing_version 不是 embed 支持的版本时返回 InvalidArgument
    fn load(&self, descriptor: &ModelDescriptor, model_file: &Path) -> Result<Arc<dyn Embedder>>;
}

trait IndexStore: Send + Sync {
    // 原子地替换文档的全部分块和词法索引，并删除它在所有 profile 下的向量；chunks 为空返回 InvalidArgument
    fn put_chunks(&self, doc: &DocId, chunks: &[Chunk]) -> Result<()>;
    fn document_chunks(&self, doc: &DocId) -> Result<Vec<Chunk>>;        // 按写入顺序；文档不存在返回 InvalidArgument
    // 原子地替换文档在该 profile 下的全部向量，按分块的写入顺序一一对应；数量不等于分块数或维度不符返回 InvalidArgument，
    // 失败时保留原来的向量；用同样的参数重复调用结果相同
    fn put_vectors(&self, doc: &DocId, profile: &EmbeddingProfile, vectors: &[Vector]) -> Result<()>;
    fn vector_profiles(&self, doc: &DocId) -> Result<Vec<EmbeddingProfile>>;   // 只列出向量完整的 profile；切换期间一个文档可能有新旧两份
    fn delete_vectors(&self, profile: &EmbeddingProfile) -> Result<()>;        // 切换完成或取消时清理
    fn delete_document(&self, doc: &DocId) -> Result<()>;
    fn search_vector(&self, profile: &EmbeddingProfile, v: &Vector, k: usize, docs: &DocSet, cancel: &CancelToken) -> Result<Vec<IndexHit>>;
    fn search_lexical(&self, q: &str, k: usize, docs: &DocSet, cancel: &CancelToken) -> Result<Vec<IndexHit>>;  // 规则见下文
    fn get_chunks(&self, ids: &[ChunkId]) -> Result<Vec<Chunk>>;         // 跳过不存在的 ID
    fn format_version(&self) -> u32;                // 包括词法归一化和切词规则
}
struct IndexHit {
    chunk: Chunk, score: f32, kind: HitKind,       // 分数越高越靠前，只在同一次调用内可比
    matches: Vec<Range<usize>>,                     // 关键词在 chunk.text 原文中的命中范围，Unicode 标量，升序不重叠；向量命中时为空
}

trait ChatClient: Send + Sync {    // 三方大模型调用，OpenAI 与 Anthropic 两种格式
    // 连接失败、TLS 错误、HTTP 非 2xx 在 stream() 返回；收到响应头之后的错误由 next() 返回
    fn stream(&self, endpoint: &Endpoint, request: ChatRequest, cancel: &CancelToken)
        -> Result<Box<dyn ChatEventStream>>;
}
enum ChatEvent { Delta { text: String }, Finished }   // 正常结束都是 Finished，不区分厂商的结束原因
// 取消后 next() 在 100 ms 内返回 Cancelled 并关闭连接，即使厂商一个字节都没发。
// Endpoint.timeout 是连接超时和两次收到数据之间的最长间隔，不是整次请求的总时长。

trait Downloader: Send + Sync {    // 模型下载，由 llm 实现
    // dest 已有 offset 字节时用 Range 续传；服务器返回 200 时清空 dest 从头写。
    // progress(已写入的总字节数, 总字节数或 None)。取消时保留已写入的部分。
    // HTTP 非 2xx 返回 ModelDownloadFailed；写文件失败返回 StorageFull 或 Io；网络错误同 ChatClient。
    // 地址顺序、SHA-256 校验、任务进度由 domain 负责。
    fn download(&self, url: &str, dest: &Path, progress: &mut dyn FnMut(u64, Option<u64>), cancel: &CancelToken) -> Result<()>;
}
```

`search_lexical` 的规则：

| 项目 | 规则 |
|---|---|
| 输入 | `q` 是用户输入的原文，`index` 负责转义，任何输入都不能引起语法错误 |
| 归一化 | NFKC，然后转小写；分块文本按同样规则建索引 |
| 切词 | 按空白、标点和符号断开；汉字、假名、谚文（按 Unicode Script Extensions 判断）连续出现时算同一个“汉字串”，和其他文字之间断开；组合附加符号跟随前一个字符 |
| 其他字母和数字（拉丁、西里尔等） | 整词匹配，不做词干还原 |
| 汉字串 | 长度 ≥ 3 时拆成相互重叠的三字子串；长度为 1 或 2 时整串按连续子串匹配 |
| 召回和排序 | 命中任意一个词即召回；命中的词越多分数越高 |
| 没有可检索的词 | 返回空列表，不是错误 |
| `matches` | 换算回原文的位置（归一化可能改变长度）；重叠或相邻的范围合并 |

与 architecture.md §4.3 的草案相比，本节做了以下调整：前三处是冻结时设计方的判断，第 4 条来自 [ports 缺口提案](proposals/2026-12-02-ports-gaps.md)（2026-12-02 批准），第 5 条来自 B3a 的实现评审（用户 2026-12-06 确认），第 6 条来自 [预处理版本提案](proposals/2026-12-07-embedding-preprocessing-version.md)（2026-12-07 批准）。

1. `IndexStore` 的向量操作带上 `EmbeddingProfile`，支持模型切换期间新旧两份向量并存（architecture.md §6.4 第 4 条）。
2. 新增 `EmbedderFactory`：按模型描述加载 `Embedder`，切换期间可以同时存在两个实例。
3. 新增 `ChatClient`，并相应新增 `llm` crate 实现它：两种 API 格式的请求组装、SSE 解析和错误映射是一块边界清楚、容易单独测试的逻辑，和 `pdf`、`embed`、`index` 一样只通过 `ports` 被 `domain` 调用；`domain` 的对话测试可以用 Fake 的 `ChatClient`，不需要启动 HTTP 服务。
4. 缺口提案：`IndexStore` 增加 `document_chunks`，`IndexHit` 增加 `matches` 并定义关键词检索规则；删除 `ChatEvent::Usage`；写明 `ChatClient`、`Embedder`、`put_chunks` 的语义和 `NotPdf` 的分工；词法规则并入 `format_version`；新增 `Downloader` 和 `PortError::ModelDownloadFailed`。都是内部接口，不影响绑定和版本号。
5. 写明 pdfium 自动生成字符的处理规则（见 `PageText` 的注释）。只改 `ports` 的注释，不影响绑定和版本号。
6. `EmbeddingProfile` 增加 `preprocessing_version`；写明 `embed` 的正文预处理、`EmbedderFactory::load` 的版本校验，以及 `put_vectors` 的原子替换和 `vector_profiles` 只列完整集的语义。都是内部接口，不影响绑定和版本号。

导入时用户文件的顺序读取不经过 `ByteSource`：`api` 把 `FileSource` 的顺序读取直接交给 `domain` 的复制流程，复制完成后才用 `ByteSource` 随机读取 `data_dir` 里的副本。

## 16. 已同步到其他文档的修改

以下修改已于冻结时同步：

| 文档 | 修改 |
|---|---|
| architecture.md §4.1、§4.2 | crate 表增加 `llm`（实现 `ChatClient`，依赖 `ports`）；依赖检查同步 |
| architecture.md §4.3 | 换成指向本文 §15 |
| architecture.md §5.3 | 换成指向本文 §2～§13 |
| architecture.md §6 分块 | 增加“分块不跨页”（本文 §6.3） |
| architecture.md §5.5 | Fake 版的切换方式改为构建期切换（本文 §14.1） |
| architecture.md §5.1、§5.2、§6.4 | 任务与流的区分、显式取消、PDF 副本以文件路径交给 UI；模型服务名改为 `EmbeddingModelService` |
| architecture.md §14 | 删去“v0 接口冻结评审” |
| v1-scope.md §6.2 | crate 表增加 `llm`；服务表指向本文，`ModelService` 改为 `EmbeddingModelService` |
| architecture.md §6.1 | 词法归一化规则并入索引格式（`format_version`），来自 ports 缺口提案（2026-12-02） |
