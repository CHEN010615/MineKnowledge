# ADR-0003：叶子库（mk-pdf、mk-embed、mk-index）的实现语言、运行时与存储

- 日期：2026-11-24，2026-11-29 修订（engine 拆为三个叶子库仓库）
- 状态：提议
- 关联：[模块划分与代码仓库方案](../2026-11-24-greenfield-module-and-repository-plan.md) §3.3、§3.4、§6；[ADR-0002](0002-core-language.md)

## 背景

原先的“engine”拆成三个互相独立的仓库，都只暴露 C ABI，互为黑盒，也不依赖 core：

| 仓库 | 职责 |
|---|---|
| `mk-pdf` | PDF 文本提取：分页文本、字符偏移、文字坐标 |
| `mk-embed` | Embedding 推理：加载模型、计算 token 数、批量生成向量 |
| `mk-index` | 向量索引、词法索引和查询 |

它们都不知道 LLM、会话等概念，三者之间也不互相调用；向量由 core 从 `mk-embed` 取出后交给 `mk-index`（方案 §3.2）。下文的约束和决定，除特别说明外，对三个库都适用，其中推理、索引和存储相关的部分分别只属于 `mk-embed` 和 `mk-index`。约束：

1. 在 Android（arm64）和 iOS（arm64，含模拟器）上运行；iOS 能用 GPU 加速更好。
2. 两端使用**同一个模型、同一套分词器**，同一段文本在两端得到的向量必须一致（允许浮点误差），否则一端建的索引另一端无法使用，迁移和测试也无法对齐。
3. 中文和英文混合检索：词法索引要能处理中文。
4. 个人知识库规模：典型 1 万～20 万个分块，上限按 50 万设计。
5. 对外只有 C ABI，支持取消（每个库各自提供 `*_cancel(request_id)`）。
6. 索引格式、提取规则、模型都带版本号（`embed_profile()`、`index_format_version()`、`pdf_extractor_version()`），变化时由 core 发起重建。
7. 每个仓库都能在 Mac 和 Windows（WSL2）上用桌面工具链构建和跑一致性测试，不依赖模拟器；每次发布附带 Fake 库（方案 §3.4）。

## 决定一：推理运行时

| 候选 | 两端一致性 | 加速 | 分词器 | 模型选择 | 主要问题 |
|---|---|---|---|---|---|
| A. llama.cpp（GGUF） | ✅ 一份实现 | iOS Metal；Android CPU NEON | ✅ 内置，与模型文件绑定 | BGE、Nomic、Qwen3-Embedding 等主流 Embedding 模型都有 GGUF | Android GPU 后端不成熟 |
| B. ONNX Runtime Mobile | ✅ 一份实现 | Core ML EP、NNAPI / XNNPACK EP | ❌ 需要另接 HF tokenizers | 最广 | 分词器要单独集成并保证两端一致；EP 的算子覆盖因模型而异 |
| C. Core ML + LiteRT 各端原生 | ❌ 两套运行时 | 最好 | 各自实现 | 需要分别转换 | 违反约束 2 |

**`mk-embed` 采用 A：llama.cpp。** 分词器和模型权重在同一个 GGUF 文件里，两端一致性最容易保证；单一依赖；量化模型体积小。

- 默认模型在原型阶段按第 6 节的基准选定，候选为 BGE-M3 和 Qwen3-Embedding-0.6B（都支持中英文）。
- 模型文件不随产物打包，首次使用时下载并校验 SHA-256；模型标识和哈希写进 `profile()`。

## 决定二：实现语言

**采用 C++17，对外只暴露 C ABI。**

- llama.cpp、SQLite、pdfium 都是 C/C++，三个叶子库用 C++ 不需要额外的绑定层，跟进上游版本也最直接。
- core 用 Rust（ADR-0002），通过 `bindgen` 从叶子库发布的头文件生成绑定。各仓库的技术栈各自单一，符合方案的分仓目标。
- 不选 Rust：现有的 llama.cpp Rust 绑定跟进上游会滞后，还要多维护一层封装。

### `mk-pdf`

- 用 pdfium 提取文本，按页返回文本片段、字符偏移和 PDF 坐标系中的文字框。pdfium 随 `mk-pdf` 的预编译库一起发布，core 不直接依赖 pdfium。
- 不接收文件路径，由调用方提供读取回调（`read_cb`），文件权限（iOS 安全作用域 URL、Android content URI）留在调用方。
- 不做页面渲染和高亮，由 UI 使用平台原生能力（PDFKit / PdfRenderer）完成。
- 提取规则带版本号 `pdf_extractor_version()`；规则变化必须提升版本号，因为它影响分块和已存数据。
- 加密 PDF、损坏文件、超大文件返回类型化错误码，不崩溃；单页提取失败不影响其他页。

