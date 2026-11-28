# 模块划分与代码仓库方案（从零搭建）

- 日期：2026-11-24，2026-11-29 修订（改为立即拆仓，8 个仓库）
- 状态：提议
- 前提：本文不参考旧项目的实现，按从零搭建设计。旧项目归档在 `MineKnowledge-legacy`。

## 1. 背景与目标

产品：Android 与 iOS 原生的个人知识库应用。用户导入 PDF，在设备上建立本地向量与词法索引，生成模型使用用户自带 Key 的云端 API。

硬约束：**单台机器无法完成整个项目的开发。** 现有两台机器：

| 机器 | 系统 | 内存 | 能构建 |
|---|---|---|---|
| A（当前） | macOS | 待确认 | iOS 与 Android |
| B | Windows 10 | 32 GB | Android；iOS 产物不能构建 |

目标：

1. **各模块之间只通过约定的接口通信，模块之间互为黑盒**：只知道调用方式，不知道实现。
2. **页面的非功能修改不需要改契约和下层模块。**
3. **每个仓库技术栈单一，工具链最小，能在任意一台机器上独立开发、构建和测试**；最后由整合仓库把各仓库的发布产物组装成完整产品。

## 2. 关键结论

| 问题 | 结论 |
|---|---|
| “UI / 接口层 / 向量库”三层够不够 | 不够。缺少承载业务编排的 core，接口层要拆成“契约”和“core 实现”。 |
| “UI 修改零影响”能不能成立 | 对纯表现层变化成立。需要新信息的改动算功能变动，必然改契约。 |
| 模块之间怎么通信 | 进程内调用，不起本地服务。UI 与 core 之间走契约（ADR-0001），core 与叶子库之间走 C ABI。 |
| 能不能现在就拆成多仓库 | **能，而且应该现在拆。** 硬件无法在一台机器上装下全部工具链，拆仓是硬需求。前提：仓库之间只依赖发布好的二进制产物，不用 git submodule 拼源码；先冻结接口再并行开发。 |
| 拆仓解决了什么、没解决什么 | 解决：每台机器只装自己仓库的工具链。没解决：跨仓功能要多个 PR 协调；iOS 产物只能在 Mac 上构建。 |

## 3. 仓库与模块划分

### 3.1 8 个仓库

| 仓库 | 职责 | 对外暴露 | 开发机需要 |
|---|---|---|---|
| `mk-pdf` | PDF 文本提取：分页文本、字符偏移、文字坐标 | C ABI | CMake + C++ 工具链，pdfium |
| `mk-embed` | 向量转换：加载模型、计算 token 数、批量生成向量 | C ABI | CMake + C++，llama.cpp |
| `mk-index` | 向量与词法索引的存储和检索 | C ABI | CMake + C++，SQLite |
| `mk-contract` | UI 与 core 之间的契约（`.proto`）、Fake、测试夹具 | 生成的 Kotlin / Swift 包 | buf + protoc 插件 |
| `mk-core` | 业务编排：导入流程、分块、检索融合、RAG、调用云端模型、隐私判定、会话、元数据存储 | 实现契约，产出 AAR 和 XCFramework | Rust + NDK（iOS 版本需要 Mac 上的 Xcode） |
| `mk-app-android` | Android UI 与平台适配（文件、密钥、后台任务） | APK | Android Studio + 模拟器 |
| `mk-app-ios` | iOS UI 与平台适配 | IPA | Xcode + 模拟器（必须是 Mac） |
| `MineKnowledge` | 整合：锁定版本组合、组装、端到端测试、签名发布、工具链基线、跨仓文档与 ADR | 最终产品 | 只需要组装工具链，不编译原生代码 |

`mk-pdf`、`mk-embed`、`mk-index` 称为**叶子库**：不依赖任何其他仓库。

### 3.2 依赖方向

```
mk-app-ios / mk-app-android ──契约──▶ mk-core ──C ABI──▶ mk-pdf / mk-embed / mk-index
MineKnowledge：锁定以上所有仓库的版本，组装、测试、发布
```

规则：

1. 两个 App 的页面代码编译期只依赖 `mk-contract`。组合根是唯一例外：它把 `mk-core` 和本端平台适配器装配成契约接口交给 UI。
2. **两个 App 只能看到 `mk-core` 这一个产物。** core 构建时把三个叶子库静态链接进去，App 不知道叶子库的存在，叶子库的替换和升级不要求 App 改动。
3. 叶子库之间互不依赖。向量只在 core 进程内的原生内存里，从 `mk-embed` 传到 `mk-index`，不经过 Kotlin 或 Swift。
4. 平台适配器的**接口**定义在 core，**实现**放在各 App 仓库的独立非 UI 模块里，由组合根注入。

