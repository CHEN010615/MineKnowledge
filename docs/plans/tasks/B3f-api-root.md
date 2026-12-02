# B3f `api` 组合根：装配真实版 core 并发布

- 仓库：`mk-core`
- 分支：新建，例如 `feat/b3f-real-core`
- 依赖的接口：api-v0 全文（对外接口不变）；api-v0 §14.1（构建期切换）、§14.4（契约测试）；architecture.md §5.5、§7.1、§7.2、§11
- 共同约定：[README.md](README.md)，特别是“B3 真实 core 的共同约定”。本任务是组合根，范围和其他 B3 不同，见 §2
- **开工条件**：B3a～B3e 全部合并（B3e 三个里程碑都合并）；B5 给出了两个模型的下载地址、SHA-256 和文件大小；B3d 给出了 Android 证书校验的初始化要求
- 后续使用方：C1（端到端验证）、B1（iOS 的 `MineKnowledge` target）、B2（Android 的真实版 flavor）

## 0. 目标

1. `crates/api` 新增真实版：`open_core` 把 `pdf`、`embed`、`index`、`llm` 的实现装配进 `domain`，对外接口与 Fake 版逐字节相同（生成的绑定没有差异）。
2. A5 的契约用例在真实版上通过（除了 `fake_only` 的用例）。
3. 发布流水线增加真实版产物：SwiftPM product `MKCore`、Maven `com.mineknowledge:core`，每个 ABI 不超过 20 MB。

## 1. 开工前要确认的事

1. **构建特性的形状**：建议 `fake` 和 `real` 两个特性互斥，两个都开或都不开时用 `compile_error!` 报错；`default` 保持 `fake`，现有脚本不用改；真实版用 `--no-default-features --features real`，iOS 再加 `metal`（转发给 `mk-embed/metal`）。有更好的做法，开工前提出。
2. **版本号**：新增 product 和 Maven 制品不改接口，按 architecture.md §7.2 属于小版本。发布哪个版本号由编排者和用户决定，本任务只做到 `-rc` 预发布。
3. **测试用的模型和厂商**：契约用例里的模型下载、向量化和问答要有确定的结果。提出做法，例如：
   - 模型：用 B3b 测试用的小 GGUF，由测试里的本地 HTTP 服务提供下载；测试目录（模型描述的列表）指向它；
   - 问答：本地模拟厂商服务，按用例返回固定回答。整合仓库的 B4 用于端到端测试，`mk-core` 的契约测试不依赖整合仓库。

## 2. 范围

| 可改 | 不可改 |
|---|---|
| `crates/api/`（`src/`、`tests/`、`contract/` 的执行器）；`scripts/` 里的构建和发布脚本；`Package.swift`；`android/`；`.github/workflows/` 里的 `release.yml`、`contract.yml`、`ci.yml` 中与真实版有关的部分；根目录 `Cargo.toml` 的 profile | `ports`、`pdf`、`embed`、`index`、`llm`、`domain` 的源码；`crates/api/contract/cases/` 的用例内容；`bindings/` 的内容（必须没有差异） |

发现其他 crate 有问题，写给编排者，由对应负责方修，不在本任务里改。

## 3. 要做的事

### 3.1 装配

1. **入口校验**：`CoreConfig` 和 `DeviceProfile` 在 `open_core` 里转换成领域类型（AGENTS.md §3.2）：线程数、内存预算、批大小必须为正数，`data_dir`、`cache_dir` 必须是绝对路径。`CoreConfig.fake` 在真实版里忽略（api-v0 §2）。
2. **构造各实现**（参数都来自 `DeviceProfile` 和 `data_dir`，README“规则”第 6 条）：
   - `PdfiumExtractor`；
   - `LlamaEmbedderFactory`：线程数、批大小；
   - `SqliteIndexStore`：`data_dir` 下的索引数据库，读连接数和向量缓存上限由 `memory_budget_mb` 决定；
   - `HttpChatClient`、`HttpDownloader`：下载的临时文件放在 `cache_dir`；
   - 模型目录（§3.3）。
3. **同一个 `data_dir` 只能打开一次**：沿用现有的 `StorageLocked` 处理，真实版和 Fake 版共用。
4. **平台适配器**：用 App 传入的 UniFFI 适配器实现 `domain` 定义的适配器 trait。这里是跨语言边界，外部实现返回的错误在这里映射一次（AGENTS.md §3.1）。
5. **Android 证书校验的初始化**：按 B3d 的交接说明接入。如果需要 App 在 `open_core` 之前传入 `Context`，这是接口变更，先写提案（AGENTS.md §2.2），不要自己加导出函数。

### 3.2 类型转换

1. `domain` 的类型和错误转换成 api-v0 的类型和 `ErrorInfo`。每个字段一一对应，没有对应关系的停下来问。
2. **字符范围**：`domain` 用 Unicode 标量计数，api-v0 的字符范围（检索结果的 `highlights`、回答的 `citation_spans` 等）用 UTF-16 码元。转换只在这里做一次，写测试覆盖代理对字符（emoji、CJK 扩展 B 区汉字）。
3. `ErrorInfo.detail` 不放 API Key、文档正文、用户问题（api-v0 §1.6）。

