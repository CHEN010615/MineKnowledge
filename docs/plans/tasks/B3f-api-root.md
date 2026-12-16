# B3f `api` 组合根：装配真实版 core 并发布

- 仓库与分支：在 `mk-core` 最新 `main` 上新建 `feat/b3f-real-core`。
- 接口基线：联网问答配置版 `0.3.0`。下文源码链接指向 2026-12-07 的实现。装配时以新版接口和 B3e 的实际签名为准。[api-v0](../../api-v0.md) · [状态码表](../../status-codes.md) · [mk-core 基线](https://github.com/CHEN010615/mk-core/tree/95cced01c40d238063f81c183168cc6350e68a34)
- 共同约定：[任务 README](README.md) · [AGENTS.md](../../../AGENTS.md) · [架构 §4.2、§5.5、§7、§11](../../architecture.md)
- **开工条件**　B3a～B3e 的主线实现已合入，M3 随 #38 合入。以[配置移交计划](../2026-12-15-app-provider-config.md)中任务 1～3 的 Core 新接口为装配基线。B5 的模型发布及匿名校验、B3d 的 Android TLS 初始化入口已交付。[M2b PR #34](https://github.com/CHEN010615/mk-core/pull/34) · [归档消费 PR #35](https://github.com/CHEN010615/mk-core/pull/35) · [B3e 任务](B3e-domain.md) · [B3 后续 §13](B3-followups-2026-12-06.md#十三2026-12-07-合并结果验收)
- 后续使用方：C1 端到端验证、B1 的 iOS 真实版 target、B2 的 Android 包接线。

## 0. 目标

1. 通过现有 `open_core` 把 `pdf`、`embed`、`index`、`llm` 装配进 `domain`。同一提交生成的 Fake 和真实版 Swift、Kotlin 及 C 绑定逐字节一致。
2. 在两种构建上运行 A5 的数字状态码契约。Fake 跑全量，真实版跳过已标 `fake_only` 的用例。
3. 在现有 Fake 发布流程中增加真实版 SwiftPM product `MKCore` 和 Maven 制品 `com.mineknowledge:core`，交付可消费的制品。[api-v0 §14](../../api-v0.md#14-fake-版-core)

## 1. 开工前确认

1. **构建特性**。沿用 `default = ["fake"]`。`fake` 和 `real` 互斥，同时启用或都未启用时编译报错。真实版用 `--no-default-features --features real`，iOS 真实版额外开启转发给 `mk-embed/metal` 的 `metal`。构建特性方案由编排者确认。
2. **发布版本**　`v0.3.0` 已正式发布 iOS 双产品和 Android Fake，见[发布交接](../2026-12-15-app-provider-config.md#core-030-正式发布与-ios-升级)。Android 真实版按[下一步任务 C2](../2026-12-16-next-tasks.md)另行评审和发布。
3. **确定性契约环境**。说明 Rust 与 Kotlin/JVM 怎样使用同一套小 GGUF、固定摘要和模拟厂商响应。真实 `domain` 要求目录中的下载 URL 为 HTTPS，测试接线须满足该校验和出站策略。可以通过现有 `EmbeddingConfig.downloader` 为测试提供固定模型传输，并说明 JVM 怎样用同一测试设置。模拟对话服务可以走符合既有策略的回环 HTTP。生产目录使用 §3.3 的已验收地址。[目录校验](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/domain/src/models.rs#L42-L58) · [B3d 任务](B3d-llm.md)

## 2. 范围

| 本任务负责 | 由现有负责方处理 |
| --- | --- |
| `crates/api/` 的组合根、类型转换、测试和契约执行器，相关 Cargo 配置和锁文件、构建及发布脚本、`Package.swift`、`android/` 核心制品工程，以及 `ci.yml`、`contract.yml`、`release.yml` 的真实版接线 | `ports`、`pdf`、`embed`、`index`、`llm`、`domain` 的实现和共享接口，`crates/api/contract/cases/` 的契约变更，平台 App 业务 |

跨模块行为或签名缺口交编排者。现有 `bindings/` 是比较基线，生成脚本负责逐字节比对。

## 3. 要做的事

### 3.1 装配与资源归属

1. **入口校验**。在 `open_core` 把 `CoreConfig`、`DeviceProfile` 转成内部配置。校验 `data_dir` 与 `cache_dir` 为绝对路径，线程数、内存预算和批大小为正数，处理数值换算溢出。真实版按接口约定忽略 `fake`。目录独占沿用 `domain` 的持久层锁，同一 `data_dir` 第二次打开返回 42300。重开时未完成任务按 10300 恢复，等 `enter_foreground` 继续。[api-v0 §2](../../api-v0.md#2-初始化)
2. **PDF 与索引**。用 `PdfiumExtractor`、`SqliteIndexStore::open(path, IndexOptions)` 和 App 来源适配器组装 `mk_domain::Core::open`。向 `mk_domain::Config` 传 `data_dir`、`max_threads`、`embedding` 和 `chat_client`。按 api-v0 §11 将当次配置和独立 Key 转为 `mk_domain::TurnModel` 与 `mk_ports::Endpoint`。探测只传模型名和 Endpoint。索引库位于 `data_dir`，交接时说明 `IndexOptions.read_connections`、`vector_cache_bytes` 怎样从设备预算取值。最终构造参数以 B3e 合入后的签名为准。[domain 构造入口](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/domain/src/lib.rs#L35-L51) · [索引选项](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/index/src/lib.rs#L24-L49)
3. **向量化**。构造 `mk_domain::EmbeddingConfig { batch_size, catalog, factory, downloader, available_space }`。`LlamaEmbedderFactory::new(EmbedOptions { threads, batch_size })` 使用已校验的设备参数。`available_space` 查询 `data_dir` 所在卷的可用空间，供下载和切换预算使用。模型安装和续传由 `domain` 管理，`<sha256>.part` 与 `<sha256>.gguf` 同置于 `data_dir/models/`，便于同卷原子安装。`cache_dir` 供可被系统清理的缓存使用。[EmbeddingConfig](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/domain/src/models.rs#L18-L33) · [M2 设计 §3～§5](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/domain/docs/m2-design.md)
4. **网络**。`HttpChatClient::new(Arc<Runtime>)` 和 `HttpDownloader::new(Arc<Runtime>, Duration)` 共用一个启用 I/O 和定时器的多线程 Tokio runtime。在阻塞线程调用同步端口，在异步上下文之外释放最后一个 runtime 所有者。出站策略、镜像处理及 TLS 继续由既有网络和领域边界负责。[llm 接口](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/llm/src/lib.rs)
5. **App 适配器**。用 UniFFI 的 `FileSource`、`FolderSource`、`SourceResolver` 和 `BackgroundScheduler` 对接 `domain` 对应入口。App 只为单次调用提供 Key。保持阻塞线程、同来源串行访问和恰好一次 `finish()` 的约定。[api-v0 §13](../../api-v0.md#13-平台适配器)
6. **Android TLS**。真实 AAR 的 Android 专用 JNI 接线在首次 HTTPS 请求前用 `applicationContext` 调 `mk_llm::initialize_android_tls(&mut jni::Env, JObject)`。初始化入口与联网实现链接到同一个 `libmkcore.so`。接入 `org.rustls:rustls-platform-verifier:0.2.0`，与 `Cargo.lock` 中的 Android 组件版本保持一致。验收发布依赖、消费工程解析、Manifest、资源及 R8 保留规则。未初始化时 `llm` 返回 52600。保留冻结的 `open_core` 签名。UniFFI 无法表达 JNI 的 `Context`，所以需要一个只在 Android 上存在的原生入口（例如 AAR 里的 Kotlin `external fun` 加对应的 JNI 函数），这属于对外接口变更：**先在 MineKnowledge 的 `docs/proposals/` 提交提案**（形状、App 启动时的调用方式、没有初始化时的行为、对 B2 的影响），评审通过前不实现（AGENTS.md §2.2）。B3f 负责核心 AAR 和双 ABI，App 启动调用由 B2 接线。[B3d 实现与交接](https://github.com/CHEN010615/mk-core/pull/15)

### 3.2 类型与状态转换

1. 将 `mk_domain::Status { code, retryable }` 两个值原样转成 UniFFI `Status`。方法失败导出 `CoreError::Failure { status }`。任务、导入、文档向量化、向量库、下载、对话、测试连接和后台执行继续使用各自的状态记录。数据字段按冻结接口的状态码规则携带。
2. App 适配器使用单变体 `AdapterError::Failure { code }`。在跨语言桥把数字转成 `mk_domain::AdapterError { code }`，由领域边界按文件读取、来源恢复的上下文分类。未声明的回调异常以及约定之外的数字归为 50000。错误、状态、事件和日志遵循数字状态码约定，文案由 App 管理。[api-v0 §1.6、§12、§13](../../api-v0.md) · [状态码表](../../status-codes.md) · [现有转换](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/api/src/adapters.rs)
3. `domain` 用 Unicode 标量计数。公开的检索 `highlights` 和回答 `citation_spans` 按对应片段或回答换成 UTF-16 码元。测试覆盖 emoji 和 CJK 扩展 B 区字符。PDF 矩形沿用冻结接口的页面坐标约定。[api-v0 §1.3、§6.3、§7.1](../../api-v0.md)

### 3.3 模型目录与 PDF 静态归档

通过 `ModelCatalogEntry` 注入真实目录，每项包含 `descriptor: ModelDescriptor { profile, name, download_urls }`、`download_size`、`languages`、`is_default`。完整 `EmbeddingProfile` 包括 `model_id`、`model_sha256`、`dimensions`、`max_tokens`、`document_prefix`、`query_prefix`、`pooling`、`quantization`、`preprocessing_version`。两个 profile 都使用 `mk_embed::PREPROCESSING_VERSION`（当前为 1）。分块和查询传入原文，`embed` 对正文做 NFC、去首尾空白，再拼接原样前缀。[profile 定义](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/ports/src/types.rs#L93-L126) · [预处理版本提案](../../proposals/2026-12-07-embedding-preprocessing-version.md)

| 字段 | Qwen3-Embedding-0.6B | multilingual-e5-small |
| --- | --- | --- |
| ID 和默认项 | `qwen3-embedding-0.6b`，默认 | `multilingual-e5-small` |
| 下载字节数 | 639150592 | 132441760 |
| SHA-256 | `06507c7b42688469c4e7298b0a1e16deff06caf291cf0a5b278c308249c3e439` | `613d25eb9e37f15dcac006d3172dbce1b66b05e784fd96d5ef3c28417db84159` |
| 维度、正文 token 上限、池化 | 1024、8160、`LastToken` | 384、500、`Mean` |
| 文档和查询前缀 | `""`，`"Instruct: Given a web search query, retrieve relevant passages that answer the query\nQuery:"`（实际换行，末尾无空格） | `"passage: "`，`"query: "`（保留末尾空格） |
| 量化与许可 | Q8_0，Apache-2.0 | Q8_0，MIT |
| 下载地址 | [官方固定版本 GGUF](https://huggingface.co/Qwen/Qwen3-Embedding-0.6B-GGUF/resolve/370f27d7550e0def9b39c1f16d3fbaa13aa67728/Qwen3-Embedding-0.6B-Q8_0.gguf) | [已发布 GGUF](https://github.com/CHEN010615/mk-core/releases/download/models-multilingual-e5-small-1/multilingual-e5-small-Q8_0.gguf) |

语言范围按 B5 目录记录和上游模型卡确定。测试对照 B5 核验摘要、字节数、前缀及接受/拒绝的正文 token 边界。模型是独立下载资产，Fake 版仍使用 `fixtures/embedding_models.json`，实体 iPhone 的模型验收留给 C1。[B5 模型目录](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/embed/examples/B5-model-assets.md#目录数据) · [E5 Release 及许可](https://github.com/CHEN010615/mk-core/releases/tag/models-multilingual-e5-small-1) · [E5 SHA256SUMS](https://github.com/CHEN010615/mk-core/releases/download/models-multilingual-e5-small-1/SHA256SUMS)

PDFium 消费项目自建的 `chromium/8193` 静态归档（`ae33e57aff13857a4dd73b4bf59d399ab6d51da7`）。发布清单覆盖 macOS arm64、Linux x86_64、iOS arm64 真机与模拟器、Android arm64 与 x86_64 六个目标。沿用 B3a 消费 PR 的 `crates/pdf/native/archives.json`，调用 `install.sh <目标> <地址> <SHA-256> <缓存目录>` 并把返回目录设为该目标的 `MK_PDFIUM_DIR`。CI 缓存键包含归档 SHA-256，按清单核验归档及许可。[发布清单](https://github.com/CHEN010615/mk-core/releases/download/pdfium-8193-1/pdfium-archives.json) · [B3 后续 §13.3](B3-followups-2026-12-06.md#133-下一步指令)

### 3.4 双构建契约

1. 扩展 Rust 和 Kotlin/JVM 执行器，以相应构建的宿主机 `libmkcore` 运行同一批 JSON。记录 Fake 全量结果和真实版跳过的 `fake_only` 数量，继续验证数字状态与 `retryable`、可选字段、取消和流终态。
2. 使用 §1 的确定性模型和模拟厂商。若现有用例与真实版有出入，记录 ID、预期及实测值，交编排者判断修领域实现还是修契约。
3. 导入 `crates/api/fixtures/pdf/sample.pdf`，核对 `passages.json` 的 `rects` 和 `display_rects`，记录坐标误差范围及取值理由。
4. `contract.yml` 对 PR 分别运行 Fake 和真实版。把同一提交的两份生成绑定互相比较，再与仓库 `bindings/` 比较。[现有契约格式](https://github.com/CHEN010615/mk-core/blob/95cced01c40d238063f81c183168cc6350e68a34/crates/api/contract/FORMAT.md)

### 3.5 构建和发布

1. **iOS**。`build-ios-release.sh` 构建 Fake 和启用 Metal 的真实版，分别覆盖真机与模拟器 arm64 切片。`Package.swift` 新增 `MKCore` product 和 `MKCoreNative` binary target，与 `MKCoreFake` 共用 Swift target `MKCore` 和 `mkcoreFFI`。单个 App target 只能选择一个 product。在 SwiftPM 声明 libc++、PDFium 和 Metal 所需的系统框架，用独立消费工程验收链接。
2. **Android**。沿用已锁定工具链及 `minSdk 34`，发布含 `arm64-v8a` 和 `x86_64` 的 `com.mineknowledge:core` AAR。对每个裁剪后的 `libmkcore.so` 核对符号、动态依赖和 16 KiB LOAD 对齐。核对 §3.1 的 verifier/JNI 初始化接线以及已发布 Maven 制品的依赖解析。验收范围是核心制品、双 ABI 的编译链接和打包。
3. **大小与许可**。每个真实版 Android ABI 的裁剪后 `.so`、每个 iOS 切片的链接增量分别检查 20 MiB 门槛。Fake 继续执行原 8 MiB 检查。发布说明记录各项字节数和计量方式，随 Release 附上 PDFium、第三方组件、llama.cpp、SQLite 等许可证及清单。
4. **Android 真实版 RC**　用户确认后触发 `release.yml`。从 Maven 解析已发布的 AAR，复核双 ABI 与 verifier 依赖。[架构发布规则](../../architecture.md#7-构建产物与版本) · [A6 流水线](A6-release-pipeline.md)

### 3.6 阶段 0：体积探针（B3e 全部完成之前就可以做）

真实版里的原生库加起来可能逼近 20 MiB 的限制：各 crate 单独测量的 Android 增量是 pdf 约 4.1 MB、embed 约 5.1～5.5 MB、index 约 1.35 MB，还有 `llm`（reqwest 加 rustls）和 `domain`。**不要等到全部接线完成才发现超限。** 现在就可以做：

1. 新增 `real` 特性，让 `crates/api` 链接 `mk-pdf`、`mk-embed`、`mk-index`、`mk-llm`、`mk-domain`，但**不改任何导出**：绑定必须和 Fake 版逐字节相同（`scripts/check-bindings.sh` 通过）。可以在 `real` 特性下加一个只在测试里引用的符号，保证这些库真的被链接进来。
2. 用 `scripts/build-ios-release.sh` 的思路（同一导出、同一 release 参数、`llvm-strip --strip-all`），测量 iOS 两个切片的链接增量和 Android 两个 ABI 的 `libmkcore.so` 大小，记录每个原生库各占多少。
3. 结果写进 PR 描述交给编排者。超过 20 MiB 或接近时，先报告，不要自行裁功能（architecture.md §11、README“体积”）。
4. 这一步的 PR 只含特性、脚本和体积测量，不含装配逻辑；装配留到正式的 B3f。

## 3.7 容易踩的坑

- 真实版和 Fake 版导出相同的 C 符号。一个 App target 只能链接其中一个；`MKCore` 和 `MKCoreFake` 两个 product 不能同时出现在一个 target 的依赖里。
- 真实版的静态库会带进 pdfium、llama.cpp、SQLite 的 C/C++ 代码。iOS 链接需要 `libc++`，在 `Package.swift` 里用 `linkerSettings` 声明，不要求 App 自己加。
- **不要为了让契约测试通过在 `api` 里补 `domain` 的行为。** `api` 只做装配和类型转换，行为问题交给 B3e 的负责方。
- Fake 版的现有测试和产物不能受影响：`cargo test -p mk-api`（默认特性）、Fake 版的发布流程照常通过。
- mk-core 是公开仓库，不要用 self-hosted runner，也不要在工作流里引用不存在的自架环境。

## 4. 完成标准

| 检查 | 证据 |
| --- | --- |
| 构建、lint 和依赖图 | 两种构建分别执行 `cargo test --locked -p mk-api` 和 `cargo clippy --locked -p mk-api --all-targets -- -D warnings`，真实版加 `--no-default-features --features real`。执行 `cargo fmt --all --check` 和 `python3 scripts/check-deps.py`。 |
| 契约与坐标 | 在 Fake 和真实版分别跑 `scripts/run-contract-rust.sh`、`scripts/run-contract-kotlin.sh`，记录用例数、跳过项和真实 PDF 坐标结果。 |
| 绑定 | `scripts/check-bindings.sh` 覆盖 Fake、真实版和仓库绑定的比较。 |
| 构建产物 | iOS 两切片、Android 双 ABI、16 KiB 对齐、动态依赖、体积和发布制品的消费验证均有可核对记录。 |
| iOS 消费与放行 | 编排者在 Mac 上按 `v0.3.0` 标签依赖 `MKCore`，在模拟器导入并检索示例 PDF。 |

## 5. 交接

按 [任务 README](README.md) 写 PR 说明，附 §1 的确认结果、实际使用的公共签名和状态转换、保留的防御写法及理由、实跑命令与结果、契约跳过项及待决项。记录资产标签与摘要、各切片和 ABI 字节数、原生库占用、iOS 链接设置、Android JNI/TLS 初始化及 verifier 依赖，以及 C1、B1、B2 的接续事项。
