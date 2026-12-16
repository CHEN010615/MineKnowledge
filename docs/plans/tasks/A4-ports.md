# A4 `ports` crate

- 仓库：`mk-core`
- 分支：新建，例如 `feat/a4-ports`
- 依赖的接口：api-v0 §15（内部接口）；规则见 architecture.md §4.1、§4.2、§6.1、§6.4
- 共同约定：[README.md](README.md)
- 后续使用方：B3a～B3e（每个真实 crate 实现一个 trait，并且必须跑通本任务提供的一致性测试套件）；B3e 的 `domain` 只依赖这里的 trait 和 Fake

## 0. 目标

建立 core 内部各 crate 之间唯一的共享接口。每个 trait 都要有：
- 一个 Fake 实现：`domain` 可以完全用它开发和测试；
- 一套可复用的一致性测试套件：真实实现和 Fake 跑同一套，通过了才算符合接口。

> 智能体看不到端到端效果，只能靠 Fake 和一致性测试判断对错，所以这些测试的质量决定分工能不能成立（architecture.md §10）。

## 1. 范围

| 可改 | 不可改 |
|---|---|
| `crates/ports/`（新建，包名 `mk-ports`）；根目录 `Cargo.toml` 的 `members`；`Cargo.lock` | `crates/api`（`api` 暂时不依赖 `ports`，B3f 再接入）；`scripts/`、`.github/`；api-v0 §15 已写出的签名 |

依赖图规则已经写在 `scripts/check-deps.py` 里：`mk-ports` 不能依赖工作区里的任何 crate。外部依赖越少越好，建议只用 `thiserror`。

## 2. 要定义的内容

### 2.1 trait 和方法签名

按 api-v0 §15 **原样**实现以下 trait 和方法签名，名称、参数、返回值都不改：
- `ByteSource`
- `PdfExtractor`、`PdfDocument`
- `Embedder`、`EmbedderFactory`
- `IndexStore`
- `ChatClient`

### 2.2 §15 没有写细的部分

下面这些由你补全，并在 crate 文档（`lib.rs` 顶部或各模块的 doc 注释）里写清楚每个字段的含义。编排者会逐项审核：

| 类型 | 至少要表达的信息 | 依据 |
|---|---|---|
| 共用的 `Result<T>` 和错误类型（例如 `PortError`） | 取消、I/O、PDF 加密、PDF 损坏、模型加载失败、推理失败、内存不足、网络类错误、厂商返回的错误；**每个变体都能一一对应到 api-v0 §12 的错误码**，并且有一张对照表 | api-v0 §12；映射在 `api` 边界做，`ports` 只给出可映射的分类 |
| `CancelToken` | 可以克隆，跨线程共享；`cancel()` 和 `is_cancelled()`；各实现在页、批次、分块之间检查 | §15、architecture.md §6 |
| `DocId`、`ChunkId`、`DocSet` | newtype；`ChunkId` 由内容哈希、`chunker_version` 和字符偏移决定 | §15、architecture.md §6.3 |
| `PageGeometry` | MediaBox、CropBox、`/Rotate` | §15、api-v0 §6.1 |
| `PageText`、`CharBox` | 每个字符的偏移和**完整字形框（loose box）**，坐标在用户空间 | A3 §3.1 已定为 loose box |
| `EmbeddingProfile`、`ModelDescriptor`、`Vector` | 模型标识、文件 SHA-256、维度、最大 token 数、文档前缀和查询前缀；维度从 profile 读取，代码里不写死 | architecture.md §6.4 |
| `Chunk`、`IndexHit` | 分块文本、所属文档、页码、字符范围、行矩形；命中时带上分数和命中方式（词法或向量） | api-v0 §6.1 的 `Hit` 和 `Location` 由它们组装 |
| `Endpoint`、`ChatRequest`、`ChatEventStream` | API 格式（OpenAI 或 Anthropic）、地址、API Key、模型名、消息列表、最大输出长度、超时；流式事件包括增量文本、用量、结束、错误 | api-v0 §11 |

**同步还是异步**：§15 的签名都是同步的，保持同步。`ChatEventStream` 设计成阻塞式的 `next()`，由调用方放在阻塞线程里消费，并在两次调用之间检查 `CancelToken`。如果你认为必须改成异步，先停下来提出来，不要自己改。

### 2.3 Fake 实现（`mk_ports::fake`）

| Fake | 行为要求 |
|---|---|
| `FakeByteSource` | 内存字节 |
| `FakePdfExtractor` | 用代码构造页面：文字、字符框、几何信息；能构造加密、损坏、没有文字层这三种情况 |
| `FakeEmbedder`、`FakeEmbedderFactory` | 维度可配置；同一段文本在同一个 profile 下得到相同向量（例如用哈希生成），已归一化；文档和查询的前缀会影响结果 |
| `FakeIndexStore` | 内存实现：词法检索用子串匹配，向量检索暴力计算内积；遵守 `DocSet` 过滤；不同 profile 的向量互相独立 |
| `FakeChatClient` | 按脚本依次产生事件：增量文本、用量、结束，或者在指定位置报错；能模拟慢速输出，用来测试取消 |

### 2.4 一致性测试套件（`mk_ports::conformance`）