### 3.3 模型目录

1. 把两个模型写成 core 的模型目录常量：`EmbeddingProfile` 的取值来自 B3b，下载地址、SHA-256、文件大小来自 B5；默认模型是 Qwen3-Embedding-0.6B（v1-scope.md）。
2. 写一个测试，检查目录里每个模型的 `model_sha256` 与 B5 记录的值相同、`max_tokens` 与 B3b 的验证结果相同。
3. 目录常量只在真实版里编译；Fake 版继续用 `fixtures/embedding_models.json`。

### 3.4 契约测试在真实版上运行

1. 契约执行器（Rust 和 Kotlin）增加真实版的运行方式：跳过 `fake_only` 的用例，其余全部运行。
2. 按 §1 第 3 项准备测试模型和模拟厂商。
3. 示例 PDF（`fixtures/pdf/sample.pdf`）在真实版上导入后，检索结果的 `rects` 和 `display_rects` 要与 `passages.json` 一致（误差范围在测试里写明，并说明为什么取这个值）。不一致时先判断是夹具错了还是 `pdf` 错了，报告给编排者。
4. 有的用例没有标 `fake_only`，但真实版做不到（例如依赖夹具里的固定数量），**不要自己改用例或加 `fake_only`**，列出来交给编排者，由 `api` 负责方决定。
5. `contract.yml` 在 PR 上跑 Fake 版和真实版两种。

### 3.5 发布

1. **iOS**：`build-ios-release.sh` 同时构建 `MKCoreFake.xcframework` 和 `MKCore.xcframework`（带 `metal` 特性）；`Package.swift` 新增 product `MKCore` 和二进制 target `MKCoreNative`，与 `MKCoreFake` 共用 Swift target `MKCore` 和 `mkcoreFFI`（api-v0 §14.1 的结构不变）。
2. **Android**：新增真实版的构建脚本（或给现有脚本加参数），发布 `com.mineknowledge:core`，同一个 AAR 里有 `arm64-v8a` 和 `x86_64`。B3d 要求的 Kotlin 组件按交接说明打包进来。
3. **体积**：真实版每个 Android ABI 的 `libmkcore.so`（裁剪后）、每个 iOS 切片链接后的增量，都不超过 20 MiB，超过时构建失败（与 Fake 版的 8 MiB 检查同一种写法）。发布说明里的体积表合并成一份，表头统一用中文。
4. **绑定一致**：在 `check-bindings.sh` 里增加一步：分别从 Fake 版和真实版生成绑定，两份必须逐字节相同。不同说明两个版本的导出不一致，不能发布。
5. **许可证**：pdfium（含第三方组件）、llama.cpp、SQLite 等的许可证文件随 Release 附件发布，列表写进发布说明。
6. 预发布：打一个 `-rc` 版本，跑通 `release.yml` 的全部任务，包括真实版的 Android 验收。正式版本由编排者在 C1 之后决定。

## 4. 容易踩的坑

- 真实版和 Fake 版导出相同的 C 符号。一个 App target 只能链接其中一个；`MKCore` 和 `MKCoreFake` 两个 product 不能同时出现在一个 target 的依赖里。
- 真实版的静态库会带进 pdfium、llama.cpp、SQLite 的 C/C++ 代码。iOS 链接时需要 `libc++`；在 `Package.swift` 里用 `linkerSettings` 声明，不要求 App 自己加。
- 不要为了让契约测试通过在 `api` 里补 `domain` 的行为。`api` 只做装配和类型转换，行为问题交给 B3e 的负责方。
- Fake 版的现有测试和产物不能受影响：`cargo test -p mk-api`（默认特性）、Fake 版的发布流程照常通过。

## 5. 完成标准

| 检查 | 方法 |
|---|---|
| Fake 版不受影响 | `cargo test -p mk-api`；`scripts/run-contract-rust.sh`、`scripts/run-contract-kotlin.sh` |
| 真实版测试 | `cargo test -p mk-api --no-default-features --features real` |
| 真实版契约 | Rust 和 Kotlin 两种执行器在真实版上通过，列出跳过的 `fake_only` 用例数 |
| 绑定 | `scripts/check-bindings.sh`，含 Fake 版和真实版的对比 |
| lint | 两种特性下 `cargo clippy -p mk-api --all-targets -- -D warnings` |
| 依赖图 | `python3 scripts/check-deps.py` |
| 体积 | 发布说明里的体积表，每项不超过 20 MiB |
| 发布 | `-rc` 版本的 `release.yml` 全部通过；编排者在 Mac 上按 tag 依赖 `MKCore`，在 iOS 模拟器上导入示例 PDF 并检索成功 |

## 6. 交接

除了 README 要求的内容，PR 描述里还要写：

- §1 三项的确认结果；
- `domain` 和 api-v0 的类型对应表中需要说明的地方；
- 真实版上跳过或交给编排者处理的契约用例；
- 每个 ABI、每个切片的体积，以及各原生库各占多少；
- App 接入真实版要做的事（B1、B2）：例如 Android 的证书校验初始化、iOS 的链接设置。
