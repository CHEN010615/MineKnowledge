# 提案：给 `EmbeddingProfile` 增加文本预处理版本

- 状态 **已批准**（用户 2026-12-07 确认）；api-v0 §15、architecture.md §6.1 已同步
- 提出：编排者，2026-12-07
- 涉及：`ports`（api-v0 §15）、`index`（B3c）、`embed`（B3b，PR #22）、`domain`（B3e M2）、`api` 组合根（B3f）
- 版本影响：只改 core 内部接口（`ports`），不改导出给 App 的类型，生成的绑定不变，不提升 core 版本号（architecture.md §7.2）

## 动机

B5（PR #19）实测：llama.cpp b12925 的分词和原模型（Hugging Face）在组合附加符号、首尾空白上有差异——Qwen3 的原分词器先做 NFC，llama.cpp 不做；E5 的原分词器保留尾随空白 token，llama.cpp 丢掉。所以 `embed`（PR #22）要在分词之前对正文做统一的预处理：**NFC 归一化，再去掉首尾空白**。

这条预处理规则决定已存向量的取值。以后只要改它（例如换归一化方式、改空白的定义），旧向量和新查询向量就不再可比，必须重算。architecture.md §6.1 要求这类规则带版本号，变化时由 `domain` 发起可恢复的重建。现有的版本号都不覆盖它：

| 现有版本号 | 覆盖的规则 | 为什么不合适 |
|---|---|---|
| `extractor_version` | PDF 提取 | 与向量化无关 |
| `chunker_version` | 分块 | 分块不依赖模型，改预处理不应改分块 ID |
| `format_version` | 索引格式、词法规则 | 词法规则在 `index`，预处理在 `embed`；改预处理不需要重建词法索引 |
| `EmbeddingProfile` 的各字段 | 模型文件、维度、前缀、池化、量化 | 没有预处理这一项；`index` 按 profile 的全部字段区分向量，预处理不同的向量现在会被当成同一组 |

## 建议的修改

1. `ports` 的 `EmbeddingProfile` 增加一个字段：

   ```rust
   pub struct EmbeddingProfile {
       // ……现有字段不变
       /// Version of the text preprocessing `embed` applies to the body before tokenization.
       /// 1: Unicode NFC (unicode-normalization 0.1.26), then trim leading and trailing
       ///    `char::is_whitespace`. Prefixes are appended unchanged.
       /// Vectors produced under different versions are not comparable.
       pub preprocessing_version: u32,
   }
   ```

2. 规则适用于目录里的**所有模型**，不按模型区分，所以不需要在模型描述里加“要不要 NFC”这类开关。
3. `embed` 导出它实现的版本：`pub const PREPROCESSING_VERSION: u32 = 1;`。`EmbedderFactory::load` 收到的 `profile.preprocessing_version` 与它不一致时返回 `InvalidArgument`（程序错误：目录写错了）。
4. 组合根（B3f）写模型目录常量时，`preprocessing_version` 取 `mk_embed::PREPROCESSING_VERSION`。Fake 版目录（`fixtures/embedding_models.json`）同步加这个字段，值为 1。
5. `index` 按 profile 的全部字段区分向量，新字段自然参与；表结构加一列，参与唯一约束。第一版没有已存数据，不写迁移，`format_version` 不变。
6. `domain`：profile 的相等判断自然包含新字段。以后预处理版本变化时，按“模型切换”的流程处理（architecture.md §6.4：新旧向量并存、后台重算、完成后切换），不新增流程。
7. architecture.md §6.1 的带版本号规则列表增加一项：“Embedding 文本预处理（`EmbeddingProfile.preprocessing_version`）”。

## 实施顺序（AGENTS.md §2.2 第 2 条）

1. `ports`：类型、注释、Fake（`FakeEmbedder` 同样拒绝不支持的版本）、一致性套件——`embedder_factory_suite` 增加“版本不符返回 `InvalidArgument`”，`index_store_suite` 增加“只有预处理版本不同的两个 profile，向量互不影响”。
2. `index`：表结构加列，跑通更新后的套件。
3. `embed`：导出常量，`load` 校验，跑通更新后的套件。PR #22 的预处理实现不依赖本提案，可以先合并；本提案通过后再补校验。
4. `domain` M2、`api`（B3f）按新字段写。

## 不选的做法

| 做法 | 问题 |
|---|---|
| 不加版本号，靠“不改规则” | 一旦以后要改，旧向量和新查询静默不可比，检索质量下降且不易察觉 |
| 把版本拼进 `model_id` 或 `quantization` 字符串 | 字段语义混乱，目录和 UI 显示的模型名受影响 |
| 像 `extractor_version` 那样做成 `Embedder::preprocessing_version()` | `index` 按 profile 区分向量；版本不在 profile 里，`index` 区分不了两组向量 |
| 按模型在描述里配置不同的预处理 | 第一版两个模型用同一条规则就能对齐原模型（B5 数据），按模型配置是没有需要的扩展点（AGENTS.md §3.3） |
