# 提案：补齐 ports 内部接口的缺口和语义

- 日期：2026-12-02
- 状态：**已批准**（用户 2026-12-02 确认）
- 实施任务：[A4](../plans/tasks/A4-ports.md)（PR #6 合并前修改）
- 影响的文档：api-v0 §15、§16，architecture.md §6.1（已同步）

## 动机

评审 A4 的 PR #6（`ports` crate，提交 `93d6eda`）时发现，A4 忠实实现了 api-v0 §15，但 §15 本身有几处不够用或没说清楚：

- 有三处 `domain` 做不下去：后台向量化拿不到分块文本；关键词检索给不出 api-v0 §6.1 要求的高亮位置；模型下载没有接口。
- 有一处会逼着实现方伪造数据：一致性测试要求所有厂商都返回用量。
- 其余几处语义没写清楚，B3 的几个负责方会各自猜测，彼此对不上。

`ports` 还没有合并，B3 也还没开工，现在改代价最小。这些都是 core 内部接口，不导出给 App，**不影响绑定，不升 core 版本号**。

## 修改

### 1. `IndexStore` 增加按文档列出分块

```rust
/// 文档的全部分块，按 put_chunks 写入时的顺序；put_vectors 的向量与这个顺序一一对应。
/// 文档不在索引里时返回 InvalidArgument。
fn document_chunks(&self, doc: &DocId) -> Result<Vec<Chunk>>;
```

原因：向量化发生在文档加入向量库时（architecture.md §6.2），可能在导入很久之后、App 重启之后，也可能是模型切换时为全部分块重新生成向量（§6.4 第 4 条）。这时 `domain` 需要分块文本，而现在只有 `get_chunks(ids)`，`domain` 不得不自己再存一份分块 ID 清单，和索引里的数据重复。

同时明确：`put_chunks` 的 `chunks` 为空时返回 `InvalidArgument`（没有文字层的文档在导入时已被拒绝，见第 8 条）。

### 2. 关键词检索：定义语义，`IndexHit` 增加命中位置

```rust
pub struct IndexHit {
    pub chunk: Chunk,
    pub score: f32,
    pub kind: HitKind,
    /// 关键词在 chunk.text 里的命中范围，按 Unicode 标量计数，左闭右开，升序且互不重叠。
    /// 向量命中时为空。
    pub matches: Vec<Range<usize>>,
}
```

原因：api-v0 §6.1 的 `Hit.highlights` 要给出关键词命中的位置。只有 `index` 知道归一化和切词规则，`domain` 自己算会和检索结果不一致。

`search_lexical(q, …)` 的语义：

| 项目 | 规则 |
|---|---|
| 输入 | `q` 是用户输入的原文。`index` 负责转义，任何输入都不能引起 FTS 语法错误 |
| 归一化 | NFKC，然后转小写。分块文本按同样规则归一化后建索引 |
| 切词 | 按空白、标点和符号断开；汉字、假名、谚文（按 Unicode Script Extensions 判断）连续出现时算同一个“汉字串”，和其他文字之间断开；组合附加符号跟随前一个字符 |
| 其他字母和数字（拉丁、西里尔等） | 整词匹配，不做词干还原 |
| 汉字串 | 长度 ≥ 3 时，拆成相互重叠的三字子串，每个子串是一个词；长度为 1 或 2 时，整串是一个词，按连续子串匹配。FTS5 的 trigram 匹配不了 1～2 个字，实现方要另想办法，并满足 architecture.md §11 的词法检索延迟 |
| 召回 | 命中任意一个词即召回 |
| 排序 | 按相关度，分数越高越靠前（BM25 取负）；命中的词越多，分数越高。分数只在同一次调用内可比 |
| 没有可检索的词 | 归一化切词后一个词都没有（例如只有标点），返回空列表，这表示“不可能命中”，不是错误 |
| `matches` | 每个命中的词在 `chunk.text` 原文中的位置。归一化可能改变长度（例如 `ﬁ` → `fi`），范围必须换算回原文；重叠或相邻的范围合并 |

Fake 按同样规则改写（现在是精确子串匹配）。一致性测试增加：中文查询（1 个字、2 个字、长句）、英文整词（`cat` 不命中 `category`）、FTS 特殊字符（`"`、`*`、`AND`、`NEAR(`、`-`）、全角和大小写归一化、`matches` 的位置。

### 3. 删除 `ChatEvent::Usage`

```rust
pub enum ChatEvent {
    Delta { text: String },
    Finished,
}
```

原因：api-v0 §7 没有任何地方用到用量。一致性套件现在要求 `Complete` 场景必须出现 `Usage`，有的厂商或兼容服务不返回用量，`llm` 只能编一个数出来（AGENTS.md §3.3、§3.4）。以后真要显示用量，再走提案加回来。

### 4. `ChatClient` 的语义

写进 trait 注释，并补一致性测试：

1. **错误出现的位置**：连接失败、TLS 错误、HTTP 非 2xx 状态，在 `stream()` 里返回；收到响应头之后的错误（连接中断、流里的错误事件、解析失败）由 `next()` 返回。
2. **取消**：取消后，`next()` 在 100 ms 内返回 `Cancelled` 并关闭连接，**即使厂商这时一个字节都没发**（architecture.md §11）。一致性测试增加一个场景：测试服务发完响应头后不再发送数据，测试在等待中取消。
3. **超时**：`Endpoint.timeout` 是连接超时，以及两次收到数据之间的最长间隔；不是整次请求的总时长。长回答可以持续几分钟。
4. **结束**：流以 `Finished` 正常结束；厂商的结束原因（例如达到 `max_output_tokens`）不区分，都算正常结束。

