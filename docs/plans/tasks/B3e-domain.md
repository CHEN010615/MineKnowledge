# B3e `domain`：业务编排

- 仓库：`mk-core`
- 分支：每个里程碑一个，例如 `feat/b3e-m1-import`、`feat/b3e-m2-search`、`feat/b3e-m3-chat`
- 依赖的接口：api-v0 §1～§12（对外的行为）、§15（`ports`，以合并后的 `crates/ports` 为准）；[ports 缺口提案](../../proposals/2026-12-02-ports-gaps.md)；规则见 v1-scope.md §3、§4，architecture.md §5、§6
- 共同约定：[README.md](README.md)，特别是“B3 真实 core 的共同约定”
- **开工条件**：见 README；§1 的方案经用户拍板后，才实现依赖它们的部分
- 不依赖 B3a～B3d：`domain` 只看得到 `ports`，测试只用 `ports` 的 Fake，可以和它们同时开工
- 后续使用方：`api` 组合根（B3f）

## 0. 目标

`crates/domain` 实现 api-v0 描述的全部业务行为：导入、分组和文档、向量库和向量化、模型目录和下载切换、检索、厂商配置、对话、历史、任务、数据变化通知。它只依赖 `ports`，测试全部用 `ports` 的 Fake 和自己写的平台适配器替身，不需要 pdfium、llama.cpp 和网络。

工作量很大，分三个里程碑，每个里程碑一个 PR，按顺序合并（§3）。

## 1. 开工前要提出方案、由用户拍板的事

v1-scope.md §8 把下面几项留给实现。先写一份方案交给编排者（放在 PR 草稿或单独的文档里），用户拍板后再实现相应部分，不要先按自己的猜测写进代码：

| 事项 | 要给出的内容 | 用在哪个里程碑 |
|---|---|---|
| 分块参数 | **已确认（用户 2026-12-06）**：每块最多 480 个 Unicode 标量。重叠上限 48，尾块目标 64。按下方统一长度预算验证每个实际输出，包括重叠和短尾合并。句界按中英文句末标点和闭引号判定 | M1 |
| 检索参数 | 每路（关键词、向量）取多少候选，RRF 的常数 `k`（通常是 60），`MatchKind::Both` 的判定 | M2 |
| 查询超长 | 查询（或对话里“当前问题 + 上一轮问题”）的 token 数超过 `max_tokens` 时怎么办。可选：只做关键词检索；截取查询的前一部分做向量检索；返回 `InvalidArgument`。注意 `Embedder` 本身不截断（缺口提案第 5 条） | M2 |
| 对话参数 | 系统提示的全文（中英文）、每轮检索的片段数、为回答预留的长度、字符数估算 token 的系数（v1-scope.md §3.4.3）、手动添加的模型的默认上下文长度 | M3 |
| 内置厂商 | 名单、每家的 API 格式、`base_url`、预置模型及其上下文长度和最大输出长度（v1-scope.md §3.6.1） | M3 |
| 引用格式 | 系统提示要求模型怎么写引用，以及规范化时接受哪些写法（例如 `[1]`、`【1】`、`[1, 2]`、`[1][2]`），全部统一成 `[n]` | M3 |

**M1 长度预算。** 每段正文的原始标量数最多 480，并且每个原始标量的 NFKD 展开标量数之和最多 499。计数固定使用 `unicode-normalization 0.1.26`。正文、字符区间和字形框仍来自原始页文本。单独的空白标记最多再增加一个标量。阶段 1 的 E5 候选模型不启用 byte fallback，在固定的 llama.cpp `b12925` 上，正文 token 数受规范化后的标量数约束。已检查候选模型的完整规范化规则，展开计数覆盖 224,711 条规则。它的前缀和特殊 token 也在 512 的上下文预算内。Qwen3 候选模型按 UTF-8 字节划分，480 个标量最多 1,920 字节，低于候选窗口。B5 的最终模型须复验规范化规则、配置及边界推理，再在模型目录中启用。这条规则不把 tokenizer 带入导入流程。

## 2. 结构约定

1. **`domain` 有自己的类型**：`domain` 看不到 `api` 的 UniFFI 类型，所以定义自己的服务、记录和错误类型，行为与 api-v0 一一对应。`api`（B3f）负责类型转换。
   - 错误：`domain` 的错误类型携带 api-v0 §12 的错误码，`PortError` 在 `domain` 里映射一次（`Io` 在导入复制阶段对应 `FileUnreadable`，等等）。
   - **字符范围用 Unicode 标量计数**。转换成 api-v0 要求的 UTF-16 是 B3f 的事。
