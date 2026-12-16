# 2026-12-16 各工作区下一步任务

本文由验收会话编写，验收会话本身不执行任务。各任务交给独立 agent 执行，每个任务开一个分支、提一个 PR，不由执行者自己合并。交接要求见 [AGENTS.md](../../AGENTS.md) §2.4–§2.6。

## 0. 决定与现状

**2026-12-16 用户决定**

1. 先不优化性能，先把整体功能做完。
2. 检索只合入排序调整：唯一编号同分时优先，英文弱匹配时把语义第一名提到首位。撤回 `crates/embed/src/native.rs` 里的 KV 重置改动，把 `llama_memory_clear` 的参数改回 `true`。依据见[检索提案](../proposals/2026-12-16-search-ranking.md)、[实验计划](2026-12-16-search-ranking.md)和 mk-core 的 `docs/search-F2D665.md`。
3. 所有工作区禁止向远端推送调试中间产物。截图、录屏、调试日志、xcresult、运行时导出、临时脚本和构建缓存只保存在本地隔离目录，不得进入任何 Git 提交、PR 附件或评论，也不要手工上传或新增自动上传步骤。真机材料不得放进 CI 的上传路径。交接只写脱敏的文字结论和必要命令。推送前逐项检查暂存区和每个待推送的提交，避免先提交后删除、文件仍留在远端历史里。本条优先于旧计划中要求附图的条款。

**验收快照**（mk-core 基于 `d1b646c` 的本地改动）

- 以下检查在本机通过：`cargo fmt --all --check`、`cargo clippy --workspace --exclude mk-pdf --exclude mk-embed --all-targets -- -D warnings`、`cargo test --workspace --exclude mk-pdf --exclude mk-embed`（0 失败）和 `python3 scripts/check-deps.py`。
- `cargo test -p mk-embed --features metal` 没有在本机复跑，因为 PATH 里没有 `cmake`。

**工作区一览**

| Orca 工作区 | 仓库 | 当前分支 | 本文任务 |
|---|---|---|---|
| `mk-core/内置厂商业务调整` | mk-core | `perf/search-ranking-030` | C1、C2 |
| `MineKnowledge/内置厂商业务调整` | MineKnowledge | `docs/app-provider-config` | M1、M2、M3、M4 |
| `mk-app-ios/模型接入页面优化` | mk-app-ios | 工作区默认分支 | I1、I2、I3 |
| 暂无，需新建 | mk-app-android | — | A1 |

**依赖与顺序**

```
C1、M1、I1 ── 互不依赖，立即并行
M1 ──> M2（B4 模拟厂商）──> M3（端到端，任务 7）
I1 ──> I2（iOS 真机端到端）──┘   I2 的问答部分依赖 M2
C2 提案获批 ──> C2 实现 ──> A1 接入真实版
M4、I3 优先级低，有空再做
```

## 1. mk-core

### C1 只合入排序（S）

- **工作区**：`mk-core/内置厂商业务调整`。先用 `git branch -m feat/search-ranking-030` 改分支名。如果旧分支名已经推送过，就新开这个分支。
- **可改**：`crates/embed/src/native.rs`、`docs/search-F2D665.md`。`crates/domain/` 和 `crates/embed/tests/` 里已有的改动保留。
- **不改**：版本号（保持 `0.3.0`，绑定没有变化）。不打标签，不发布，是否发 `0.3.1` 由用户另定。

步骤：

1. 在 `native.rs` 把 `llama_memory_clear(..., false)` 改回 `true`，删掉新增的两行注释。完成后 `git diff main -- crates/embed/src/native.rs` 应当为空。
2. 保留 `crates/embed/tests/conformance.rs` 里的 `short_query_is_independent_of_previous_long_sequences`，它不依赖清零方式。要在 `true` 下实际跑通。
3. `docs/search-F2D665.md`：在标题下补一段"2026-12-16 决定：KV 重置改动已撤回，只合入排序；下文的性能数据和制品指纹是实验记录"，并把首段结论改成同样的意思。已有的数据不要重写。
4. 核对 `crates/domain/docs/m2-design.md` 只写了排序规则，没有提到 KV。

完成标准：在 PR 描述里贴出以下命令的实跑结果。

```sh
cargo fmt --all --check
cargo clippy --workspace --exclude mk-pdf --exclude mk-embed --all-targets -- -D warnings
cargo test --workspace --exclude mk-pdf --exclude mk-embed
python3 scripts/check-deps.py && scripts/test-check-deps.sh
scripts/check-bindings-version.sh origin/main
cargo test --locked --offline -p mk-embed -p mk-pdf
cargo test --locked --offline -p mk-embed --features metal   # 需要 cmake 和 ninja，缺少时先问用户如何安装，不能跳过
```