### 3.3 叶子库的接口草案

```c
// mk-pdf：不接收文件路径，由调用方提供读取回调，文件权限问题留在调用方
pdf_open(read_cb, ctx, size, &doc);
pdf_page_count(doc);
pdf_extract_page(doc, page, &result);   // 文本片段 + 字符偏移 + PDF 坐标系中的文字框
pdf_extractor_version();                // 提取规则带版本号，影响分块
pdf_cancel(request_id);  pdf_close(doc);

// mk-embed
embed_load(model_path, &model);
embed_profile(model, &profile);         // 模型标识、SHA-256、维度、最大 token 数、版本
embed_count_tokens(model, text);        // 供 core 按 token 分块
embed_batch(model, texts, n, out_vectors, request_id);
embed_cancel(request_id);

// mk-index
index_open(dir, profile, &idx);         // profile 不一致时返回错误，由 core 决定重建
index_upsert(idx, items);               // id、文本、向量、元数据
index_delete(idx, ids);
index_search_vector(idx, vector, k, filter);
index_search_lexical(idx, query, k, filter);
index_format_version();
```

PDF 页面的渲染和高亮不放在 `mk-pdf` 里，由 UI 用 PDFKit / PdfRenderer 完成，使用 `mk-pdf` 返回的坐标。以上只用来说明粒度，正式头文件在冻结接口阶段评审。

### 3.4 叶子库的统一规则

1. **只暴露 C ABI**：不传 C++ 类型，不向外抛异常；内存由谁分配、谁释放写清楚；线程安全规则写进头文件。
2. **接口带版本**：头文件按语义版本管理，CI 用 ABI 检查工具拦截破坏性变更。
3. **每次发布交付五样东西**：头文件、预编译库（Android arm64-v8a 和 x86_64、iOS 真机和模拟器）、Fake 库、一致性测试套件、变更日志。
4. **一致性测试同时跑在 Fake 和真实实现上**，保证两者行为一致，调用方用 Fake 开发时才不会被误导。
5. **遵守整合仓库规定的工具链基线**：统一的 NDK 版本、`c++_shared`、Android 最低 SDK、iOS 最低版本。多个原生库链接进同一个产物时，C++ 运行时不一致和符号重复是最常见的问题。
6. 版本化规则（索引格式、提取规则、Embedding Profile 等）变化必须提升版本号；影响已存数据的变化不能原地修改。

## 4. 契约设计（mk-contract）

### 4.1 原则

| 原则 | 说明 |
|---|---|
| 按用例设计，不按页面设计 | 用 `importDocument`、`ask`、`listDocuments`，不用 `getHomeScreenData`。 |
| 返回的数据一开始就给足 | 例如引用一开始就带上 docId、页码、字符偏移、片段、分数。 |
| 长任务统一成事件流 | 导入、回答、重建索引都是 `Stream<Event>`，进度、完成、错误、取消语义统一。 |
| 错误用类型化错误码 | UI 按错误码决定文案，改文案不改契约。 |
| 不泄漏平台类型 | 契约中不出现文件路径、URL 对象、平台图片类型。文件以不透明句柄传入。 |
| 取消要传到底 | 每个流都能取消，取消要一路传到网络请求和叶子库的推理、扫描。 |
| 向前兼容 | UI 必须忽略未知的枚举值、事件类型和字段。 |

### 4.2 “非功能变动”的判定

| 改动 | 类别 | 契约是否变化 |
|---|---|---|
| 布局、样式、动效、图标、文案 | 非功能 | 否 |
| 在已有数据范围内调整导航和交互流程 | 非功能 | 否 |
| 展示契约已返回但之前未使用的字段 | 非功能 | 否 |
| 需要契约尚未提供的信息（新字段、新排序、新过滤条件） | 功能 | 是 |
| 新增用户操作（新用例） | 功能 | 是 |

### 4.3 第一版契约草案（示意）