### 5. `Embedder` 的语义

1. **前缀由 `Embedder` 加**：`embed_documents` 加 `document_prefix`，`embed_query` 加 `query_prefix`。调用方传正文。
2. **`count_tokens`**：只数正文，不含前缀和特殊 token。
3. **`EmbeddingProfile.max_tokens`**：正文 token 数的上限，文档和查询共用。模型描述里填的是扣除较长的那个前缀、特殊 token 和余量后的值，由 `embed` 的负责方在真实模型上验证：正文正好 `max_tokens` 个 token 时，两种调用都成功。
4. **超长**：正文超过 `max_tokens` 时返回 `InvalidArgument`，不截断。
5. 一致性测试增加：同一段文本用 `embed_documents` 和 `embed_query` 得到的向量不同（前缀生效）；超长输入返回 `InvalidArgument`；正好 `max_tokens` 时成功。

### 6. `put_chunks` 的语义

一次调用原子地替换这个文档的全部分块和词法索引，并删除这个文档在所有 `EmbeddingProfile` 下的向量。中途失败时，文档保持调用前的状态。一致性测试增加：替换后旧分块查不到、旧向量被删除。

### 7. 词法规则的版本归 `index` 管

architecture.md §6.1 把“词法归一化规则（`lexical_transform_version`）”列为单独的版本号。词法索引完全由 `index` 从分块文本生成，规则也只在 `index` 里（第 2 条），所以把它并入 `format_version`：规则一变，`format_version` 就升。

- 第一版没有旧数据，不写迁移代码（AGENTS.md §3.3）。第一次真的改规则时，再决定怎么重建（`index` 拥有全部分块文本，可以自己重建 FTS）。
- architecture.md §6.1 相应改为“索引格式（`format_version`，包括词法归一化和切词规则）”。

### 8. 不是 PDF 的文件

`PortError` 没有 `NotPdf`，这是有意的：`domain` 在调用 `PdfExtractor::open` 之前检查文件开头的 `%PDF-` 标记，不是 PDF 就返回 `NotPdf`；`pdf` 不做这个检查，pdfium 打不开的文件（除需要密码外）一律返回 `PdfCorrupted`。`ByteSource::read_at` 的 I/O 错误原样返回 `Io`，不能报成 `PdfCorrupted`。写进 §15 的注释。

### 9. 新增 `Downloader`：模型下载

v1-scope §6.2 把“模型目录、模型下载与切换”分给 `domain`，api-v0 §9、§10 有下载任务，但 §15 没有任何下载用的接口。`domain` 只依赖 `ports`，要么自己引入 HTTP 客户端（网络代码分散在两个 crate，TLS 和平台证书校验要配两遍，`domain` 的测试还得起 HTTP 服务），要么加一个 port。建议加 port，由 `llm` 实现（`llm` 已经封装了 reqwest，是 core 里唯一联网的 crate）：

```rust
pub trait Downloader: Send + Sync {
    /// 把 url 的内容写入 dest。dest 已有 offset 字节时用 Range 请求从 offset 续传；
    /// 服务器不支持续传（返回 200）时清空 dest 从头写。
    /// progress(已写入的总字节数, 总字节数)，总字节数未知时为 None。
    fn download(
        &self,
        url: &str,
        dest: &Path,
        progress: &mut dyn FnMut(u64, Option<u64>),
        cancel: &CancelToken,
    ) -> Result<()>;
}
```

- 网络错误和 `ChatClient` 一样映射（`NetworkUnavailable`、`NetworkTimeout`、`NetworkInterrupted`、`TlsError`）；写文件失败映射为 `StorageFull` 或 `Io`；HTTP 非 2xx 返回新增的 `PortError::ModelDownloadFailed`（对应 api-v0 §12 的同名错误码）。
- `domain` 负责：按模型描述里的地址顺序尝试、校验 SHA-256（不通过时删除文件，返回 `ModelChecksumMismatch`）、下载任务的进度和恢复。
- 取消时保留已下载的部分，下次续传。
- Fake 在 `ports` 里：按脚本返回字节、错误和进度。一致性套件对着本地测试服务跑：完整下载、206 续传、服务器忽略 Range 返回 200、404、下载中取消后续传。

## 不改的

- `get_chunks` 跳过不存在的 ID：注释已写明，`domain` 用它取历史以外的片段，文档可能已被删除。
- `ports.yml` 单独一个工作流、`CancelToken::at_check` 测试钩子：保持现状。

## 版本

内部接口，不进绑定，不升版本号。`ports` 尚未合并，没有任何实现依赖它。

## 对各方的影响

| 对象 | 影响 |
|---|---|
| A4（PR #6） | 按第 1～6、9 条改 trait、类型、注释、Fake 和一致性套件，第 7、8 条只改注释；合并前完成 |
| api-v0 §15、architecture.md §6.1 | 已同步 |
| B3a `pdf` | 第 8 条 |
| B3b `embed` | 第 5 条；模型描述的 `max_tokens` 按新含义填写 |
| B3c `index` | 第 1、2、6、7 条 |
| B3d `llm` | 第 3、4、9 条 |
| B3e `domain` | 用 `document_chunks` 做向量化；用 `matches` 生成高亮；导入时检查 PDF 标记；用 `Downloader` 下载模型 |
