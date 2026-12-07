# B1 `mk-app-ios`：iOS App（对着 Fake 版 core 开发）

- 仓库：`mk-app-ios`（新建，由用户在 GitHub 创建；建议私有）
- 分支：每个里程碑一个，例如 `feat/b1a-foundation`、`feat/b1b-pages`
- 依赖的接口：core **0.2.0**（数字状态码版本）。`docs/api-v0.md` 全文，重点 §1.4（流）、§1.6（`Status`）、§1.8（向前兼容）、§10.3（前后台）、§13（适配器，iOS 列）、§14（Fake 版和 SwiftPM 结构）；`docs/status-codes.md`；`docs/v1-scope.md` §3、§4、§6.3；`docs/architecture.md` §5.5
- 共同约定：MineKnowledge 的 `AGENTS.md`（全部规则都适用，特别是 §1 归属、§2 协作、§3 不写防御性代码、§3.7 状态码）
- **开工条件**：用户已创建 `mk-app-ios` 仓库；core `0.2.0-rc.1` 已发布（Fake 版）。rc 发布之前可以先搭工程，用本地路径依赖 mk-core `main` 上 `scripts/build-ios-fake.sh` 构建的 XCFramework（architecture.md §7.3），rc 发布后改为按 tag 依赖
- 后续使用方：C1（换成真实版 core 做端到端验证）

## 0. 目标

第一版唯一发布的 App。B1 对着 Fake 版 core 做完全部页面和平台适配器，Fake 版上能走完 v1-scope §4 的全部流程。真实版 core 由 B3f 提供，到 C1 再切换。

拆成两个里程碑：

| 里程碑 | 内容 |
|---|---|
| B1a 基础层（M） | 工程、组合根、5 个平台适配器、流的包装、前后台、状态码文案 |
| B1b 页面（L） | v1-scope §6.3 的全部页面，PDFKit 打开 PDF 并高亮 |

## 1. 开工前要确认的事

1. **签名**：开发用的 Apple 开发者团队 ID 由用户提供，只放在本机的 Xcode 配置里，不提交（或用 `xcconfig` 加 `.gitignore`）。
2. **`data_dir` 的位置和 iCloud 备份**：建议 `data_dir` 用 Application Support 下的一个目录，`cache_dir` 用 Caches 下的目录（api-v0 §2）。默认模型约 0.6 GB，进 iCloud 备份会占用户的空间；但 `data_dir` 里还有不能重建的元数据。提出做法（例如整个 `data_dir` 排除备份，或只排除模型文件——后者要 core 公开模型文件的位置，是接口变更），交给编排者，由用户决定。决定前先不设置排除。

## 1.1 已验证的接入方式（`0.2.0-rc.1`，编排者 2026-12-07 在 Xcode 27.1、iOS 27.1 模拟器上验证）

```swift
// Package.swift（依赖 core 的 Fake 版）
platforms: [.iOS("27.0")],
dependencies: [.package(url: "https://github.com/CHEN010615/mk-core", exact: "0.2.0-rc.1")],
// target 依赖：.product(name: "MKCoreFake", package: "mk-core")
```

- 代码里 `import MKCore`（两个 product 共用同一个 Swift 模块名）。
- `openCore(config:secretStore:backgroundScheduler:sourceResolver:)` 是 async throws；`core.documents()`、`core.libraries()`、`core.jobs()`、`core.groups()`、`core.history()`、`core.chats()`、`core.providers()`、`core.embeddingModels()` 取各服务。
- 适配器的错误：`throw AdapterError.Failure(code: 40400)`；core 的错误：`catch CoreError.Failure(let status)`，`status.code` 和 `status.retryable`。
- `default` 场景下实测：`coreVersion()` 为 `0.2.0`；20 个文档里第一页取 10 个；第一个文档的向量化状态码是 10100（排队中）；两个向量库的状态码分别是 10200（向量化中）和 20000（就绪）；对不存在的文档 ID 抛出 40400，`retryable` 为 false。
- 状态记录不是 Swift 枚举（见 §5），按 `status.code` 判断。

## 2. 结构约定

1. **工程**：Xcode 工程加本地 Swift Package。最少分三层：
   - `MKCoreAdapters`（非 UI）：5 个平台适配器、流的包装、状态码到文案的映射；
   - 页面模块（SwiftUI）：只依赖 core 生成的接口类型和 `MKCoreAdapters` 的包装；
   - App target（组合根）：唯一调用 `openCore`、创建适配器实例并注入的地方。