## 决定三：索引存储（`mk-index`）

| 部分 | 方案 |
|---|---|
| 存储容器 | 每个集合一个 SQLite 文件（WAL 模式），`mk-index` 独占，与 core 的元数据库分开 |
| 向量 | 归一化后存为 int8（每维一个缩放系数），以 BLOB 存在 SQLite 表中 |
| 向量检索 | 第一版用**全量扫描**：加载到内存、SIMD 计算内积。20 万 × 1024 维 int8 约 200 MB，内存吃紧时分块扫描 |
| 词法索引 | SQLite FTS5。中文采用 trigram 分词器，英文按词切分并做小写和 Unicode 归一化。归一化规则带版本号 |
| 混合检索融合 | **不在 `mk-index` 做**。它分别返回向量结果（`index_search_vector`）和词法结果（`index_search_lexical`），由 core 做 RRF 融合（方案 §3.1） |
| 版本 | `index_open` 接收 `mk-embed` 的 `embed_profile()`（`embeddingModel`、`modelSha256`、`dimension`），与已存索引不一致时返回错误，由 core 决定重建；`mk-index` 自己的 `index_format_version()` 与 `lexicalTransformVersion` 单独管理 |
| 向量来源 | 向量由 core 从 `mk-embed` 取得，在进程内的原生内存里传给 `mk-index`，不经过 Kotlin 或 Swift；`mk-index` 不依赖 `mk-embed`，只校验维度和 profile 是否一致 |

**为什么第一版不用 HNSW：** 在 20 万规模下，全量扫描的延迟可以接受（见第 6 节的判定标准），结果精确，没有建图成本，删除也简单。分块数超过阈值时再引入 HNSW（例如 usearch），作为新的 `indexFormatVersion`，由 core 发起重建。

## 决定四：取消与线程

- 每个请求带 `request_id`。`pdf_cancel`、`embed_cancel` 和 `index_cancel` 分别设置各自库内的取消标志：PDF 提取在页之间检查，推理在批次之间检查，扫描在分块之间检查，命中后返回 `CANCELLED` 错误码。
- 每个叶子库自带固定大小的线程池，不使用 core 的 tokio 线程；core 在阻塞线程上调用它们。
- 所有对外函数都不抛 C++ 异常；错误统一转换为错误码加脱敏说明。
- 三个库统一遵守整合仓库的工具链基线（NDK 版本、`c++_shared`、最低系统版本），避免链接进同一个 core 产物时 C++ 运行时或符号冲突（方案 §3.4）。

## 后果

好处：

- 模型和分词器绑定在一个文件里，两端向量一致。
- 存储只依赖 SQLite，备份、迁移、损坏检测都有成熟办法。
- 融合策略留在 core，调整融合算法不需要改 `mk-index`。
- 三个库各自独立发布和替换，例如换 PDF 解析库、换 Embedding 模型都只涉及一个仓库。

代价：

- Android 第一版只有 CPU 推理，大批量导入会比较慢，需要后台任务配合（core 的导入任务可恢复）。
- FTS5 trigram 对中文的召回偏宽，索引体积也更大；如果效果不够，再换成分词器方案，并提升 `lexicalTransformVersion`。
- 全量扫描在 50 万规模下会接近延迟上限，需要提前准备 HNSW。

## 验证

原型阶段在两端真机上测量，全部达标才确认本 ADR：

| 项目 | 判定标准 |
|---|---|
| 两端向量一致性 | 同一批 1000 段文本，两端向量余弦相似度 ≥ 0.999 |
| 推理吞吐 | 中端 Android 机型 CPU ≥ 20 段/秒（512 token 以内）；iPhone Metal ≥ 60 段/秒 |
| 向量检索延迟 | 20 万分块、top-50，P95 ≤ 150 ms |
| 词法检索延迟 | 20 万分块，P95 ≤ 50 ms |
| 中文召回 | 自建评测集上，混合检索的 Recall@10 不低于纯向量检索 |
| 取消 | 发出取消后，推理或扫描在 100 ms 内返回 `CANCELLED` |
| 内存 | 20 万分块检索时，`mk-index` 的常驻内存增量 ≤ 300 MB |
| PDF 提取一致性 | 同一批 PDF，两端 `mk-pdf` 提取的文本和字符偏移逐字节一致 |
| Fake 与真实实现一致 | 三个库的一致性测试套件在 Fake 和真实实现上都通过 |