```
LibraryService
  importDocument(handle: FileHandle) -> Stream<ImportEvent>
  listDocuments(query: DocumentQuery, page: PageRequest) -> Page<DocumentSummary>
  deleteDocument(id)
  observeLibrary() -> Stream<LibraryChange>

AskService
  ask(question, scope: AskScope) -> Stream<AnswerEvent>
      AnswerEvent = Token(text) | Citation(docId, page, charRange, snippet, score)
                  | Done(usage) | Failed(error)
  cancel(requestId)

SettingsService
  setProviderKey(provider, key)
  testProvider(provider) -> ProviderStatus

JobService
  observeJobs() -> Stream<JobStatus>      // 索引重建、迁移等后台任务

AppError
  code: ErrorCode  /  retryable: Bool  /  sanitizedDetail: String（只放脱敏信息）
```

契约按 ADR-0001 在 `.proto` 中正式定义，这里只用来说明粒度。

## 5. 如何保证“UI 修改零影响”

1. **构建期依赖约束**：App 页面模块（组合根除外）引用 core 或叶子库的实现时，编译失败。
2. **契约变更检测**：CI 对契约运行 `buf breaking`。UI 的 PR 如果改动了契约，自动标出走评审。
3. **Fake 实现**：App 必须能完全基于契约的 Fake 开发和测试；core 必须能完全基于叶子库的 Fake 开发和测试。
4. **契约测试和一致性测试**：core 通过契约测试套件，叶子库通过各自的一致性测试套件，保证替换实现时语义不变。

## 6. 技术选型

| 仓库 | 选型 | 依据 |
|---|---|---|
| `mk-contract` | Protobuf + buf，core 对外只暴露 4 个 C 函数的消息桥 | ADR-0001 |
| `mk-core` | Rust | ADR-0002 |
| `mk-pdf` | C++17 + pdfium，对外 C ABI | ADR-0002、ADR-0003 |
| `mk-embed` | C++17 + llama.cpp（GGUF），对外 C ABI | ADR-0003 |
| `mk-index` | C++17 + SQLite（FTS5），向量全量扫描，对外 C ABI | ADR-0003 |
| `mk-app-ios` / `mk-app-android` | Swift / SwiftUI；Kotlin / Jetpack Compose | 各端原生 |
| 产物托管 | GitHub Packages（Maven）+ GitHub Releases | ADR-0004 |
| 拆仓决策 | 立即拆仓；阈值用于判断是否合并回去 | ADR-0005 |

## 7. 版本与发布

1. 三个叶子库和 `mk-contract` 互不依赖，可以分别独立发布。
2. `mk-core` 依赖这四者的指定版本，发布 AAR 和 XCFramework。
3. 两个 App 在各自仓库锁定 `mk-contract` 和 `mk-core` 的版本，**可以各自独立升级**，但最多落后一个小版本。
4. 整合仓库在任意子仓库发版后生成候选 `versions.lock`，端到端测试通过才合入。

契约版本规则：新增可选字段、新增事件类型、新增用例算小版本；删除或改变语义算大版本。大版本变更必须先在整合仓库提交提案。

### 每类变更涉及的仓库

| 变更 | 涉及仓库 | 评估 |
|---|---|---|
| 页面的非功能修改 | 一个 App 仓库 | 拆仓最大的收益 |
| 换 PDF 解析、Embedding 模型或索引算法 | 对应叶子库，可能加 core（迁移） | 可控 |
| core 内部重构 | core | 可控 |
| 新增功能 | 契约 → core（可能加叶子库）→ 两个 App → 整合仓库 | 4～5 个 PR，需按顺序发布 |
| 跨层 bug | 先定位层，再取符号和源码 | 调试成本上升 |

## 8. 两台机器的分工

原则：iOS 相关仓库放在 Mac；两个 App 都要跑模拟器，最吃内存，尽量分到两台机器上；叶子库的构建主要吃 CPU，靠 Fake 在桌面上就能完成测试。

| 机器 | 仓库 |
|---|---|
| Mac | `mk-app-ios`、`mk-contract`、`MineKnowledge`（整合） |
| Windows 10（32 GB） | `mk-app-android`、`mk-core`、`mk-pdf`、`mk-embed`、`mk-index` |