PR 描述链接检索提案和 `docs/search-F2D665.md`，等远端各工作流通过。

### C2 Android 真实版 AAR（L）

对应[配置移交计划](2026-12-15-app-provider-config.md)任务 4 最后一项，以及 [B3f](tasks/B3f-api-root.md) §3.1、§3.5 和 §4。

1. **先写提案**（在 MineKnowledge 的新分支 `docs/android-tls-init` 上）。新建 `docs/proposals/2026-12-xx-android-tls-init.md`，按 B3f §3.1 第 6 条写清：
   - Android 专用原生入口的形状：AAR 里 Kotlin 的 `external fun` 加对应的 JNI 函数，内部调用 `mk_llm::initialize_android_tls`；
   - App 启动时怎么调用；
   - 没有初始化时返回 52600；
   - 对 B2 的影响。

   提案交用户或编排者评审，**批准前不写实现**。
2. **获批后实现**：在 mk-core 从 `main` 新开 `feat/android-real-aar`，最好等 C1 合并之后。发布 `com.mineknowledge:core` 的 `arm64-v8a` 和 `x86_64` 两个 ABI。
   - 每个裁剪后的 `libmkcore.so` 都要核对：符号、动态依赖、16 KiB LOAD 对齐、不超过 20 MiB。
   - 接入 `org.rustls:rustls-platform-verifier:0.2.0`。
   - 核对 Manifest、R8 保留规则和 Maven 消费工程的解析。
3. **环境**：这台 Mac 没有 NDK，需要用户提供 NDK 环境，或者全部在 CI 上执行。
4. **发布**：发 RC 要用户确认后才能触发 `release.yml`。

完成标准：B3f"构建产物"一行列出的各项都有可核对的记录；Android 模拟器上的消费测试通过。

## 2. MineKnowledge

### M1 提交文档（S）

- **工作区**：`MineKnowledge/内置厂商业务调整`，分支 `docs/app-provider-config`。
- **内容**：
  - 12 处已修改或已暂存的文档，加上 `docs/plans/2026-12-16-search-ranking.md`、`docs/proposals/2026-12-16-search-ranking.md` 和本文。
  - [配置移交计划](2026-12-15-app-provider-config.md)：按文中"Core 初次实施交接"和"正式发布"两节已有的证据，勾选任务 0～3 和任务 4 中已完成的项。没有证据的项保持未勾选。
  - 检索的提案和计划：补上 §0 的两条用户决定。
  - [v1 剩余任务](2026-12-01-v1-remaining-work.md)：在修订说明里加一行，链接到本文。
- **检查**：`git diff --check`，并逐个核对本文和改动文档里的相对链接。用 `docs:` 前缀提交，然后开 PR。

### M2 B4 模拟厂商服务（M，关键路径）

- **分支**：`feat/b4-mock-vendor`。M1 合并后从 `main` 开；如果 M1 还没合并，基于 M1 的分支开。
- **依据**：[v1-scope](../v1-scope.md) §6.5 第 3 条；配置移交计划任务 4 第一项和任务 7。
- **新建**：`mock-vendor/`。优先只用 Python 3 标准库；如果要新增依赖，在 PR 里说明理由。

要求：

1. 同时模拟 OpenAI 的 chat completions 和 Anthropic 的 messages 两种格式，都支持分段 SSE 流式输出。请求路径、字段和 SSE 格式以 mk-core `crates/llm` 的实现和测试为准，先读那里的代码再动手。
2. 用场景文件控制每个目标返回什么：正常回答、401、429、中途断流、超过空闲上限的慢响应、重定向。
3. 只监听回环地址。按目标统计请求次数和路径，并提供查询和清零的接口给测试断言。**不记录请求头、Key 或请求正文。**
4. 每个场景至少有一个自测，用 `python3 -m unittest` 运行。

完成标准：自测全部通过；README 写清怎么启动、场景文件的格式、iOS 模拟器和真机分别用什么地址访问（真机走局域网，依据 api-v0 §11 的调试 HTTP 规则）。

### M3 端到端验收（M～L）

- **依赖**：M2 和 I1 已合并。
- **内容**：配置移交计划任务 7 的全部条目，加上 v1-scope §6.5 第 4 条的流程：导入（含重复、加密、扫描版、文件夹）→ 建库 → 不联网检索 → 联网多轮问答 → 删除文档后的历史 → 切换向量化模型。
- **运行方式**：iOS 真实版 target 跑在模拟器上，对接 M2 的模拟服务。用例脚本放在 `e2e/`。
- **结果记录**：用文字写清 Core 标签、App 提交、测试结论和没有验证的项。xcresult、日志等原始材料只留在本地（见 §0 第 3 条）。
- **`versions.lock`**：只能由流水线在测试通过后更新。如果整合流水线还没有这一步，作为本任务的一部分补上，禁止手改。