2. **平台适配器**：`domain` 定义自己需要的 trait（读取用户文件、文件夹、持久令牌、安全存储、后台调度），形状对应 api-v0 §13.1，由 B3f 用 App 传入的适配器实现。调用约定按 api-v0 §13.2，特别是每个文件来源恰好 `finish()` 一次。
3. **模型目录由构造参数传入**：`domain` 接收一组目录项（模型描述 + 下载大小、语言、是否默认），不内置具体模型。真实目录由 B3f 写；`domain` 的测试用自己的假目录。
4. **元数据库**：单独的 SQLite 文件（architecture.md §6“元数据”）。`index` 也用 SQLite，两者必须用同一个 `rusqlite` 版本，用 workspace 里固定的版本（README“开工条件”第 2 条）。第一版只有一个数据库版本，不写迁移。
5. **异步**：服务方法是 `async`；调用 `ports`（同步、可能很慢）时放进阻塞线程池。线程数来自 `DeviceProfile`。
6. **取消**：每个任务、检索、对话轮次都有自己的 `CancelToken`，一路传到 `ports`（architecture.md §5.2）。

## 3. 里程碑

### M1 导入、分组和文档、任务框架

1. 元数据库、标识生成、数据变化通知（api-v0 §1.5）、分页（§1.7）。
2. `GroupService`、`DocumentService`（api-v0 §3、§4）。
3. **任务框架**（api-v0 §10）：持久化、两条队列、进度频率、暂停和继续、`enter_background` / `enter_foreground` / `suspend_streams`、`open_core` 时恢复的任务处于 `Paused { Background }`、结束任务的保留和 `dismiss_job`。M1 只有导入任务用它，但框架按两条队列一次做完。
4. **导入**（api-v0 §3.2“导入的过程”，v1-scope.md §3.1.1、§4.1）：
   1. 复制阶段：顺序读取，边复制到暂存区边算 SHA-256；按哈希去重，重复的记为“跳过”；保存持久令牌，复制完成后 `release`。
   2. 复制完成后检查文件开头的 `%PDF-` 标记，不是就记为 `NotPdf` 并删除副本（缺口提案第 8 条）。
   3. 提取阶段：`domain` 自己实现 `ByteSource`（读 `data_dir` 里的副本），交给 `PdfExtractor`；每一页的 `PageGeometry` 存进元数据库（检索结果的 `Location` 要用）；所有页的文字都为空时记为 `PdfNoText` 并删除副本。
   4. 单页提取失败的处理，architecture.md §6 写的是“单页失败不影响其他页”，但 api-v0 没有说这一页怎么呈现给用户。做到这里时停下来问编排者。
   5. 分块 → `put_chunks`。
   6. App 被终止后从中断处继续；令牌取不到或失效的文件记为 `Interrupted`。
5. **分块**（§1 的分块参数拍板后实现）：
   - 按字符数和句子边界切分，不跨页，不依赖任何模型的分词器（architecture.md §6）；
   - `chunker_version` 为 1，和 `extractor_version` 一起记在每个文档上（architecture.md §6.3 第 5 条）；
   - `ChunkId::from_document(内容 SHA-256, chunker_version, 字符偏移)`。字符偏移必须是**文档级**的：前面各页文本的 Unicode 标量数之和，加上页内的起点。只用页内偏移，不同页的分块会得到相同的 ID；
   - `line_rects`：把同一行字符的 `loose_box` 合并成一个矩形（api-v0 §6.3）；pdfium 生成的字符按 B3a 确认的规则跳过；
   - 分块结果对同一份输入逐字节确定，写测试锁定。
6. **删除文档**（v1-scope.md §3.1.2 第 4 条）：从任务里移除、`IndexStore::delete_document`、删除 PDF 副本；M3 之后还要清除历史快照，只留占位。

### M2 向量库、模型、检索

1. `VectorLibraryService`（api-v0 §5）：成员表、状态、`retry_failed`。
2. **向量化任务**：以文档为单位、可恢复；用 `IndexStore::document_chunks` 取分块文本（缺口提案第 1 条），按批调用 `embed_documents`，写入 `put_vectors`；多个需求并入同一个排队中的任务（api-v0 §10.3“合并”）。
3. **`EmbeddingModelService`**（api-v0 §9）：
   - 下载：用 `Downloader`（缺口提案第 9 条），按地址顺序尝试，断点续传，下载完校验 SHA-256，不通过就删除文件、返回 `ModelChecksumMismatch`；
   - 切换（architecture.md §6.4，api-v0 §10.3）：新旧向量并存、`Embed` 抢占 `SwitchModel`、取消时只删新向量、完成后删除旧向量和旧模型文件；
   - `preload` 和首次检索时按需加载模型。
4. **检索**（api-v0 §6，v1-scope.md §3.3）：
   - 关键词检索覆盖全部成员；当前模型已下载时，向量检索只覆盖已有当前模型向量的成员，`coverage` 如实反映；
   - RRF 融合，参数按 §1 拍板的值；
   - `highlights` 来自 `IndexHit.matches`（缺口提案第 2 条），向量命中时为空；
   - `Location`：`rects` 用分块的 `line_rects`，`crop_box` 和 `rotation` 用导入时存下的页面几何，`display_rects` 按 api-v0 §6.1 的定义算出；
   - 每次检索写一条历史记录，保存命中片段的快照。
