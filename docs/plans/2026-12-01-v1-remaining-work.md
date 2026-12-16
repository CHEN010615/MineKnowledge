# v1 剩余任务与边界

**2026-12-17 修订**　Core `v0.3.0`、iOS 配置接入、B4 模拟服务及 iOS 端到端验收已交付。B4 尚缺检索评测集。Android 骨架、真实 AAR、真机补验和未发布的排序调整见[各工作区下一步任务](2026-12-16-next-tasks.md)。下文保留原阶段编号与历史记录。

**2026-12-15 修订**　M3 已合入。按[配置移交计划](2026-12-15-app-provider-config.md)先调整 Core 0.3.0 的 Fake、契约和 domain，再做 B3f。内置目录和密钥由 App 接手。下文早期进度为历史记录。

- 日期：2026-12-01
- 编排者：整合仓库 `MineKnowledge`
- 依赖的接口版本：api-v0（已冻结，对应 `mk-core` 0.1.x）
- 规则：所有任务遵守 [AGENTS.md](../../AGENTS.md)；完成后按 AGENTS.md §2.5 留交接说明，由编排者审核

## 0. 现状

| 项目 | 状态 |
|---|---|
| 文档 | architecture.md、v1-scope.md、api-v0.md 已定稿，暂存未提交 |
| `mk-core` 仓库 | 公开仓库 [CHEN010615/mk-core](https://github.com/CHEN010615/mk-core)，`main` 在 `aedd69d`（2026-12-10，版本 0.2.0）：A 系列（含 A9 Fake 取消向量化修正）、B3a～B3d、B3e M1～M2b、B5、`ports`、`api` 的数字状态码都已合并并验收；B3e 剩 M2c、M3；B3f 剩体积探针之后的装配。Release：`v0.2.0-rc.2`（Fake 版，2026-12-09）已发布并验证，`pdfium-8193-1`、`models-multilingual-e5-small-1` 已发布 |
| `crates/api` | api-v0 §2～§13 全部方法的 Fake 实现：入口集中校验（A2）；4 个场景、41 个错误码都能触发、`persist` 重启恢复、按完整字形框测量的 PDF 坐标夹具（A3）；38 项测试 |
| 发布 | `v0.1.0-rc.1` 已发布：SwiftPM product `MKCoreFake`、Maven `com.mineknowledge:core-fake`，编排者在 iOS 模拟器上按 tag 依赖验证通过，Android 由 CI 在模拟器上验证通过。正式 `0.1.0` 待用户确认 |
| 接口改动 | `FolderSource.open` 改名为 `open_file`（UniFFI 0.33 的 Swift 头文件转义问题），api-v0 §13 已同步，用户已确认；api-v0 §6.3 补充“`rects` 用完整字形框合并”，不改导出形状 |
| 工具链 | Mac：Rust 1.100.1、Xcode 27.1；没有 NDK |

## 1. 依赖顺序

```
A1 ──┬─> A2 ──> A3 ──> A5 ──> A8 ──┐
     ├─> A4 ───────────────────────┼─> B3（各真实 crate）──> C1
     └─> A6（生成 bindings/ 和 AAR 要等 A8）┴─> B1（iOS）、B2（Android）

A4 和 A5 互不依赖：A5 测的是对外接口（api crate 和生成的绑定），A4 是 core 内部的 trait。
两者在 B3f（真实版组合根）汇合：真实实现通过 A4 的一致性测试，组装后再通过 A5 的契约测试。
A7（整合仓库）独立，可最先做
B4、B5 只依赖文档，可随时开始
```

0.1.0 发布 = A1～A6、A8 完成。B 阶段对着 0.1.0 并行开发。

## 2. 任务清单

规模：S = 半天以内，M = 1～3 天，L = 3 天以上。规模 M、L 的建议交给其他智能体。

### 阶段 A：完成并发布 `mk-core` 0.1.0（Fake 版）

#### A1 `mk-core` 仓库基础设施（S）——已完成（公开仓库 CHEN010615/mk-core，CI 已跑通）

- **负责方**：编排者（可以由我做）
- **可改**：`mk-core` 根目录的 `AGENTS.md`、`.gitattributes`、`.gitignore`、`rust-toolchain.toml`、`CODEOWNERS`、`.github/workflows/ci.yml`、`scripts/check-deps.*`
- **不可改**：`crates/` 下的源码
- **内容**：
  1. 首次提交现有代码；建 GitHub 私有仓库（**需用户决定仓库名和所有者**）。
  2. `AGENTS.md` 引用整合仓库的规范，只补本仓库的命令。
  3. `rust-toolchain.toml` 锁定 Rust 版本（与 A7 的基线一致）。
  4. CI：`cargo fmt --check`、`cargo clippy -- -D warnings`、`cargo test`。
  5. 依赖图检查脚本：读 `cargo metadata`，出现 architecture.md §4.1 表以外的依赖时失败。
- **完成标准**：CI 在 GitHub 上跑通，并贴出运行链接；在本地故意加一条违规依赖时，检查脚本会失败。

#### A2 Fake 实现按 AGENTS.md §3 整改（M）——已完成（mk-core PR #1、#2 已合并）

- **负责方**：`mk-core / api` 的负责方
- **可改**：`crates/api/src/`、`crates/api/tests/`
- **不可改**：导出的类型、方法签名、错误码（也就是 api-v0 的形状）；改了任何导出项都属于接口变更，必须先走提案
- **背景**：Fake 是赶出来的，有 49 处 `unwrap_or*`、`let _ =`、`retain(.. is_ok())`、`into_inner()` 之类的写法，没有逐一核对是否符合“只在边界捕获错误”。
- **内容**：
  1. 入口参数集中校验（AGENTS.md §3.2）：`limit`、名称、URL、cursor 在 `api` 层转换成 newtype，内部代码不再重复检查。
  2. 逐处核对上面的写法。只保留能说出对应真实失败的那些，例如“流的接收方已释放”。其余的改成报错或 `expect("原因")`。
  3. 删除记录时，`data_dir` 里的文件删除失败要报 `Internal`，不能吞掉。
  4. 文件拆分：`services.rs` 超过 1500 行，按服务拆成模块。
- **完成标准**：`cargo clippy -- -D warnings` 和 `cargo test` 通过；交接说明里逐条列出保留的防御写法及理由；重新生成的 Swift 绑定与整改前没有差异，用 `diff` 证明。

#### A3 Fake 场景与夹具补全（L）——已完成（mk-core PR #3 已合并，任务说明见 [tasks/A3-fake-scenarios.md](tasks/A3-fake-scenarios.md)）

- **负责方**：`mk-core / api` 的负责方（与 A2 是同一方，A2 完成后再做）
- **可改**：`crates/api/src/`、`crates/api/fixtures/`（新建）、`crates/api/tests/`、`docs/fake-scenarios.md`（mk-core 仓库内，新建）
- **不可改**：导出的接口形状
- **内容**（api-v0 §14）：
  1. `errors` 场景：41 个错误码中，每个都有一种确定的触发方式，比如特定的文件名、问题文本或向量库名，并在场景说明里列成表。
  2. `large` 场景：补测分页，以及 2000 个文档时各列表接口的耗时。
  3. `persist`：状态写入 `data_dir`，重新打开后保留，可以用来测试任务恢复，比如 App 被终止后导入能否继续（api-v0 §3.2 第 3 条）。
  4. 示例 PDF：普通页、旋转 90 度的页、裁剪框原点不为 0 的页，以及跨多行的片段。夹具里的 `rects` 和 `display_rects` 必须和真实 PDF 上的文字位置一致，并说明这些坐标是怎么得到的。
  5. 夹具从代码里搬出来，改成数据文件（JSON 或 TOML），给 A5 复用。
- **完成标准**：每个错误码至少有一个测试能触发它；`persist` 有“关闭后重新打开”的测试；示例 PDF 的坐标要做成截图核对，把渲染出的页面和高亮矩形叠在一起，附在交接说明里。

#### A4 `ports` crate（L）——PR #6 实现忠实于 §15；评审发现 §15 本身有缺口，[ports 缺口提案](../proposals/2026-12-02-ports-gaps.md) 已批准（2026-12-02），A4 负责方已在 PR #6 里按 [tasks/A4-ports.md](tasks/A4-ports.md) §5 修改，编排者复审通过，2026-12-02 合并（`2e24e0b`）

- **负责方**：`mk-core / ports` 的负责方；`ports` 是共享接口，合并前需要编排者评审
- **可改**：`crates/ports/`（新建）、根目录 `Cargo.toml` 的 members
- **不可改**：`crates/api`；api-v0 §15 的 trait 形状。实现时发现必须改的地方，先提案
- **内容**：
  1. api-v0 §15 的全部 trait 和共享类型：`ByteSource`、`PdfExtractor`、`PdfDocument`、`Embedder`、`EmbedderFactory`、`IndexStore`、`ChatClient`、`CancelToken`。
  2. 每个 trait 都要有 Fake 实现。
  3. 每个 trait 都要有一致性测试套件。套件写成可复用的函数，参数是实现的构造器，这样 B3 的真实 crate 可以直接调用。
- **完成标准**：Fake 实现跑通全部套件；交接说明列出每个套件覆盖了哪些行为，至少包括取消、错误映射、`IndexStore` 按 `DocSet` 过滤、切换模型期间新旧两份向量并存。

#### A5 契约测试（M）——已完成（mk-core PR #4 已合并；`known_failure` 和 Kotlin 修补脚本由 A8 去掉，任务说明见 [tasks/A5-contract-tests.md](tasks/A5-contract-tests.md)）

- **负责方**：`mk-core / api` 的负责方
- **依赖**：A3 的夹具数据文件
- **可改**：`crates/api/contract/`（新建）、`crates/api/tests/`、CI 配置中契约测试的那一段
- **内容**（architecture.md §5.5 第 4 条，§3.4 第 2 条）：
  1. 契约用例写成数据文件，格式是“调用序列 → 期望事件序列”，覆盖正常流程、错误、取消和未知事件。
  2. 用 Rust 执行这些用例。
  3. 用 Kotlin 绑定在 JVM 上执行同一批用例，保证 Kotlin 绑定可用。
- **完成标准**：两种执行方式在 Fake 上都通过；CI 会运行它们。

#### A6 发布流水线（L）——已完成（mk-core PR #7、#8、#9 已合并，`v0.1.0-rc.1` 已发布并验收；正式 `0.1.0` 待用户确认）；任务说明见 [tasks/A6-release-pipeline.md](tasks/A6-release-pipeline.md)

- **负责方**：`mk-core` 的负责方
- **依赖**：A1；**需要用户提供**：GitHub 仓库、Maven（GitHub Packages）的发布权限、macOS runner 的额度
- **可改**：`scripts/`、`.github/workflows/release.yml`、`Package.swift`、`bindings/`、`android/`（新建，放 AAR 的 Gradle 发布配置）
- **不可改**：`crates/` 的源码
- **内容**（architecture.md §5.5 第 2 条，§7.1、§7.2）：
  1. iOS：`MKCore` 和 `MKCoreFake` 两个 XCFramework；`Package.swift` 提供两个 product，模块名相同，并用 `binaryTarget(url:checksum:)` 引用。0.1.0 只有 `MKCoreFake`。
  2. Android：用 `cargo-ndk` 构建 `arm64-v8a` 和 `x86_64` 两个 ABI 的 AAR，发布为 `com.mineknowledge:core-fake`。
  3. 生成的 Swift 和 Kotlin 绑定提交到 `bindings/`。CI 会重新生成并比对，出现破坏性差异但大版本号没变时失败。
  4. 每次构建记录各产物的体积，超过阈值时报警。阈值：Fake 版每个切片或 ABI 链接后不超过 8 MB；真实版按 §11 的标准，每个 ABI 不超过 20 MB。
  5. 打 tag 后发布 Release 附件和 SHA-256；已发布的版本不能覆盖。
- **完成标准**：`v0.1.0` 发布成功；在一个空的 SwiftPM 测试工程里按 tag 依赖 `MKCoreFake`，能编译并调用 `coreVersion()`；在一个空的 Gradle 工程里依赖 `core-fake`，同样能编译并调用。

#### A8 适配器改名与 JobStream 取消修复（S～M）——已完成（mk-core PR #5 已合并）；任务说明见 [tasks/A8-adapter-rename-and-jobstream-cancel.md](tasks/A8-adapter-rename-and-jobstream-cancel.md)

- **来源**：A5 验收时发现的两个问题。一是 UniFFI 生成的 Kotlin 绑定编译不过（`close()`、`message` 冲突）；二是 Fake 的 `JobStream.cancel()` 丢掉了已排队的事件
- **依据**：[提案](../proposals/2026-12-02-adapter-rename-for-kotlin.md)（已批准），api-v0 §13.1、§10.2 已修订
- **开工条件**：A5 已合并
- **阻塞**：A6 生成 `bindings/` 和构建 AAR

#### A7 整合仓库基线（S～M）——已完成，Android 一侧的版本待 Windows 机器确认

- **负责方**：编排者（S 部分可以由我做）
- **可改**：整合仓库的 `versions.lock`、`toolchain.md`（新建）、`.github/workflows/`、`scripts/check-tokens.*`、`.gitignore`
- **内容**（architecture.md §9 第 1 步，§7.1）：
  1. 工具链基线：Rust 版本、NDK 版本、Xcode 版本、JDK 版本、Gradle 版本。
  2. `versions.lock` 的初始版本。
  3. 令牌配置检查脚本，检查 `~/.netrc` 和 `~/.gradle/gradle.properties`，不打印令牌内容。
  4. `.gitignore` 增加 `.DS_Store`。
- **完成标准**：检查脚本在本机运行，并贴出结果。

### 阶段 B：并行开发（对着 0.1.0）

#### B1 `mk-app-ios`（L，拆成 B1a、B1b）——任务说明见 [tasks/B1-ios-app.md](tasks/B1-ios-app.md)（2026-12-07，以任务说明为准）

> 2026-12-08：B1a、B1b 已实现，PR #2（`feat/b1b-pages`，已包含 B1a）验收通过，合并前还要做 4 项修改（重试入口、提交规范和交接文件、稳定一个 UI 测试、排除 iCloud 备份），评估见 [PR #2 的合并前修订记录](https://github.com/CHEN010615/mk-app-ios/pull/2)。iCloud 备份：用户 2026-12-08 决定排除整个 `data_dir`。

- **负责方**：iOS 负责方，在 Mac 上开发
- **依赖**：A6 发布的 `MKCoreFake`。A6 完成前，可以按 architecture.md §7.3 用本地路径覆盖依赖先开工
- **可改**：只能改 `mk-app-ios` 仓库
- **不可改**：core 的任何代码。缺接口时去整合仓库提案
- **B1a 基础层**（M）：
  1. 工程和两个 App target：`MineKnowledge` 用真实版，`MineKnowledge Fake` 用 Fake 版（api-v0 §14.1）。
  2. 组合根。
  3. 5 个平台适配器，按 api-v0 §13.3 的 iOS 列实现。
  4. 把流对象包装成 `AsyncThrowingStream`（api-v0 §1.4：包装层终止时只释放流对象，不调用 `cancel`）。
  5. 前后台切换通知 core（api-v0 §10.3）。
  6. 统一处理状态码（status-codes.md），每个状态码对应一条文案，不认识的状态码按回退规则用通用文案。
- **B1b 页面**（L）：v1-scope §6.3 第 1、2、4 条列出的全部页面，包括用 PDFKit 打开 PDF 并高亮片段。
- **完成标准**：
  - Fake target 在模拟器上能走完 v1-scope §4 的全部流程，每个流程附截图或录屏。
  - `errors` 场景下每个失败状态码都有对应文案。
  - 页面模块不能引用 core 的具体实现（architecture.md §5.5 第 1 条），由构建期约束保证。

#### B2 `mk-app-android` 骨架（M）——任务说明见 [tasks/B2-android-skeleton.md](tasks/B2-android-skeleton.md)（2026-12-07，以任务说明为准：只建 `fake` flavor，`real` flavor 等真实版 core 发布后再加）

- **负责方**：Android 负责方，在 Windows 上开发
- **依赖**：A6 发布的 `core-fake` AAR
- **可改**：只能改 `mk-app-android` 仓库
- **内容**（v1-scope §6.4）：
  1. Gradle 工程，`minSdk = 34`；两个 product flavor，分别依赖 `core` 和 `core-fake`。
  2. 组合根。
  3. 5 个适配器的占位实现，以及每个适配器在 Android 上的实现说明（api-v0 §13.3 Android 列）。
  4. PdfRenderer 高亮方案的说明。
  5. CI 能编译通过。
- **完成标准**：CI 通过；Fake flavor 能启动，并调用一次 `open_core` 和 `list_documents`。

#### B3 真实 core（L，按 crate 拆给不同负责方）

- **负责方**：每个 crate 一个负责方，在 Windows（WSL2）上开发
- **依赖**：A4 的 `ports` 和一致性测试套件（含缺口提案的修改）
- **状态**（2026-12-02）：开工条件已满足（A4 已合并，空骨架已由 mk-core PR #10 合并）；B3a～B3e 交给其他智能体，B3f 等 B3a～B3e 合并和 B5 完成
- **共同约定**：[tasks/README.md](tasks/README.md)“B3 真实 core 的共同约定”：开工条件、可改范围、平台验证、体积
- **共同边界**：
  - 只能改自己的 crate 目录。
  - 实现 crate 只依赖 `ports`，互相之间不依赖（architecture.md §4.2）。
  - 只公开实现 trait 的那个类型。
- **完成标准**：真实实现跑通对应 trait 的一致性测试套件；依赖图检查通过。

| 子任务 | crate | 内容 | 需要先定的 |
|---|---|---|---|
| [B3a](tasks/B3a-pdf.md) | `pdf` | 用 pdfium 实现 `PdfExtractor`；识别加密、损坏、没有文字层；字符框用完整字形框（`FPDFText_GetLooseCharBox`），与 A3 的夹具一致 | pdfium 预编译库的来源和版本；绑定方式；pdfium 生成字符的处理规则 |
| [B3b](tasks/B3b-embed.md) | `embed` | 用 llama.cpp 实现 `Embedder`、`EmbedderFactory`；iOS 用 Metal 后端，Android 用 CPU 后端；给出两个模型的 `EmbeddingProfile` 并对照参考向量验证 | llama.cpp 版本；绑定方式；测试用的两个 GGUF |
| [B3c](tasks/B3c-index.md) | `index` | 用 SQLite 实现 `IndexStore`：FTS5（中文用 trigram）、int8 向量、按 `DocSet` 过滤、新旧两份向量并存；20 万分块的规模测试 | int8 量化方案（architecture.md §6 的措辞有歧义） |
| [B3d](tasks/B3d-llm.md) | `llm` | 用 reqwest 实现 `ChatClient`：OpenAI 和 Anthropic 两种格式、SSE、错误映射到 §12 的错误码、超时；实现 `Downloader`（缺口提案第 9 条） | Android 上 rustls-platform-verifier 的初始化要求 |
| [B3e](tasks/B3e-domain.md) | `domain` | 导入流程、分块（不跨页）、两条任务队列、RRF、对话与滑动窗口、引用规范化、历史；只用 `ports` 的 Fake 做测试；分 M1～M3 三个 PR | 分块参数、检索参数、查询超长的处理、对话参数和系统提示、引用格式（v1-scope §8 留给实现的项，负责方提方案，用户拍板） |
| [B3f](tasks/B3f-api-root.md) | `api` 组合根 | 把真实实现装配进 `domain`，用构建特性在两套实现之间切换；契约测试在真实版上也要通过；发布 `MKCore` 和 `core`，每个 ABI 不超过 20 MB | 依赖 B3a～B3e、B5；构建特性的形状；测试用的模型和厂商 |

#### B4 整合仓库测试设施（M）

- **负责方**：编排者，或交给智能体
- **可改**：整合仓库的 `mock-vendor/`、`e2e/`、`eval/`（均为新建）
- **内容**（v1-scope §6.5）：
  1. 模拟厂商服务：同时模拟 OpenAI 和 Anthropic 两种格式，能按脚本返回流式回答、错误和 429 限流。
  2. 端到端用例脚本。
  3. 中英文检索评测集，格式是“问题 → 应命中的片段”。
- **完成标准**：模拟服务有自测；评测集的格式写成文档，至少有 50 条用例。

#### B5 模型托管与转换（M）

- **负责方**：`mk-core / embed` 的负责方，或单独的智能体
- **托管位置（已确认，2026-12-06）**：`mk-core` 的 Release 附件（公开仓库，匿名可下载）；上传由用户确认后执行（architecture.md §7.1）
- **内容**：
  1. 转换 multilingual-e5-small 的 GGUF。
  2. 按 architecture.md §11 做“模型转换一致性”验证，分两层：正常文本（真实 PDF 分块形状的样本）：产品后端（iPhone Metal）逐条余弦不低于 0.999，其他后端平均不低于 0.999 且最低不低于 0.998；边缘输入（组合附加符号、纯空白、空串、尾随空格）不设数值门槛，已知偏差记录在模型说明里（2026-12-07 修订）。
  3. 记录两个模型的下载地址和 SHA-256。
- **完成标准**：附上验证脚本和结果；模型描述里的地址能匿名下载。

### 阶段 C：切换到真实实现

#### C1 端到端验证（M）

- iOS 改为依赖真实版 core，整合仓库跑端到端测试，然后更新 `versions.lock`。
- 按 architecture.md §11 在真机上测量，测量结果记入文档。

## 3. 需要用户决定的事项

| 事项 | 影响的任务 |
|---|---|
| GitHub 仓库的所有者和仓库名，以及是否私有（文档默认私有） | A1、A6 |
| GitHub Packages 发布权限、macOS runner 额度 | A6 |
| multilingual-e5-small 的 GGUF 托管地址：已确认放在 `mk-core` 的 Release 附件（2026-12-06） | B5 |
| 系统提示等（B3e §1 的表）：由 B3e 负责方提出方案，用户拍板。分块参数已确认（2026-12-06） | B3e |
| pdfium 来源和生成字符的处理规则：都已确认（2026-12-06）。来源是自建静态库，版本 `chromium/8193` | B3a |
| llama.cpp 版本、绑定方式 | B3b |
| int8 量化方案：已确认每个向量一个缩放系数（2026-12-06） | B3c |
| 部分页面导入：第一版不做，单页失败时整份文件不导入（2026-12-06） | B3e |
| Android 真机基准测试：第一版没有真机，推迟，何时进行另定（2026-12-06） | C1 |
| 正式发布 `0.1.0` | A6 |

## 4. 审核方式

每个任务结束时，负责方提交 PR，并在 PR 描述里写交接说明（AGENTS.md §2.5）。编排者审核时检查：

1. 改动是否只在“可改”的范围内。
2. 交接说明里贴出的验证命令，编排者会在本机重跑一遍。
3. 是否改动了接口形状：对比 `bindings/` 的差异，以及与 api-v0 的一致性。
4. 是否符合 AGENTS.md §3：用 §3.6 的关键词扫一遍改动，每处防御写法都要能说出它处理的是哪种真实失败。
