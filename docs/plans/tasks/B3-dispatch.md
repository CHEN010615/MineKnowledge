# B3a～B3e 交办说明（给执行任务的智能体）

本文是交给执行 B3a～B3e 的智能体的工作流程。每个智能体读“共同部分”和自己那一节，再读自己的任务说明。任务说明写“做什么”，本文写“按什么顺序做、什么时候停下来、交出什么”。

交办时给智能体的话（把 `<任务>` 换成 B3a～B3e）：

> 你负责 MineKnowledge 的 `<任务>`。先读 MineKnowledge 仓库的 `docs/plans/tasks/B3-dispatch.md`（共同部分和 `<任务>` 一节），按里面的阶段执行。阶段 1 结束后停下，等编排者确认再写实现代码。

## 共同部分

### 0. 仓库和必读文档

| 仓库 | 用途 | 权限 |
|---|---|---|
| [CHEN010615/mk-core](https://github.com/CHEN010615/mk-core)（公开） | 写代码、提 PR | 读写 |
| [CHEN010615/MineKnowledge](https://github.com/CHEN010615/MineKnowledge)（私有） | 设计文档和任务说明 | 只读，不提交 |

开工前按顺序读完：

1. MineKnowledge 的 `AGENTS.md`（全部，特别是 §1 归属、§2 协作流程、§3 不写防御性代码），以及 mk-core 根目录的 `AGENTS.md`。
2. `docs/plans/tasks/README.md` 的“B3 真实 core 的共同约定”：开工条件、可改范围、规则、平台验证、体积。
3. 自己的任务说明（见下面各节）。
4. 任务说明“依赖的接口”一行列出的文档：`docs/api-v0.md` §15（`ports`）和 §12（错误码）、`docs/proposals/2026-12-02-ports-gaps.md`、`docs/architecture.md` 的相关小节。
5. mk-core `main` 上的 `crates/ports`：trait 的注释、`fake/`、`conformance/`。**文档和代码不一致时以代码为准，并把不一致报告给编排者。**
6. `docs/toolchain.md`：Rust、NDK r28c、cargo-ndk 等版本。

### 1. 工作区

1. 从最新的 `origin/main` 新建自己的 worktree 和分支（分支名见各节），不在别人的检出目录里切换分支。
2. 只改任务说明“范围”表里允许的地方：自己的 `crates/<名称>/`、新增的 `.github/workflows/<名称>.yml`、`Cargo.lock` 里自己的依赖带来的变化。`ports`、`api`、根目录 `Cargo.toml`、`scripts/`、已有工作流、`bindings/` 都不改；确实需要改的，写进交接说明交给编排者。
3. 骨架的 `Cargo.toml` 没有声明依赖。开工时自己加上 `mk-ports = { path = "../ports" }`，dev-dependency 里的 `mk-ports` 开启 `testing` 特性（一致性套件和 Fake 都在这个特性下）。
4. `Cargo.lock` 冲突时 rebase 到最新 `main` 后重新 `cargo build` 生成，不手工合并。

### 2. 阶段

#### 阶段 1：开工确认（不写实现代码）

1. 读完 §0 的文档。
2. 回答任务说明 §1“开工前要确认的事”的每一项，写成一份**确认稿**：每项给出建议、理由和备选，需要验证的给出验证结果（例如下载预编译库确认有静态版本、写一个小程序确认某个 API 可用）。探索用的代码不提交。
3. 列出读文档时发现的问题：文档之间或文档和 `ports` 代码之间的矛盾、说不清楚的地方。
4. 把确认稿交给编排者（开一个 draft PR，写在描述里；或直接回复），然后**停下来等确认**。用户拍板的事项由编排者转达。

可以和确认并行做的：建 crate 的目录结构、写 `.github/workflows/<名称>.yml`、把一致性套件接进 `tests/`（此时会失败）。不依赖待确认事项的部分以各节为准。

#### 阶段 2：实现

1. 先把一致性套件接进 `tests/`，让它失败，再写实现让它通过。
2. 再写任务说明要求的本 crate 测试。
3. **套件失败时修实现，不改套件。** 认为套件写错了，停下来告诉编排者，附上复现方法。
4. 实现中发现需要接口里没有的东西（新字段、新错误、新方法），停下来，按 AGENTS.md §2.2 交给编排者写提案，不在代码里预先实现。

#### 阶段 3：自验

把任务说明“完成标准”表里的每一条命令在本机实际运行一遍，记下命令和结果。没运行的写“未验证”和原因，不写“应该能通过”。另外：

- 按 AGENTS.md §3.6 的关键词（`catch`、`unwrap_or`、`.ok()`、`let _ =`、`continue`、`fallback`、`retry` 等）检查自己的改动，每处保留的写明它处理的是哪一种真实失败。
- `cargo fmt --all --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace` 在整个工作区上也要通过（CI 的 `ci.yml` 会跑）。

#### 阶段 4：交接

1. PR 描述按 `README.md`“交接”和任务说明“交接”一节写全：做了什么、改了哪些文件、阶段 3 的命令和结果、没做完和没验证的、需要别人跟进的。
2. 推送后确认 PR 上的 CI 全部通过。
3. 通知编排者验收。**不自己合并**；编排者验收、用户确认后合并。
4. 验收提出的修改在同一个分支上继续提交。

### 3. 规则提醒（最容易出错的几条）

| 规则 | 出处 |
|---|---|
| 错误只在边界（外部库、文件、网络）映射一次成 `PortError`，内部不捕获再包装，不吞错误，不把失败变成空结果 | AGENTS.md §3.1、§3.4 |
| 不写没有要求的兼容、开关、扩展点；不加 `#[allow(...)]`、`--no-verify`、`|| true` | AGENTS.md §2.4、§3.3 |
| 只公开实现 trait 的类型和它的构造参数类型；线程数、批大小、内存预算从构造参数传入，不写死 | README“规则”第 2、6 条 |
| 实现 crate 只依赖 `mk-ports` 和外部库，彼此不依赖，也不依赖 `domain` | architecture.md §4.2 |
| 不按平台写条件编译（只有 `embed` 可以按构建特性选择后端） | README“规则”第 5 条 |
| 提交信息用 `类型: 说明`，一个提交只做一件事；用 GitHub 的 noreply 邮箱提交，不暴露个人邮箱 | AGENTS.md §2.6 |
| mk-core 是公开仓库：API Key、令牌、个人信息、模型文件、预编译库不进仓库、不进日志和 PR 描述 | AGENTS.md §2.6、architecture.md §7.1 |
| iOS 由编排者在 Mac 上验证；你负责 Linux 测试和 Android 交叉编译，交接说明写清 iOS 的构建方式 | README“平台验证” |

## B3a `pdf`

- 任务说明：[B3a-pdf.md](B3a-pdf.md)；分支 `feat/b3a-pdf`
- **阶段 1 要确认**（§1）：
  1. pdfium 预编译库的来源和 release 编号，确认 iOS 真机、iOS 模拟器、Android 两个 ABI、Linux 都有**静态库**；许可证清单。（用户拍板）
  2. 绑定方式：`pdfium-render` 的静态链接特性，还是自己 `bindgen`；确认能用 `FPDF_LoadCustomDocument` 从 `ByteSource` 读取、能调用 `FPDFText_GetLooseCharBox`。
  3. pdfium 自动生成字符（`FPDFText_IsGenerated`）的处理规则：保留、替换还是删除，`loose_box` 取什么值。确认后编排者把规则写进 `ports` 的注释，你不改 `ports`。
- 阶段 1 期间可以做：拿到预编译库后在 Linux 上跑通最小的“打开 PDF、取文字”程序，作为第 1、2 项的验证。
- 交出去的东西：iOS 构建步骤（给编排者）；许可证文件清单（给 B3f）；每个 ABI 的 `.so` 增量。

## B3b `embed`

- 任务说明：[B3b-embed.md](B3b-embed.md)；分支 `feat/b3b-embed`
- **阶段 1 要确认**（§1）：
  1. llama.cpp 的 release tag 和选择理由（Qwen3 的 last-token 池化是否支持）。（用户拍板）
  2. 绑定方式：现成 crate 还是 `cmake` + `bindgen`；要求版本由我们锁定、能选 Metal 和 CPU、能静态链接。
  3. 测试用的两个 GGUF：名称、大小、下载地址、SHA-256、CI 怎么缓存；默认模型只在手动触发的工作流里测。
- 和 B5（模型转换与托管）的分工按任务说明 §2.5。
- 交出去的东西：两个模型的 `EmbeddingProfile` 取值，特别是验证过的 `max_tokens`（B3e 的分块参数和 B3f 的模型目录都要用，**尽早给出**）；带 `metal` 特性的 iOS 构建步骤；参考向量对照的余弦相似度；每个 ABI 的 `.so` 增量。

## B3c `index`

- 任务说明：[B3c-index.md](B3c-index.md)；分支 `feat/b3c-index`
- **阶段 1 要确认**（§1）：
  1. int8 量化方案（建议每个向量一个缩放系数）和误差评估方法（int8 与 f32 的 top-10 重合率）。确认后编排者修改 architecture.md §6。（用户拍板）
  2. `rusqlite` 的 `bundled` 特性，确认 FTS5 和 trigram 分词器可用，列出编译选项。
- 关键词检索严格按 api-v0 §15 的 `search_lexical` 规则表实现，Fake（`crates/ports/src/fake/index/lexical.rs`）和 `index_store_suite` 是规则的参照：汉字、假名、谚文连续出现时算同一个汉字串；1～2 个字和不足 3 个字母的英文词 FTS5 trigram 匹配不了，要另想办法并满足延迟要求。
- 阶段 1 期间可以做：表结构草案、规模测试的数据生成器。
- 交出去的东西：表结构；短词的匹配做法；向量缓存的做法和内存占用；§2.4 的规模测试结果（超过目标一半时提出来）；SQLite 版本和编译选项；每个 ABI 的 `.so` 增量。

## B3d `llm`

- 任务说明：[B3d-llm.md](B3d-llm.md)；分支 `feat/b3d-llm`
- **阶段 1 要确认**（§1）：
  1. Android 上 rustls-platform-verifier 的初始化要求：需要什么参数（`Context`）、谁来调用、AAR 里要加什么。写成一段说明，它会影响 B3f、`android/` 工程和 B2。
  2. 同步接口和异步客户端的做法（建议每个客户端构造时建自己的 tokio 运行时，不用 `reqwest::blocking`）。
- 阶段 1 期间可以做：本地测试服务（`tests/` 里）、SSE 解析器和它的拆包测试，这些不依赖待确认事项。
- 不用真实厂商的 API Key 做自动化测试；手动试过真实厂商的，结果写进交接说明，Key 不进仓库、不进 PR。
- 交出去的东西：Android 初始化说明（给 B3f、B2）；运行时的做法和线程数；`cargo tree -p mk-llm -i openssl-sys` 没有结果的证明。

## B3e `domain`

- 任务说明：[B3e-domain.md](B3e-domain.md)；分支按里程碑：`feat/b3e-m1-import`、`feat/b3e-m2-search`、`feat/b3e-m3-chat`，每个里程碑一个 PR，前一个合并后再开下一个
- 不依赖 B3a～B3d：只用 `ports` 的 trait 和 Fake，可以同时开工。
- **阶段 1 要提出方案、由用户拍板**（§1 表格）：分块参数（M1）、检索参数和查询超长（M2）、对话参数和系统提示、内置厂商、引用格式（M3）。
  - 可以一次提出全部方案，也可以先提 M1 的分块参数，其余在对应里程碑开工前提出。
  - 分块上限依赖 B3b 给出的 multilingual-e5-small 的 `max_tokens`。B3b 还没给出时，先按任务说明里的约 500 提出方案，标明“待 B3b 确认”。
- 拍板之前可以做的：M1 里不依赖分块参数的部分（分组、任务框架、导入流程骨架），按任务说明的结构约定写。
- 每个里程碑的 PR 描述里列出：本里程碑涉及的 api-v0 规则表每一行对应的测试名；§3.6 自查结果。
- 交出去的东西：每个里程碑结束时，`domain` 对外的类型和错误（给 B3f 做类型转换）；需要 api 或 ports 增加的东西写给编排者，不自己改。
