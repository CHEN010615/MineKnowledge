# B3b `embed`：用 llama.cpp 实现 `Embedder` 和 `EmbedderFactory`

- 仓库：`mk-core`
- 分支：新建，例如 `feat/b3b-embed`
- 依赖的接口：api-v0 §15 的 `Embedder`、`EmbedderFactory`、`EmbeddingProfile`、`ModelDescriptor`、`Vector`（以合并后的 `crates/ports` 为准），语义见 [ports 缺口提案](../../proposals/2026-12-02-ports-gaps.md)第 5 条；模型规则见 architecture.md §6、§6.3、§6.4
- 共同约定：[README.md](README.md)，特别是“B3 真实 core 的共同约定”
- **开工条件**：见 README；另外 §1 第 1、2 项要先得到编排者确认
- 相关任务：B5（模型转换与托管）。B5 可能由同一个负责方做；两边的分工见 §2.5
- 后续使用方：`domain`（B3e）的向量化和检索；`api` 组合根（B3f）

## 0. 目标

`crates/embed` 提供一个类型（例如 `LlamaEmbedderFactory`），用 llama.cpp 实现 `EmbedderFactory`，它加载出的对象实现 `Embedder`。要求：

- 通过 `embedder_suite` 和 `embedder_factory_suite`；
- 用真实的 GGUF 模型，向量与参考实现一致；
- 为模型目录里的两个模型给出经过验证的 `EmbeddingProfile` 取值。

## 1. 开工前要确认的事

提给编排者，由编排者转给用户：

1. **llama.cpp 的版本**：固定到一个 release tag（`b<编号>`），所有平台同一个版本（architecture.md §6.3 第 1 条）。说明为什么选它，例如它是否支持 Qwen3 的 last-token 池化。
2. **Rust 绑定的方式**：用现成的 crate（例如 `llama-cpp-2`），还是自己用 `cmake` + `bindgen` 编译 llama.cpp 源码。要求：llama.cpp 的版本由我们锁定，不随绑定 crate 的版本变化；能选 Metal 和 CPU 后端；能静态链接。
3. **测试用的模型**：`embedder_factory_suite` 要两个不同的模型。提出用哪两个 GGUF、各多大、放在哪里（不提交进仓库，CI 下载后按 SHA-256 校验并缓存）。默认模型 Qwen3-Embedding-0.6B 约 0.6 GB，不适合每次 CI 都下载；可以只在手动触发的工作流里测它。

## 2. 要做的事

### 2.1 构建

1. 按构建特性选择后端（architecture.md §4.4 第 3 条）：`metal` 用于 iOS（以后也用于 macOS），默认是 CPU。代码里不出现按平台的条件编译。
2. iOS：Metal 着色器嵌入库里（llama.cpp 的 `GGML_METAL_EMBED_LIBRARY`），不依赖单独的 `.metallib` 资源文件，因为 core 是静态 XCFramework，不带资源包。
3. Android：CPU 后端。不要开启 Android 14 最低配置设备不一定支持的指令集扩展（例如 `dotprod`、`i8mm`），除非 llama.cpp 做了运行时检测。选了什么、为什么，写进交接说明。
4. 新增 `.github/workflows/embed.yml`：Linux 上跑测试和 clippy；交叉编译两个 Android ABI。

### 2.2 实现

1. **构造参数**：线程数、批大小来自 api-v0 §2 的 `DeviceProfile`，由组合根传入（例如 `EmbedOptions { threads, batch_size }`）。
2. **加载**：`load(descriptor, model_file)` 打开 GGUF，检查模型输出维度等于 `profile.dimensions`，不等时返回错误（模型描述写错了，属于程序错误，返回 `Internal`）。不重新计算 SHA-256：下载完成时 `domain` 已经校验过，0.6 GB 的文件每次加载都算一遍太慢。加载失败返回 `EmbeddingFailed(Load)`，能确定是内存不足时返回 `OutOfMemory`。
3. **池化和归一化**：按 `profile.pooling` 设置 llama.cpp 的池化方式（`Mean` 或 `LastToken`），覆盖 GGUF 里的默认值；输出做 L2 归一化。
4. **前缀**（缺口提案第 5 条）：`embed_documents` 在正文前加 `document_prefix`，`embed_query` 加 `query_prefix`。调用方只传正文。
5. **长度**：`count_tokens(text)` 只数正文，不含前缀和特殊 token。正文超过 `profile.max_tokens` 时返回 `InvalidArgument`，不截断。
6. **批处理和取消**：`embed_documents` 按批大小分批推理，每批之前检查一次取消。`embedder_suite` 要求 64 个输入至少跨三个检查点。
7. **并发**：llama.cpp 的 context 不能同时被多个线程使用。每个 `Embedder` 持有自己的 context，用 `Mutex` 保护；并发调用排队执行。同一个 factory 加载两个模型时，两个实例互不影响（模型切换期间新旧模型同时存在，architecture.md §6.4）。
8. **错误映射**：推理失败返回 `EmbeddingFailed(Inference)`；能确定是内存不足时返回 `OutOfMemory`。