2. **页面不能接触 core 的实现**（architecture.md §5.5 第 1 条）：页面模块不调用 `openCore`、不创建适配器的具体类型。用一个 CI 检查保证（例如脚本检查页面模块的源码里没有 `openCore(` 和适配器具体类型名），检查失败时 CI 失败。
3. **App target**：B1 只建 **`MineKnowledge Fake`**，依赖 product `MKCoreFake`。真实版 target `MineKnowledge`（依赖 `MKCore`）等 B3f 发布真实版后在 C1 加，现在不建空壳。一个 target 只能依赖一个 product（api-v0 §14.1）。
4. **依赖 core**：`mk-core` 是公开仓库，SwiftPM 按 tag 依赖不需要令牌（toolchain.md §4）。Xcode 27.1，Swift 6.4，最低 iOS 27.0，只做 iPhone 布局。
5. **界面文字集中管理**（v1-scope §6.3 第 4 条）：用 String Catalog，只有中文，页面代码里不写死文字。

## 3. B1a 基础层

### 3.1 平台适配器（api-v0 §13.1、§13.2、§13.3 的 iOS 列）

| 适配器 | 要点 |
|---|---|
| `FileSource` | `UIDocumentPickerViewController`（`asCopy: false`）的安全作用域 URL；第一次 `read` 时 `startAccessingSecurityScopedResource()`，用 `NSFileCoordinator` 读（会触发 iCloud 下载）；`finish()` 时停止访问；**每个来源恰好 `finish()` 一次**（api-v0 §13.2） |
| `FolderSource` | 选择文件夹的安全作用域 URL，`FileManager.enumerator` 递归枚举 PDF；未下载的 iCloud 占位文件（`.名称.pdf.icloud`）按 `名称.pdf` 列出；文件夹最后 `finish()` |
| `SourceResolver` | `persistent_token` 返回 `bookmarkData()` 的 Base64；`resolve_*` 用 `URL(resolvingBookmarkData:bookmarkDataIsStale:)` 还原，失效返回 40301 |
| `SecretStore` | Keychain，`kSecClassGenericPassword`，`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，不同步 iCloud；首次解锁前返回 50302；键名以 `mk.` 开头 |
| `BackgroundScheduler` | 第一版空实现，直接返回成功（v1-scope §3.7） |

- 适配器的错误只返回 `AdapterError::Failure { code }`，`code` 只用 api-v0 §13 列出的 6 个码（40400、40301、50303、50302、50001、50000），**不带任何描述文字**（AGENTS.md §3.7）。
- 适配器是跨语言边界：系统 API 的错误在这里映射一次，不吞掉、不返回空结果。

### 3.2 流的包装（api-v0 §1.4）

- 把 `AnswerStream`、`JobStream`、`ChangeStream` 包装成 `AsyncThrowingStream`，页面只看到 Swift 习惯的 API。
- 包装层终止（例如页面消失）时**只释放流对象，不调用 `cancel()`**：释放不等于取消，core 里的工作照常进行。要停止工作，显式调用 `stop()` 或 `cancel_job()`。
- 同一个流对象不并发调用 `next()`。

### 3.3 前后台（api-v0 §10.3）

- App 启动、`openCore` 之后调用一次 `enter_foreground()`；回到前台时调用 `enter_foreground()`。
- 进入后台时在 `beginBackgroundTask` 里等待 `enter_background()` 返回，再结束后台任务。
- 后台时间到期的回调里调用 `suspend_streams()`（正在生成的回答保存为 50401）。
- 向量化、模型下载、模型切换任务运行期间（状态码 10200）设置 `isIdleTimerDisabled = true`，没有运行中的这类任务时恢复（v1-scope §3.7 第 2 条）。

### 3.4 状态码和文案（`docs/status-codes.md`）

- 一处集中映射：状态码 → 文案。文案取 status-codes.md 的“App 文案（建议）”列，可以改写。
- 不认识的状态码：先按 `code / 100` 用这一类 HTTP 状态的通用文案，再按第一位大类（1 未结束、2 成功、4 需要处理、5 出错）用通用文案（api-v0 §1.8）。
- 是否给“重试”按钮只看 `Status.retryable`，App 不自己查表推断。
- 状态记录里的数据字段（例如导入结果的 `doc_id`）只在对应状态码下读取；字段注释写了“在哪些状态码下必有”，读不到时是 core 违反约定，用 `precondition` 报错，不补默认值（AGENTS.md §3.4）。

### 3.5 B1a 的测试

- 适配器的单元测试：`FileSource` 读完、读取失败、取消时都恰好 `finish()` 一次；`SecretStore` 的增删查和 `list_keys` 只列 `mk.` 开头的键；书签失效返回 40301。
- 流包装：页面释放时没有调用 `cancel()`；`next()` 返回 `None` 后包装正常结束。
- 状态码文案：status-codes.md 第 2 节的每个码都有文案；一个不认识的码（例如 40499、59900）按回退规则得到通用文案。
- 页面不接触实现的 CI 检查（§2 第 2 条）：故意在页面模块里加一行 `openCore(` 时检查失败。

## 4. B1b 页面

v1-scope §6.3 第 1 条的全部页面：文档与分组、导入、向量库、不联网检索、对话、历史记录、设置（三方模型、向量化模型）、PDF 阅读。

| 页面 | 要点 |
|---|---|
| 导入 | 多选文件或选文件夹；目标分组；进度；结果按状态码分成成功（20000）、已存在跳过（20800）、失败（4xxxx/5xxxx，带原因文案）、需要重新选择（41000）、未处理（49901）；可取消 |
| 文档与分组 | 按分组浏览（文档列表分页，api-v0 §1.7）、改名、移动、删除；分组的新建、改名、删除；“未分组”不能删除或改名 |
| 向量库 | 建库（选文档或分组）、增删成员、状态（`LibraryStatus` 的 20400 / 20000 / 10200 进度 / 20600 部分失败）、失败文档和重试、首次下载模型的进度 |
| 不联网检索 | 选库、输入、结果列表（文档名、页码、片段、关键词高亮用 `highlights` 的 UTF-16 范围）；`coverage.semantic_docs < total_docs` 时提示“本次未完整使用语义检索”或“部分文档仍在向量化”（按模型是否已下载区分，api-v0 §6） |
| 对话 | 新建（选库）、首次联网提示（40302 时显示）、流式显示、停止、换模型、改名、引用点击后打开 PDF 定位；向量库已删除时只读（40303） |
| 历史记录 | 对话和检索混排、分页、打开、删除；已删除文档的片段显示“文档已删除”占位 |
| 设置 | 三方模型：内置和自定义厂商、API Key（只存 Keychain）、模型、测试连接（显示 `ConnectionTestResult` 的状态码文案和延迟）、默认模型；向量化模型：目录、下载进度、切换（开始前提示下载量和空间）、取消 |
| PDF 阅读 | PDFKit 渲染；跳到命中页并用 core 返回的 `rects`（PDF 用户空间，api-v0 §6.3）在页面上叠加高亮；**不用 PDFKit 自己提取的文字去匹配**（v1-scope §6.3 第 2 条）；覆盖示例 PDF 里旋转 90 度、裁剪框原点不为 0、跨多行的片段 |

## 5. 容易踩的坑

- `MKCore` 和 `MKCoreFake` 导出相同的 C 符号，一个 target 只能依赖其中一个。
- UniFFI 的 async 方法不可取消（api-v0 §1.2）：取消 Swift `Task` 不会停止 core 里的工作，停止只能显式调用 `stop()`、`cancel()`、`cancel_job()`。
- 字符范围是 UTF-16（api-v0 §6、§7），可以直接用于 `NSRange` / `NSAttributedString`，不要再按 `Character` 换算。
- 状态记录不是 Swift 枚举，不能穷举 `switch`；按状态码判断，`default` 分支走回退文案。
- Swift 6 严格并发：适配器的回调可能在任意线程被 core 调用，适配器实现要满足 `Sendable`。

## 6. 完成标准

| 检查 | B1a | B1b |
|---|---|---|
| 构建 | `xcodebuild` 构建 `MineKnowledge Fake`（iOS 27.0 模拟器）通过，0 个警告 | 同左 |
| 测试 | §3.5 的单元测试全部通过 | 页面的关键交互有 UI 测试或快照测试（导入、建库、检索、对话、PDF 高亮各至少一个） |
| 页面不接触实现 | CI 检查通过，并证明它能发现违规 | 同左 |
| 状态码 | 文案覆盖 status-codes.md 第 2 节全部码 | Fake 的 `errors` 场景下，每个失败状态码在界面上都显示对应文案（附截图） |
| 流程 | — | Fake target 在模拟器上走完 v1-scope §4 的全部流程（导入含重复、加密、扫描版、文件夹 → 建库 → 不联网检索 → 联网多轮问答 → 删除文档后的历史 → 切换向量化模型），每个流程附截图或录屏 |
| CI | GitHub Actions（`xcode-27` runner）在 PR 上构建和测试通过 | 同左 |
| 防御写法 | 按 AGENTS.md §3.6、§3.7 的关键词自查，PR 描述列出保留的每一处和理由 | 同左 |

## 7. 交接

PR 描述写：做了什么、实际运行的命令和结果（没运行的写“未验证”）、依赖的 core 版本（tag）、§1 两项的确认结果、发现的接口问题（缺字段、行为不清楚的地方写成提案输入交给编排者，不在 App 里绕过）。合并前由编排者验收。