### M4 检索评测集（M，低优先级）

- **依据**：v1-scope §6.5 第 5 条，至少 50 条"问题 → 应命中的片段"，放在 `eval/`，格式写成文档。
- **素材**：可以用 F2D665 的 88 道固定题打底，它们是 iOS 工作区 `.local/检索实测-F2D665/` 里的合成材料。仓库是公开的，提交前先请用户确认可以公开。只提交整理后的题目和期望片段，不提交原始运行记录或导出文件。
- **用途**：顺带回答检索提案里留下的问题——在非模板语料上，新排序和基线逐题对比。

## 3. mk-app-ios

### I1 提交任务 5（S～M）

- **工作区**：`mk-app-ios/模型接入页面优化`。
- **内容**：配置移交计划任务 5 的实现，目前有 33 个已修改文件和若干新文件，都没有提交。计划要求的 11 个用例已经在 `Tests/ProviderStoreTests.swift` 里。

步骤：

1. 逐个审阅改动和新文件。
   - 确认暂存区里没有 `.local/`、真实凭据或个人信息。
   - `Tests/provider-export-v1.json` 只能是合成数据。
   - `scripts/prepare-local-core.py` 和 `scripts/check-core-products.py`：被 README 或 CI 用到的就提交，用不到的就删掉。
2. 运行 `scripts/check-page-boundary.py`，再运行任务 5 里那条 `xcodebuild ... test` 命令，要求 0 警告、0 失败。
3. 按 iOS 仓 `AGENTS.md` 提交，开 PR。在最终候选提交上跑 `ios-ui-full`；排队、跳过、取消或旧提交上的结果都不算通过。

### I2 真机端到端（M）

- **依赖**：I1 已合并。问答部分还依赖 M2。
- **设备**：用户的 iPhone 14 Pro，需要用户在场配合。
- **版本**：正式发布的 `v0.3.0` 包，不用本地构建的版本。

流程：

1. 导入（含重复、加密、扫描版、文件夹）。
2. 下载模型并建库，切换向量化模型。
3. 语义检索和关键词检索，用 PDFKit 核对高亮位置。
4. 联网问答：先对接局域网里的模拟服务，再由用户自己填 Key，向一个真实厂商问一轮。
5. 删除文档后检查历史。
6. 杀掉进程后重新打开，确认数据恢复。

结果以脱敏文字结论写进 `docs/handoff/C1-device-e2e.md`，截图和录屏只留在本地（见 §0 第 3 条）。**不做** architecture.md §11 的性能测量，已推迟。

### I3 2026-12-13 执行计划的遗留项（低优先级）

- **I1 交接文档**：主检出（`main` 分支）上有未提交的交接文档，按原计划 §1 处理。
- **I2 本地失败状态统一**：在 I1 合并后重新核对行号，因为任务 5 改过 `SettingsProviderEditors.swift`。
- **I3 真机验证 a～g**：可以和 I2 共用一次真机会话。原计划要求的截图改为只留本地，提交的记录只写文字结论（见 §0 第 3 条）。
- **I4 C1 测试方案**：真实版 target 已经存在，原方案失效。建议改为把结论写进 I2 的记录，由编排者确认。

## 4. mk-app-android

### A1 任务 6 与 B2（M）

- **开工条件**：需要用户指定负责方和 Windows 或 Android 开发环境。
- **内容**：按配置移交计划任务 6 和 [B2](tasks/B2-android-skeleton.md) 执行。如果仓库还没建立，在首次建仓时就采用 0.3.0 的契约：精确依赖 `com.mineknowledge:core-fake:0.3.0`，启动测试断言 `coreVersion() == "0.3.0"`，用三参数的 `openCore` 打开 Fake。
- **后续**：C2 发布之后，再加 `real` flavor 并在启动时调用 TLS 初始化入口。

## 5. 待用户决定

| 事项 | 影响 |
|---|---|
| 排序调整是马上发 `0.3.1`，还是跟下一次功能发布一起走 | C1 之后的发布 |
| C2 的 Android TLS 入口提案是否批准；NDK 环境由谁提供 | C2、A1 |
| Android 的负责方和开发机器 | A1 |
| F2D665 的合成语料能否进入公开仓库 | M4 |

## 6. 本轮不做

- 性能：KV 重置、查询 P50、iPhone 连续查询约 12 秒后的持续变慢、Mac 短轮 P95 波动。
- architecture.md §11 的真机测量和 20 万分块规模测试。