- **正式产物都由 CI 构建和发布，不从本地机器发布。** 叶子库和 core 的 iOS 版本由 CI 的 macOS 环境构建；可以用 GitHub 托管的 macOS（私有仓库按 10 倍计分钟），或者把那台 Mac 注册成自托管 CI 机器。
- Windows 上的原生库和 core 放在 WSL2（Ubuntu）里开发，仓库放在 WSL 的文件系统里，不放 `/mnt/c`。Android Studio 和模拟器装在 Windows 本机，真机调试用 Windows 的 adb。
- 每个仓库都加 `.gitattributes`（`* text=auto eol=lf`），开启 `core.longpaths`。
- Windows 10 已停止安全更新，这台机器会存放 GitHub 令牌和 API Key，条件允许时建议升级到 Windows 11。
- Mac 的内存待确认：它要同时开 Xcode、iOS 模拟器，还要承担发布时的 iOS 构建。

## 9. 开发顺序：先定接口，再并行开发

1. 建整合仓库：工具链基线、仓库清单、`versions.lock`。
2. **冻结三个叶子库的 v0 接口和 `mk-contract` 的 v0**，先发布只含头文件、Fake 和一致性测试的 0.1 版本。这一步要花足够时间。
3. 两台机器并行开发：叶子库对着一致性测试实现；core 对着叶子库的 Fake 开发；两个 App 对着契约的 Fake 开发。
4. 在 `versions.lock` 里逐个把 Fake 换成真实版本，跑端到端测试。

## 10. 智能体分工

- 每个仓库由一个智能体或一个人负责，上下文只包括本仓库和所依赖的接口产物。
- 单个智能体看不到端到端效果，只能靠 Fake 和一致性测试判断对错，所以这些测试套件的质量决定了分工能不能成立。
- 跨仓功能由整合仓库的编排者（人或智能体）负责：拆任务、定发布顺序、跑集成验证。跨仓任务计划放在整合仓库。
- 智能体不得修改不属于自己的仓库。需要改接口时提交提案，不直接修改。

## 11. 跨仓开发与调试

1. **本地联调**：Gradle `includeBuild`、SPM 本地包覆盖、CMake 本地路径，开发时临时用源码替换产物。
2. **调试符号**：叶子库和 core 的发布产物附带调试符号。
3. **日志贯通**：跨层日志使用统一的请求关联 ID。日志脱敏：不记录 API Key、请求头、文档正文、用户问题和工具原始结果。

## 12. 风险与应对

| 风险 | 应对 |
|---|---|
| 早期接口频繁变动，跨仓改动多 | 冻结 v0 阶段投入足够时间；改接口先提提案，不直接改 |
| Fake 和真实实现行为不一致 | 两者跑同一套一致性测试 |
| 原生库链接冲突 | 统一工具链基线；只有 core 一个产物负责链接所有叶子库 |
| core 开发时无法单步进入叶子库调试 | 发布时附带调试符号；跨库日志带关联 ID |
| 8 个仓库各有一套 CI，维护量大 | 共用整合仓库里的 CI 模板；负担太重时，`mk-embed` 和 `mk-index` 可以合并 |
| 契约退化为按页面设计 | 坚持按用例命名；新增接口必须说明服务哪个用例 |
| 两个 App 锁定的 core 版本长期分叉 | 整合仓库定期报告版本差异；最多落后一个小版本 |

## 13. 相关 ADR

状态均为“提议”，待确认：

| 事项 | ADR | 提议结论 |
|---|---|---|
| 契约格式和代码生成 | [ADR-0001](greenfield-adr/0001-contract-format-and-codegen.md) | Protobuf + buf；core 只暴露 4 个函数的 FFI 消息桥 |
| core 的语言 | [ADR-0002](greenfield-adr/0002-core-language.md) | Rust；PDF 提取交给 `mk-pdf`，core 静态链接叶子库 |
| 叶子库的语言、运行时与存储 | [ADR-0003](greenfield-adr/0003-engine-language-and-runtime.md) | C++17；`mk-embed` 用 llama.cpp，`mk-index` 用 SQLite，`mk-pdf` 用 pdfium |
| 产物托管 | [ADR-0004](greenfield-adr/0004-artifact-hosting.md) | GitHub Packages（Maven）+ GitHub Releases |
| 仓库拆分与合并回退 | [ADR-0005](greenfield-adr/0005-repository-split-thresholds.md) | 立即拆仓；用度量指标判断何时合并回去 |

## 14. 待决定事项

1. Mac 的内存，以及 iOS 构建放在本机还是 CI 的 macOS 环境。
2. 三个叶子库 v0 接口的冻结评审。
3. `mk-embed` 默认模型的选择（原型阶段的基准测试）。
4. 是否把 `mk-embed` 和 `mk-index` 合并成一个仓库，以降低维护量。