1. 套件写成公开的函数，参数是“构造被测实现的闭包”，例如 `pub fn index_store_suite(make: impl Fn() -> Box<dyn IndexStore>)`。真实 crate 在自己的测试里调用它。
2. Fake 和一致性测试套件放在 feature `testing` 后面，避免进入正式产物。真实 crate 只在 `dev-dependencies` 里开启这个 feature。
3. 每个套件至少覆盖下表的行为：

| trait | 必须覆盖的行为 |
|---|---|
| `ByteSource` | `size`；随机读取，包括读到文件末尾和越界的情况 |
| `PdfExtractor` / `PdfDocument` | 页数；几何信息；按页提取的字符偏移连续；加密、损坏返回对应的错误；单页提取期间取消会返回取消错误 |
| `Embedder` | 输出维度等于 profile 的维度；向量已归一化；同输入得到同输出；批量结果和逐条结果一致；批次之间检查取消 |
| `EmbedderFactory` | 同时加载两个不同的 profile，互不影响（模型切换时会出现这种情况，architecture.md §6.4） |
| `IndexStore` | `put_chunks` 后能用 `get_chunks` 取回；词法和向量检索都只返回 `DocSet` 里的文档；`k` 的上限和排序；同一个文档可以有新旧两个 profile 的向量，`vector_profiles` 能列出，`delete_vectors(profile)` 只删除指定 profile 的；`delete_document` 删除分块、向量和词法索引；扫描期间取消 |
| `ChatClient` | 事件顺序（增量文本，最后是结束）；错误只出现一次且在最后；取消后不再产生增量文本，并以取消结束 |

4. 一致性测试套件对 Fake 实现全部通过。

## 3. 完成标准

| 检查 | 命令或方法 |
|---|---|
| 格式、lint、测试 | `cargo fmt --all --check`；`cargo clippy --workspace --all-targets --all-features -- -D warnings`；`cargo test --workspace --all-features` |
| 依赖图 | `python3 scripts/check-deps.py`：`mk-ports` 没有工作区内的依赖 |
| 套件可复用 | 在 `crates/ports/tests/` 里像外部 crate 那样调用每个套件，跑在 Fake 上 |
| 套件能发现错误 | 每个套件至少有一个“故意写错的实现”，比如不遵守 `DocSet`，或者忽略取消，并用测试证明套件会失败。不要用 `#[should_panic]` 去掩盖断言；可以让套件返回结果，或者用 `std::panic::catch_unwind` 只在这个自测里检查 |
| 不影响对外接口 | 绑定和 `main` 一致（README 附录的方法） |
| 文档 | `cargo doc -p mk-ports --all-features --no-deps` 没有警告 |

## 4. 交接

除了 README 要求的内容，PR 描述里还要写：
- §2.2 里每个补全的类型的最终定义，以及为什么这样设计；
- 错误类型和 api-v0 §12 错误码的对照表；
- 每个套件覆盖的行为清单（对照 §2.4 的表打勾）；
- 实现中发现 §15 签名有问题的地方。只记录，不改；需要改的话按 README 写提案。

`ports` 是共享接口，这个 PR 合并前必须由编排者评审。

## 5. 评审后的修改（PR #6 合并前完成）

编排者评审 PR #6（`93d6eda`）后提出的 [ports 缺口提案](../../proposals/2026-12-02-ports-gaps.md) 已于 2026-12-02 批准，api-v0 §15 已同步。在同一个分支上继续提交，改完后由编排者再评审一次。

| 提案条目 | 要改的 |
|---|---|
| 1 | `IndexStore::document_chunks`；`put_chunks` 的 `chunks` 为空返回 `InvalidArgument`；Fake 和 `index_store_suite` |
| 2 | `IndexHit.matches`；`search_lexical` 的规则写进 trait 注释；Fake 改成按规则归一化、切词、召回、排序，不再是精确子串匹配；套件增加提案列出的用例 |
| 3 | 删除 `ChatEvent::Usage`；Fake 和 `chat_client_suite` 不再要求用量 |
| 4 | `ChatClient` 的注释写明错误位置、取消、超时、结束；`chat_client_suite` 增加“发完响应头后静默，等待中取消，100 ms 内返回 `Cancelled`”的用例（`ChatCase` 相应增加一种） |
| 5 | `Embedder` 的注释写明前缀、`count_tokens`、`max_tokens`、超长；Fake 加前缀并检查长度；`embedder_suite` 增加三个用例 |
| 6 | `put_chunks` 的原子替换语义写进注释；套件增加“替换后旧分块查不到、旧向量被删除” |
| 7 | `format_version` 的注释写明包括词法规则 |
| 8 | `PdfExtractor` 的注释写明 `NotPdf` 由 `domain` 检查、`Io` 原样返回 |
| 9 | `Downloader` trait、`PortError::ModelDownloadFailed`（对照表同步）、`FakeDownloader`、`downloader_suite`（构造器参数给出一个本地测试服务的地址，套件覆盖完整下载、206 续传、200 从头写、404、取消后续传）|

- 每个新增或修改的套件，§3 的“套件能发现错误”同样适用：给出一个故意写错的实现，证明套件会失败。
- `downloader_suite` 需要的本地测试服务放在 `testing` 特性下，供 B3d 复用；它是测试设施，不进入非测试构建。
- 交接说明按 §4 补充这次修改的内容。