5. **验证“建库期间检索”**（architecture.md §11）：向量化进行中，关键词检索覆盖全部成员，语义检索只覆盖已完成的成员。

### M3 厂商、对话、历史

1. **`ProviderService`**（api-v0 §11）：内置厂商（§1 拍板的名单）、自定义厂商、模型列表、默认模型、测试连接；API Key 只存在安全存储里，键名以 `mk.` 开头；`open_core` 时清理孤立的键（api-v0 §13.2 第 5 条）。
2. **对话**（api-v0 §7，v1-scope.md §3.4）：
   - 首次使用的隐私提示（`PrivacyNoticeRequired`）；
   - 检索：当前问题加上一轮的问题；
   - 组装请求和上下文预算：先扣回答预留长度和本轮片段，剩下的给前几轮，超出时从最早的一轮丢弃（滑动窗口）；放不下最少内容时返回 `ContextTooSmall`；
   - 流式输出；停止时保留已生成的部分；`suspend_streams` 时以 `Failed { NetworkInterrupted }` 保存；
   - 引用规范化：回答里的引用统一成 `[n]`，生成 `citation_spans`；引用保存片段快照；
   - 同一对话上一轮还在生成时返回 `ChatBusy`；向量库删除后对话只读。
3. **历史**（api-v0 §8，v1-scope.md §3.5）：对话和检索记录混排；删除文档时清除来自它的快照，只留“文档已删除”的占位。
4. 重试：只对 `retryable` 为真的错误提供重试，不自动重试。

## 4. 测试

1. 全部用 `ports` 的 Fake（`FakeIndexStore`、`FakeEmbedder`、`FakePdfExtractor`、`FakeChatClient`、`FakeDownloader` 等）和自己写的平台适配器替身。不引入 B3a～B3d 的 crate。
2. 每个里程碑覆盖 api-v0 里对应服务的每条规则和每个会返回的错误码。规则表里的每一行至少一个测试。
3. 必须有的场景：
   - 导入过程中模拟 App 被终止（丢弃 `domain` 实例，用同一个 `data_dir` 重新创建），恢复后结果正确；
   - 每个 `FileSource` 恰好 `finish()` 一次，包括读取失败和取消的情况；
   - 向量化中途进入后台再回到前台，结果正确；
   - 模型切换：抢占、中断恢复、取消、完成后清理；
   - 删除文档后，检索、对话引用、历史快照里都不再出现它的内容；
   - 对话的滑动窗口在预算边界上的行为；
   - 引用规范化：§1 拍板时列出的每种写法。
4. 如果 Fake 的行为和真实实现可能不一致（例如关键词检索的排序细节），测试只断言接口约定写明的行为。发现 Fake 和约定不一致，报告给编排者，不要在 `domain` 里迁就 Fake。

## 5. 容易踩的坑

- 字符范围：`ports` 和 `domain` 用 Unicode 标量，App 用 UTF-16。`domain` 里不要出现 UTF-16 的计算，也不要用 `str` 的字节下标当作字符偏移。
- 导入时，用户文件的顺序读取不经过 `ByteSource`（api-v0 §15 末尾）：`FileSource` 只能顺序读，有的来源（Android 的管道）不能定位。
- `enter_background()` 要等正在进行的批次结束、进度写入数据库后才返回。不要在后台提交推理。
- 不要在 `domain` 里给 `ports` 的调用加重试或兜底：错误原样映射，按 `retryable` 让用户决定。
- 检索结果和历史快照里的文档名称：检索结果用当前名称，快照保存当时的内容；按 api-v0 各字段的注释处理。

## 6. 完成标准（每个里程碑）

| 检查 | 方法 |
|---|---|
| 测试 | `cargo test -p mk-domain` 全部通过 |
| 覆盖 | PR 描述里列出本里程碑涉及的 api-v0 规则表，每一行对应的测试名 |
| lint | `cargo clippy -p mk-domain --all-targets -- -D warnings` |
| 依赖图 | `python3 scripts/check-deps.py`：`domain` 只依赖 `ports` 和外部库 |
| 防御写法 | 按 AGENTS.md §3.6 的关键词自查，PR 描述里列出保留的每一处及理由 |
| CI | `domain.yml` 在 PR 上通过 |

## 7. 交接

除了 README 要求的内容，每个 PR 描述里还要写：

- 本里程碑用到的 §1 方案，以及拍板的结果；
- 留给 B3f 的事：类型转换的对应关系、`domain` 需要的平台适配器 trait、构造参数；
- 发现的 api-v0 没说清楚的地方，以及当时是怎么处理的（停下来问过的，写问答结果）。