### 2.3 模型描述

为模型目录的两个模型给出 `EmbeddingProfile` 的取值，并在真实模型上验证：

| 字段 | Qwen3-Embedding-0.6B（默认） | multilingual-e5-small |
|---|---|---|
| `dimensions` | 1024（不截断） | 384 |
| `pooling` | `LastToken` | `Mean` |
| `document_prefix` | 按模型官方用法（文档侧不加指令） | `passage: ` |
| `query_prefix` | 按模型官方用法（`Instruct: …\nQuery: ` 形式的指令） | `query: ` |
| `max_tokens` | 按缺口提案第 5 条计算：模型上下文减去较长前缀的 token 数、特殊 token 和余量 | 同左；模型上下文是 512 |
| `quantization` | `Q8_0` | B5 转换时确定 |

- 前缀和指令的确切文本以模型官方的说明和示例代码为准，在交接说明里附上出处链接。Qwen3 的 last-token 池化依赖末尾的结束 token，确认 llama.cpp 的分词会正确添加它。
- **验证 `max_tokens`**：正文正好 `max_tokens` 个 token 时，`embed_documents` 和 `embed_query` 都成功；多一个 token 时返回 `InvalidArgument`。
- **对照参考实现**：用官方的 Python 实现（sentence-transformers 或 transformers）对同一批中英文文本（至少 50 段，含长段落）生成参考向量，存成测试夹具；`embed` 的输出与参考向量的余弦相似度 ≥ 0.999（architecture.md §11 的判定标准）。参考向量的生成脚本一起提交。

### 2.4 测试

1. `embedder_suite`、`embedder_factory_suite` 用真实模型跑通。
2. 本 crate 自己的测试：
   - 同一段文本，`embed_documents` 和 `embed_query` 的结果不同（前缀生效）；
   - 超长返回 `InvalidArgument`，正好 `max_tokens` 时成功；
   - 多个线程并发调用同一个 `Embedder`，结果与串行调用相同；
   - 两个模型同时加载，各自的结果与单独加载时相同；
   - §2.3 的参考向量对照。

### 2.5 和 B5 的分工

| 内容 | 谁做 |
|---|---|
| `EmbeddingProfile` 里除 `model_sha256` 外的字段，以及 §2.3 的验证 | B3b |
| multilingual-e5-small 的 GGUF 转换、分词一致性和余弦相似度验证、托管地址 | B5 |
| 两个模型的 GGUF 文件 SHA-256、下载地址、文件大小 | B5 |
| 把以上数据写成 core 的模型目录 | B3f（组合根），见 [B3f](B3f-api-root.md) |

`embed` 不公开模型目录，只在测试里使用这两份描述。

## 3. 容易踩的坑

- llama.cpp 的 API 变化很快，网上的示例代码常常对应别的版本。以锁定版本的头文件和 `examples/embedding` 为准。
- 嵌入模式要关掉因果注意力相关的生成设置，设置 `embeddings = true`；Qwen3-Embedding 本身是因果模型，按 llama.cpp 对它的支持方式处理，不要自己改注意力掩码。
- 批处理时每个序列要用不同的 `seq_id`，池化按序列分别计算。
- Metal 后端第一次初始化要编译着色器，耗时较长；这属于正常的首次加载时间（api-v0 §6.2），不要为了它加缓存或预热逻辑。
- 不同后端的浮点结果有细微差异，测试里比较余弦相似度，不比较原始数值。

## 4. 完成标准

| 检查 | 方法 |
|---|---|
| 一致性测试 | `cargo test -p mk-embed`，两个套件通过 |
| 本 crate 测试 | §2.4 第 2 项全部通过，附参考向量对照的最低余弦相似度 |
| lint | `cargo clippy -p mk-embed --all-targets -- -D warnings` |
| 依赖图 | `python3 scripts/check-deps.py` |
| Android | `cargo ndk -t arm64-v8a -t x86_64 build -p mk-embed --release` |
| iOS | 交接说明写清带 `metal` 特性的构建步骤，编排者在 Mac 上验证，并在 iOS 模拟器或真机上跑一次参考向量对照 |
| CI | `embed.yml` 在 PR 上通过 |

## 5. 交接

除了 README 要求的内容，PR 描述里还要写：

- llama.cpp 的版本、绑定方式和理由；
- Android 的 CPU 编译选项；
- 两个模型的 `EmbeddingProfile` 取值表和出处，`max_tokens` 的计算过程；
- 在开发机上测得的吞吐（每秒处理多少段 512 token 的文本），只作参考，真机数据由 C1 测量；
- llama.cpp 让 Android 每个 ABI 的 `.so` 增加的字节数。
