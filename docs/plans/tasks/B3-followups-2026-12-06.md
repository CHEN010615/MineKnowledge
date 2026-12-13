# B3 后续任务的转发说明（2026-12-06）

本文是三份可以单独转发给执行智能体的说明：B3a 发布 pdfium 归档、B3c 的 int8 量化质量验证、B5 模型转换与托管。每份都写全了背景、要做的事、边界和交付物，不需要再读别的文件才能开工；需要对照原文时，路径写在各份的“参考”里。

通用规则（每份都适用，不再重复）：

- 仓库：代码在 `mk-core`（公开，`CHEN010615/mk-core`）；MineKnowledge（私有）只读，不提交。
- 只改自己范围内的目录；发现范围外的问题写进 PR 描述，不顺手修。
- 提交作者用 noreply 邮箱：`git -c user.name=CHEN010615 -c user.email=61571652+CHEN010615@users.noreply.github.com commit ...`。提交信息 `类型: 说明`，一个提交只做一件事。
- 不写防御性代码（MineKnowledge `AGENTS.md` §3）：错误只在边界映射一次，不吞错误，不加没有要求的兼容分支。
- 令牌、API Key、个人信息、模型文件、预编译归档不进仓库、不进日志、不进 PR 描述。
- PR 描述就是交接说明：做了什么、实际运行的命令和结果（没运行的写“未验证”和原因）、没做完的、需要别人跟进的。
- 不自己合并；**会产生对外可见结果的操作**（创建 Release、上传公开附件）不自己执行，写好后交给编排者，由用户确认后触发。
- 从最新的 `origin/main` 开新分支，用独立 worktree，不在共用检出目录里切换分支。

---

## 一、给 B3a（pdf）：发布 pdfium 静态归档

### 背景

pdfium 上游（bblanchon/pdfium-binaries）只发布动态库，并明确不会提供静态版本。你已经用固定的 Chromium 源码（`chromium/8193`，提交 `ae33e57aff13857a4dd73b4bf59d399ab6d51da7`）和上游打包脚本自建静态库，用户已确认沿用这个做法（2026-12-06）。现在的问题是：每次 CI 都要从源码构建，即使有缓存，冷启动也要 6～7 分钟，而且 B3f 的真实版发布也要拿到这些归档。

要做的是：**每个 pdfium 版本只构建一次，把归档发布成公开的 Release 附件，CI 和组合根按地址下载并校验 SHA-256。**

### 前置

1. 你的 PR #13 还是草稿。先 rebase 到最新 `main`（已包含 PR #18，`ports` 里已有生成字符规则的注释），确认 CI 通过后转为正式 PR，通知编排者验收。下面的工作在 #13 合并后另开分支 `feat/b3a-pdfium-archives`。
2. 生成字符规则已确认，写在 api-v0 §15 和 `ports` 的 `PageText` 注释里，与你实现的一致，不用再改。

### 要做的事

分两个 PR，中间由用户触发发布。

**PR 1：发布归档的工作流**

1. 新增 `.github/workflows/pdfium-archives.yml`，只能手动触发（`workflow_dispatch`）。输入：Release 标签，格式 `pdfium-<chromium 编号>-<构建序号>`，例如 `pdfium-8193-1`。标签不能以 `v` 开头，避免和 core 版本标签（`v0.1.0` 之类，`release.yml` 在用）混淆。
2. 目标六个，与 `crates/pdf/native/build.sh` 支持的一致：`aarch64-apple-ios`、`aarch64-apple-ios-sim`、`aarch64-apple-darwin`、`aarch64-linux-android`、`x86_64-linux-android`、`x86_64-unknown-linux-gnu`。用 matrix：Linux 和两个 Android 目标在 `ubuntu-24.04`，苹果三个目标在 macOS runner。
3. macOS runner 的 Xcode 版本：你本机用 Xcode 27.1 和 `IPHONEOS_DEPLOYMENT_TARGET=27.0` 构建。先查 GitHub 托管的 macOS 镜像里有没有满足的 Xcode：
   - 有：直接用。
   - 没有：不要降低部署目标。把苹果三个目标的构建改成“在 Mac 上本地运行脚本”的流程：写一个 `crates/pdf/native/publish-local.sh`，输出和工作流同样格式的文件，在 PR 描述里写明做法，由编排者在 Mac 上执行；工作流只负责 Linux 和 Android 目标，并把苹果归档作为输入上传。两条路都要写明各自的归档来源，避免 SHA 对不上。
4. 每个目标产出：`pdfium-<target>.tgz`、对应的 `.sha256`。再产出一个清单 `pdfium-archives.json`，内容：pdfium 提交、depot_tools 提交、补丁文件的哈希、每个目标的归档文件名、SHA-256、字节数、构建所用的 runner 或 Xcode 版本。
5. 归档里已有 `LICENSE`、`licenses/`、`TARGET`、`REVISION`、完整 GN 参数等，保持不变。Release 说明写：用途、对应的 pdfium 提交、第三方许可证清单、每个归档的 SHA-256 表。
6. 工作流最后一步创建 **draft** Release（`gh release create --draft`），上传全部文件。不要自动发布为正式 Release，由编排者检查后再改为发布。
7. 构建脚本、补丁、`bindings.h` 任何一个变了，要提升标签末尾的构建序号，并在 PR 描述里提醒需要提升 `extractor_version`（补丁会影响提取结果）。

PR 1 里的验证：工作流语法能解析；在自己的 fork 或用 `workflow_dispatch` 的 dry-run 方式验证到“全部归档构建成功并上传到 draft Release”这一步（如果没有 fork，写“未验证”并说明原因，由编排者在仓库里触发时验证）。**不要在 mk-core 里自己创建 Release。**

**用户触发**：PR 1 合并后，编排者请用户触发工作流并检查 draft Release，确认后发布。你等通知，不要自己触发。

**PR 2：改成使用已发布的归档**（等通知说 Release 已发布后再做）

1. 新增 `crates/pdf/native/archives.json`：每个目标的下载地址（Release 附件的公开地址）和 SHA-256，从已发布的清单复制，不手写。
2. `pdf.yml` 的 Linux 和 Android 任务改为：用 `install.sh <目标> <地址> <SHA-256> <缓存目录>` 安装，缓存键用 SHA-256。**不再从源码构建，也不保留“下载失败就回退到源码构建”的分支**；源码构建只存在于归档工作流和 `build.sh` 里。
3. `README.md` 更新：日常开发直接用 `install.sh` 和 `archives.json`；从源码构建只在升级 pdfium 时用。
4. 验证：在 Linux CI 上测试通过（记录冷缓存和命中缓存各自耗时，对比现在的 6～7 分钟）；Android 两个 ABI 的构建通过，`measure.sh` 的静态链接和 16 KiB 对齐检查通过；你本机用 `install.sh` 下载 `aarch64-apple-darwin` 归档，`cargo test --locked -p mk-pdf` 通过；iOS 两个切片用下载的归档做 `--no-run` 构建。
5. 另外在 PR 描述里列出 B3f 需要的信息：每个目标归档的文件大小、解压后的 `libpdfium.a` 大小、许可证文件清单。

### 边界

可改：`crates/pdf/`、`.github/workflows/pdf.yml`、新增的 `pdfium-archives.yml`。不改：`ports`、`api`、根目录 `Cargo.toml`、`ci.yml`、`scripts/`。

### 完成标准

| 检查 | 方法 |
|---|---|
| PR 1 | 工作流可解析；构建产物和清单格式写进 PR 描述 |
| 发布 | 编排者确认 Release 已发布，六个归档都能匿名下载，SHA-256 与清单一致 |
| PR 2 | `pdf.yml` 在 PR 上通过；冷缓存和命中缓存耗时写进 PR 描述；`archives.json` 与已发布的清单逐项一致 |
| 范围 | 没有源码构建的回退分支；`git diff --stat` 只涉及上面列出的文件 |

### 参考

`crates/pdf/native/{build.sh,install.sh,verify-archive.sh}`、`crates/pdf/README.md`、MineKnowledge 的 `docs/architecture.md` §6（PDF 提取一行）。

---

## 二、给 B3c（index）：int8 量化质量验证

### 背景

architecture.md §6 已确定（用户 2026-12-06 确认）：向量归一化后存成 int8，每个向量一个对称缩放系数 `max(|x|) / 127`。§11 新增了验收项：**用模型目录里每个模型的真实向量，int8 检索和 f32 检索的 top-10 重合率不低于 95%。** 你的 PR #12 里这一项还是“待验证”。这是 C1 之前要补上的，**不阻塞 #12 合并**，请在 #12 合并之后另开分支 `feat/b3c-int8-quality`。

注意：`index` 不能依赖 `embed`（含 dev-dependencies）。所以向量要在 crate 之外生成，再交给 `index` 的评估程序。

### 要做的事

1. **语料**：中英文各一份，每份至少 2,500 个分块（每块 300～500 个字符），共至少 5,000 个。选公开可获得的文本（例如中文维基百科或维基文库的条目、英文 Project Gutenberg 的书），用脚本按固定的 URL 或固定的版本下载，并校验 SHA-256。语料文件不提交进仓库，脚本和来源清单提交。
2. **查询**：至少 200 条，中英文各约一半。其中约 150 条取自分块里的句子（改写不要求），约 50 条是 2～4 个词或字的短查询。
3. **生成向量**：写一个 Python 脚本，参照 `crates/embed/examples/generate_reference.py`（它用 Transformers 固定版本生成参考向量），为语料和查询生成**未量化的 f32 向量**：
   - 模型：Qwen3-Embedding-0.6B 和 multilingual-e5-small，版本和前缀（文档前缀、查询前缀、池化、归一化）与 `generate_reference.py` 一致；
   - 输出到本地文件（二进制或 JSON 均可），不提交。
   - 在 Apple Silicon 上用 MPS 或 CPU 跑，规模较大时可以只取每个语言 2,500 块；写明实际规模和耗时。
4. **评估程序**：`crates/index/examples/quant_overlap.rs`，读入向量文件，只用 `SqliteIndexStore` 的公开接口：
   - 把分块和向量用 `put_chunks`、`put_vectors` 写入（模型对应的 `EmbeddingProfile`），
   - 对每条查询用 `search_vector` 取 top-10，
   - 另外在程序里用 f32 向量做精确的暴力搜索取 top-10（f32 内积，同一批向量），
   - 统计每条查询的 top-10 重合个数：输出平均重合率、最小值、第 5 百分位，以及按中文、英文、短查询分类的平均值。
5. **判定**：每个模型的平均重合率不低于 95%。任何一个模型不达标时，不要自己改量化方案，把数据和你的分析交给编排者（可能的处理：存储粒度、比较时的范数校正等）。
6. 另外检查并写进 PR 描述：int8 检索的并列分数怎么处理（f32 精确搜索里分数相同的项，top-10 边界上怎么算重合）。选一种固定做法并写明。

### 边界

可改：`crates/index/` 下新增的 example 和脚本；不改 `index` 的存储和检索实现（评估结果不达标时报告，不要改）。不改其他 crate。

### 完成标准

| 检查 | 方法 |
|---|---|
| 评估程序可运行 | `cargo run --locked --release -p mk-index --example quant_overlap -- <向量文件目录>` |
| 结果 | PR 描述里给出两个模型各自的平均重合率、最小值、第 5 百分位和分类数据，机器型号，语料和查询规模 |
| 判定 | 两个模型的平均重合率都 ≥ 95%，或者按第 5 条交给编排者 |
| E5 的最终模型 | 本次用公开转换的 E5 候选；B5 产出最终 GGUF 后需要用同样的脚本复跑，写进 PR 描述的“后续” |
| lint | `cargo clippy --locked -p mk-index --all-targets -- -D warnings`；`python3 scripts/check-deps.py` |

### 参考

`crates/embed/examples/generate_reference.py`、`crates/index/examples/scale.rs`（构造 `SqliteIndexStore` 和 `EmbeddingProfile` 的写法）、MineKnowledge 的 `docs/architecture.md` §6、§11。

---

## 三、给 B5（模型转换与托管）：multilingual-e5-small 和两个模型的目录数据

### 背景

第一版的向量化模型目录有两个模型：Qwen3-Embedding-0.6B（默认，1024 维，Q8_0）和 multilingual-e5-small（384 维）。Qwen 官方发布了 GGUF，e5 没有官方 GGUF。B3b 测试时用的是网上第三方转换的公开版本（`janusz-bit/multilingual-e5-small-gguf`），只能当候选。用户的决定（2026-12-06）：**最终的 e5 模型文件由项目自己转换并托管**，这样来源可控，也能验证转换结果。

你的产出会被 B3f（组合根）直接写进模型目录常量，也会让 B3e（domain）的分块上限得到最终确认，所以数据要准确、可复现。

### 托管位置（用户已确认，2026-12-06）

用 `mk-core` 的 GitHub Release 附件托管 e5 的 GGUF。mk-core 现在是公开仓库，Release 附件可以匿名下载，不再需要令牌（v1-scope 里写“私有仓库的 Release 附件需要令牌”的前提已经不成立）。单文件不超过 2 GB，e5 的 Q8_0 约百兆，可以。位置已定，但创建公开的 Release 属于对外可见的操作：**你先把文件、校验值、Release 说明和上传命令准备好，交给编排者，由用户确认后上传，不要自己创建 Release。** 标签不以 `v` 开头（避免和 core 版本标签混淆），格式 `models-<模型名>-<序号>`，例如 `models-e5-small-1`。

### 要做的事

1. **转换**：用固定的 llama.cpp 版本（`b12925`，提交 `58bd04a058809625c626f84ca2b0158481fa8006`，与 `embed` 一致）里的转换脚本，把 `intfloat/multilingual-e5-small`（Transformers 里固定的版本 `614241f622f53c4eeff9890bdc4f31cfecc418b3`）转成 GGUF，量化为 Q8_0。转换脚本和命令提交进仓库（`crates/embed/examples/` 下，或你认为更合适的 `embed` 目录内的位置），不提交模型文件。写明用的 Python 包版本。
2. **一致性验证**（architecture.md §11“模型转换一致性”，2026-12-07 已修订为两层，见本文第四节）：
   - **分词**：用原模型的分词器和 GGUF（通过 llama.cpp）对同一批文本分词，比较 token ID，差异逐项记录。文本包含：中文、英文、中英混排、日文和韩文、全角字符和兼容字符（例如 `㎏`、`①`、`ﬁ`）、组合附加符号、emoji、很长的文本（超过最大长度）、空串、纯空白。
   - **向量**：同一批文本，GGUF 向量和原模型向量的余弦相似度全部 ≥ 0.999（文档前缀和查询前缀都测）。
   - 沿用 `crates/embed/examples/generate_reference.py` 和 `reference.rs` 的做法，不要另起一套。
   - 对 Qwen3 的官方 GGUF 也做同样的验证（B3b 已经做过，复跑一遍并附最新结果）。
3. **分块预算复验**：B3e 的分块规则是：每块最多 480 个字符，且 NFKD 展开后的字符数不超过 499（architecture.md §6）。这个数字是从候选 e5 模型的归一化规则推出来的。对你转换出的**最终 GGUF** 复验：
   - 展开计数是否仍覆盖它的完整规范化规则（B3e 的 PR 里写的是覆盖 224,711 条规则）；
   - 构造最坏情况的分块（480 个会展开最多的字符，以及 499 展开后的边界），确认正文 token 数不超过 `max_tokens`，前缀和特殊 token 也在模型的上下文长度内；
   - Qwen3 同样复验（它按 UTF-8 字节划分，480 个字符最多 1,920 字节）。
   - 结果写进 PR 描述；不达标就停下来报告，不要改分块参数。
4. **目录数据**：为两个模型各整理一张表，写进 PR 描述，B3f 照这张表写常量：模型 ID（给用户和代码用的名字）、下载地址列表（按尝试顺序）、SHA-256（GGUF 文件）、文件字节数、`dimensions`、`max_tokens`（验证过的边界：接受它、拒绝 +1）、文档前缀、查询前缀、池化方式、量化方式、语言、是否默认、许可证。Qwen 用官方 GGUF 的固定版本地址（`Qwen/Qwen3-Embedding-0.6B-GGUF`，Q8_0，版本 `370f27d7550e0def9b39c1f16d3fbaa13aa67728`），同时给出下载后的 SHA-256 实测值。
5. **许可证**：`multilingual-e5-small` 是 MIT，转换后的 GGUF 属于衍生物。准备好 `LICENSE`/`NOTICE` 和一份模型说明（来源、转换命令、版本、校验值），放在托管文件旁边。
6. **匿名下载验证**：托管完成后（用户上传后），用不带任何令牌的 `curl -L` 下载，核对 SHA-256 和大小；Qwen 的官方地址也同样验证。把命令和结果写进 PR 描述。

### 边界

可改：`crates/embed/examples/`、`crates/embed/README.md`（说明转换和验证）；如果需要新增脚本目录，在 `crates/embed/` 内。不改 `embed` 的实现代码、`ports`、`api`、`domain`。

### 完成标准

| 检查 | 方法 |
|---|---|
| 转换可复现 | 按 README 的命令，在干净环境里得到同一个 SHA-256（或写明不能逐字节复现的原因和替代的验证办法） |
| 一致性 | 分词逐 token 一致；向量余弦 ≥ 0.999；两个模型都有结果表 |
| 分块预算 | 第 3 项的复验结果齐全 |
| 目录数据 | 第 4 项的两张表齐全 |
| 托管 | 用户确认并上传后，匿名下载验证通过 |
| lint | `cargo fmt --all --check`；`python3 scripts/check-deps.py`；改了 Rust 代码时 `cargo clippy --locked -p mk-embed --all-targets -- -D warnings` |

### 参考

`crates/embed/{README.md,examples/}`；MineKnowledge 的 `docs/architecture.md` §6（分块、Embedding、模型文件）、§6.4、§11；`docs/plans/tasks/B3b-embed.md`。

---

## 四、2026-12-07 补充：模型转换一致性改为两层门槛（给 B5 和 B3b）

### 背景（给两个 agent 共同阅读）

B5 的 PR #19 实测：用 llama.cpp b12925 做分词时，两个模型和原模型（Hugging Face Transformers）有分词差异，所以“全部分词一致、全部余弦 ≥ 0.999”这个门槛对所有输入一视同仁地要求达标是做不到的：

- **Qwen3**：HF 的分词器先做 NFC 归一化，llama.cpp 的 qwen2 分词直接切原字节。带组合附加符号的输入余弦最低到 0.689。
- **multilingual-e5-small**：llama.cpp 的 Unigram 分词会去掉首尾空白，HF 会保留尾随的空格 token。纯空白、尾随空格、空串加前缀、组合附加符号有差异，最低 0.954。

用户已确认（2026-12-07）把门槛分两层，`architecture.md` §11 已改：

| 层 | 输入 | 要求 |
|---|---|---|
| 正常文本 | 代表真实 PDF 分块的样本：300～480 字，含行内换行、行尾空格、连续空格、断词连字符、全角标点；中文、英文、中英混排各至少 50 条 | 产品后端（第一版是 iPhone 上的 Metal）逐条余弦 ≥ 0.999，在 C1 真机上判定；其他后端（CPU、iOS 模拟器、macOS）平均 ≥ 0.999 且最低 ≥ 0.998，只记录不卡发布。2026-12-07 补充 |
| 边缘输入 | 组合附加符号、纯空白、空串、尾随空格 | 不设数值门槛；每个已知偏差记录在模型说明里（输入、两边的 token ID、余弦、对产品的影响）；能在 `embed` 里用归一化消除的（Qwen 的 NFC）在 `embed` 里消除 |

B3e 切分块时会在空白处断开，分块经常以空格或换行结尾，所以 E5 丢掉尾随空格的影响要用“正常文本”这一层的真实样本量化出来，不能只看极短输入。

### 给 B5（PR #19，保持草稿）

> 编排者评审了 #19：转换（逐字节可复现）、分块预算复验和目录数据都认可。门槛已经改成两层（见 architecture.md §11 和本文第四节背景）。请补充下面几件事，仍然保持草稿，不要创建 Release：
>
> 1. **新增“正常文本”样本集**：300～480 字，PDF 抽取风格，包含行内换行、行尾空格、连续空格、断词连字符、全角标点；中文、英文、中英混排各至少 50 条（共至少 150 条）。来源写清楚：可以用公开文本（例如 Project Gutenberg）按 PDF 抽取的样子加工，也可以用仓库里已有的测试 PDF 提取；语料文件不提交，脚本和来源提交。加工规则要写进脚本，保证可复现。
> 2. **分开列表**：把现有的 73 个输入明确分成“正常文本”和“边缘输入”两类，分别统计。正常文本这一层给出：token ID 一致的比例，余弦的平均值、最小值、第 5 百分位、低于 0.999 的条数，分模型、分后端（CPU 和 Metal）。
> 3. **边缘输入逐项记录**：写成模型说明里的一张表（输入、HF 的 token ID、GGUF 的 token ID、余弦、对产品的影响）。
> 4. **E5 的尾随空白**：量化“分块以空格或换行结尾”这种真实形状下，丢掉一个空格 token 对余弦的实际影响，写进 PR 描述。如果正常文本这一层不达标，不要自己改转换或分词，把数据交给编排者。
> 5. **等 B3b 的 NFC 归一化合并后**（见下），用同样的脚本复跑 Qwen，更新结果。
> 6. 门槛由编排者判定，你只提供数据，不改门槛。

### 给 B3b（`embed`，在 #11 合并之后另开分支 `feat/b3b-qwen-nfc`）

> Qwen3 的 HF 分词器先对输入做 NFC，llama.cpp b12925 的 qwen2 分词直接切原字节。带组合附加符号的文本，向量余弦最低到 0.689。请在 `embed` 里，把正文送进 llama 分词之前先做 NFC 归一化：
>
> 1. **只对 Qwen 这一类 profile**（池化方式 `LastToken` 的模型，或者你认为更合适的、不写死模型名的判定方式；理由写进注释）。E5 的预编译字符映射已经做了归一化，先不处理，等 B5 的数据再说。归一化的开关来自模型描述或构造参数，不在业务代码里按模型名写分支（architecture.md §6.4 第 1 条：模型差异写在描述里，不写成代码分支）。如果现有的 `EmbeddingProfile`、`ModelDescriptor` 里没有合适的字段，停下来告诉编排者，不要自己改 `ports`。
> 2. `count_tokens`、`embed_documents`、`embed_query` 都对**同样归一化后的文本**计数和推理，保证计数和实际推理一致。
> 3. 依赖：`unicode-normalization`，版本固定为 `=0.1.26`（与 `domain` 里分块预算用的版本相同）。
> 4. 测试：`e` 加组合重音（`é`）与预组合的 `é` 得到相同的 token ID 和相同的向量；`count_tokens` 对两者相同；超长边界（接受 `max_tokens`，拒绝 +1）在含组合字符的输入上仍然成立。
> 5. 不改 `ports` 接口，在 `embed` 的文档里写明这个行为。分块预算不受影响：NFC 只会让字符数和 UTF-8 字节数减少或不变，B3e 的 480 / 499 上限保持。
> 6. 做完后通知 B5 复跑，把 Qwen 复跑前后的数据写进 PR 描述。
> 7. 这是 #11 合并后的新分支，不要阻塞 #11。

---

## 五、2026-12-07：B3e 提 M2 方案（不写实现）

### 给 B3e（domain）

> M1（PR #14）已合并。现在开始 M2（向量库、模型、检索）的**方案**，**不要写实现代码**，方案经用户拍板后才开始实现（B3e 任务说明 §1）。在 `mk-core` 开一个草稿 PR（分支 `feat/b3e-m2-design`），方案放在 `crates/domain/docs/m2-design.md`，PR 描述写摘要和需要用户拍板的事项。
>
> **输入**：MineKnowledge 的 `docs/plans/tasks/B3e-domain.md`（§2 结构约定、§3 里程碑 M2、§4 测试、§5 坑）、`docs/api-v0.md` §5（VectorLibraryService）、§6（SearchService）、§9（EmbeddingModelService）、§10（任务与队列，特别是 §10.3 合并和抢占）、§12（错误码）、§15（ports）；`docs/v1-scope.md` §3.2、§3.3、§3.6.2；`docs/architecture.md` §6、§6.4、§11；mk-core `main` 上 M1 的实现和 `ports`。
>
> **方案要回答的问题**（每一项给出建议、理由和备选）：
>
> 1. **数据模型**：向量库成员表、每个文档在每个 `EmbeddingProfile` 下的向量化状态、向量化任务和模型切换任务的持久化，怎么扩展 M1 的元数据库（第一版没有旧数据，不写迁移）。
> 2. **向量化任务**：
>    - 以文档为单位、可恢复；多个需求怎么合并进同一个排队中的任务（api-v0 §10.3）；
>    - 批大小来自 `DeviceProfile`，取消检查点在哪里；
>    - 只在前台运行：`enter_background` 要等当前批次结束、进度写入数据库后才返回；回到前台怎么继续；
>    - 失败的文档怎么记录和重试（`retry_failed`）。
> 3. **模型下载**：按模型描述里的地址顺序尝试（用 `Downloader`）、断点续传；下载完成后校验 SHA-256，不通过就删除文件并返回 `ModelChecksumMismatch`；文件放在 `data_dir` 下哪里，校验通过后怎么原子地发布；开始前的空间检查；`preload` 和首次检索时的按需加载。
> 4. **`Embedder` 生命周期**：什么时候 `EmbedderFactory::load`，加载后缓存在哪里，正常时一个实例、切换期间两个实例（内存），离开前台时要不要卸载；同一个实例的并发调用由 `embed` 内部串行（你不用再加锁，但要说明 `domain` 怎么避免排队阻塞检索）。
> 5. **模型切换**（architecture.md §6.4）：下载 → 后台用新模型为全部文档重算 → 全部完成后一次性切换 → 删除旧向量和旧模型文件；`Embed` 抢占 `SwitchModel`；切换期间新加入的文档先用当前模型向量化，切换结束前也用新模型重算；取消时只删新向量；崩溃或被终止后恢复。给出状态机。
> 6. **检索**（api-v0 §6）：
>    - 关键词检索覆盖全部成员；当前模型已下载时，向量检索只覆盖已有当前模型向量的成员，`coverage` 如实反映；
>    - **要用户拍板的参数**：每路取多少候选、RRF 的常数 `k`、`MatchKind::Both` 的判定；
>    - **要用户拍板的行为**：查询超过 `max_tokens` 怎么办。注意 `embed` 不截断，超长返回 `InvalidArgument`。可选：只做关键词检索；截取前一部分做向量检索；返回 `InvalidArgument`；
>    - 模型没有下载或加载失败时，检索降级为只做关键词，怎么在结果里表达（这是明确的产品行为，不是兜底分支，要在方案里写清楚，并有测试）；
>    - `highlights` 来自 `IndexHit.matches`，向量命中为空；`Location` 的 `rects` 用分块的 `line_rects`，`crop_box`、`rotation` 用导入时存的页面几何，`display_rects` 按 api-v0 §6.1 计算；
>    - 每次检索写一条历史记录，保存命中片段的快照。
> 7. **文本预处理的分工**：`embed` 在送入模型之前统一对正文做 NFC 归一化和去首尾空白（见本文第六节）。`domain` 不重复做，也不依赖 tokenizer；说明 `domain` 传给 `embed` 的是分块原文。
> 8. **测试计划**：只用 `ports` 的 Fake；api-v0 §5、§6、§9、§10 规则表每一行对应的测试名；必须有的场景（B3e 任务说明 §4 第 3 项）：向量化中途进入后台再回到前台、模型切换的抢占和恢复和取消和完成后清理、建库期间检索（关键词覆盖全部、语义只覆盖已完成）、删除文档后检索和历史里都不再出现它的内容、App 被终止后恢复。
> 9. **拆成几个 PR**：建议 M2 拆成 2a（向量库成员、向量化、模型下载）、2b（模型切换）、2c（检索和历史记录），说明每一块依赖什么、怎么独立验证。
> 10. **发现的接口缺口**：`ports` 或 api-v0 里还缺什么（新字段、新错误码、新方法），逐条列出，格式按 AGENTS.md §2.2 的提案要求（动机、新旧签名、对各 App 的影响）。**不要在代码里预先实现。**
>
> **边界**：只在 `crates/domain/` 里写方案文档；不写实现；不改 `ports`、`api`、根目录 `Cargo.toml`、`scripts/`、`ci.yml`、`bindings/`。方案放在草稿 PR，通知编排者评审。

---

## 六、2026-12-07 评审后的修改要求（#19、#20、#21、#22）

### 评审结论摘要

| PR | 结论 |
|---|---|
| #20（B3c int8 验证） | 通过，可以合并 |
| #21（B3a pdfium 归档工作流，第一个 PR） | 通过，可以合并；第二个 PR 要等 Release 发布后 |
| #22（B3b Qwen NFC） | 需要修改：改成对所有模型统一预处理（NFC + 去首尾空白） |
| #19（B5 模型资产） | 数据和脚本认可；要按 #22 的修改复跑，并补两项说明 |

### 给 B3b（PR #22，保持开放，在原分支继续提交）

> 编排者评审了 #22：Qwen 加 NFC 后，组合附加符号样本的余弦从 0.75 升到 0.9995，PDF 风格正常文本的 token ID 全部与 HF 一致，实现和测试也对。但有两处要改：
>
> 1. **去掉“按池化方式决定要不要 NFC”的写法。** `Pooling::LastToken` 并不等于“这个模型的分词器需要 NFC”，你自己在注释里也写了这是个临时做法。改成**对所有模型统一预处理**：送进 llama 分词之前，正文先做 NFC 归一化。E5 的预编译字符映射本来就做 NFKC，先做 NFC 不改变它的 token ID（请用测试证明：对 B5 的样本，E5 在加了 NFC 前后的 token ID 完全一致）。这样 `embed` 里不再有按模型分支的代码，也不需要在 `EmbeddingProfile` 里加字段。
> 2. **同时去掉正文的首尾空白**（`char::is_whitespace`），在 NFC 之后。原因：B5 的复验（PR #19）显示 E5 在“PDF 风格的正常文本”上有 71/300 个向量低于 0.999，最低 0.9685，全部来自以空格或换行结尾的英文分块——llama.cpp 的 Unigram 分词会丢掉尾随空白，HF 会多保留一个空格 token；去掉尾随空白后的对照全部一致（0/222）。B3e 切分块时会在空白处断开，分块经常以空白结尾，所以必须处理。显式去掉首尾空白，比依赖某个 llama.cpp 版本的分词行为更稳，也让 E5 和 Qwen 的行为一致。
> 3. `count_tokens`、`embed_documents`、`embed_query` 对同样预处理后的文本计数和推理。去空白后正文为空时：`embed` 的行为要写清楚并有测试（建议返回 `InvalidArgument`；如果你选了别的，写明理由）。
> 4. 新增测试：（a）`e` 加组合重音和预组合 `é` 得到相同的 token ID 和相同向量（已有，保留，对 E5 也跑）；（b）正文加尾随空格、换行、前导空格，与不加时的向量逐元素相同；（c）超长边界（接受 `max_tokens`、拒绝 +1）在含尾随空白的输入上仍然成立。
> 5. 在 `embed` 的文档里写明这条预处理规则：NFC，再去首尾空白，对所有模型统一；改这条规则会改变已存向量，要和 llama.cpp 版本一样当作带版本号的规则对待（architecture.md §6.1 的 `format_version` 或模型的 `EmbeddingProfile` 之外的又一项，写进 PR 描述，由编排者决定记在哪个版本号上）。
> 6. 通知 B5 复跑，把修改前后的数据写进 PR 描述。

### 给 B5（PR #19，保持草稿）

> 编排者评审了 #19：转换（逐字节可复现）、150 条 PDF 风格样本的验证脚本和边缘输入记录都认可。请做三件事：
>
> 1. **按 #22 的新预处理复跑。** 参考向量一侧要对输入做同样的预处理（NFC，再去首尾空白）才是可比的，给 `b5_pdf_reference.py` 加一个明确的预处理步骤（在脚本里写清楚规则，和 #22 一致）。对 E5、Qwen 在 macOS CPU、macOS Metal、iOS 模拟器 Metal 三个后端各复跑一遍，更新 PR 描述里的表。
> 2. **补两项数据**：（a）去掉预处理后的“原样输入”对照保留，用来说明预处理前后的差异；（b）Qwen 在 CPU 和 iOS 模拟器 Metal 上，正常文本有 29/300 和 51/300 个向量低于 0.999（最低 0.9986 和 0.9983），token ID 全部一致，说明这是 Q8_0 权重与 FP32 参考之间的数值差异，不是分词差异。请给出：低于 0.999 的向量在长度、语言上有没有规律；同一批输入用 Qwen 的 FP16 或 Q4 GGUF（如果官方有）会怎样，作为对照，帮助判断 0.999 在 Q8_0 上是否合理。
> 3. 门槛由编排者判定，你只提供数据。不要创建 Release，不要上传 E5 文件。

### 给 B3a（PR #21）

> 编排者评审了 #21，通过：工作流结构、`dry_run` 默认开启、标签校验、重复标签检查、草稿 Release 的权限范围都对，`assemble-archives.py` 的 4 个测试我本机复跑通过，`xcode-27` 是 GitHub 官方的 Xcode 27.1（27A9275）托管 runner 标签，与你的构建环境一致。合并后：
> 1. 用 `workflow_dispatch` 触发，`tag=pdfium-8193-1`，先 `dry_run=true`，核对六个目标的构建都成功、汇集的清单和说明正确。把运行链接和核对结果写进 PR #21 的评论。
> 2. 然后 `dry_run=false` 创建**草稿** Release（草稿只有仓库协作者能看到）。**不要发布**，通知编排者；编排者请用户检查草稿后发布。
> 3. 发布后再开 PR 2（`archives.json`、`pdf.yml` 改用已发布归档，不留源码构建的回退分支），按本文第一节的说明做。

### 给 B3c（PR #20）和合并 agent

> #20 通过，可以合并。#21 通过，可以合并。#22 和 #19 等上面的修改完成后再验收。

---

## 七、2026-12-07 补充：§11 非产品后端门槛已确认，各 agent 的任务指令

用户已确认（2026-12-07）：`architecture.md` §11 的“模型转换一致性（正常文本）”分两档判定：

| 后端 | 判定 |
|---|---|
| 产品后端：iPhone 上的 Metal | 逐条余弦 ≥ 0.999，在 C1 的真机上判定 |
| 其他后端：macOS Metal、CPU、iOS 模拟器 | 平均 ≥ 0.999 且最低 ≥ 0.998，只记录，不卡发布 |

参考向量一侧和 core 用同样的文本预处理（NFC，再去首尾空白）。下面是各 agent 的指令（第六节已有的内容这里更新为最终版，以本节为准）。每份都可以单独复制转发。

### 7.1 给合并 agent

> mk-core 的 #20（B3c int8 验证）和 #21（B3a pdfium 归档工作流）已验收通过，可以合并：
> 1. 按 #20、#21 的顺序，每次一个。
> 2. 合并前确认 PR 上的 CI 全部通过；如果 `main` 已经变化导致冲突（只会是 `Cargo.lock`），通知对应的负责方 rebase，用 `cargo build` 重新生成 `Cargo.lock`，不手工合并。
> 3. 合并后删除对应的远端分支。
> 4. 完成后告诉编排者两个合并提交的 SHA，以及 `main` 上 CI 的结果。
>
> #22（B3b）和 #19（B5）还没验收，先不要合并。

### 7.2 给 B3b（PR #22，保持开放，在原分支继续提交）

> 编排者评审了 #22，请按下面修改。最终规则：**送进 llama 分词之前，对所有模型统一做 NFC 归一化，再去掉正文首尾的空白。**
>
> **为什么改**：
> - 现在的做法用“池化方式是 `LastToken`”来决定要不要做 NFC，这并不等于“该模型的分词器需要 NFC”，你自己在注释里也写了这是临时做法。
> - B5 的复验（PR #19）显示 E5 在 PDF 风格的正常文本上有 71/300 个向量低于 0.999，最低 0.9685，全部来自以空格或换行结尾的英文分块：llama.cpp 的 Unigram 分词丢掉尾随空白，HF 会多保留一个空格 token；去掉尾随空白后对照全部一致（0/222）。B3e 切分块时会在空白处断开，分块经常以空白结尾，所以必须处理。
>
> **要做的**：
> 1. 去掉按池化方式分支的写法。`embed` 里不再有按模型分支的代码，也不需要改 `EmbeddingProfile`、不改 `ports`。
> 2. `prepare_body`（或你重命名的函数）对所有模型：先 NFC，再去首尾空白（`char::is_whitespace`），顺序固定。`count_tokens`、`embed_documents`、`embed_query` 都用同样处理后的文本计数和推理，前缀保持原样。
> 3. E5 加了 NFC 不能改变它的结果：用测试证明，对 B5 的样本（`crates/embed/examples/` 下 B5 的语料脚本可参考，或你自己构造一组含组合字符、全角字符、兼容字符的样本），E5 加 NFC 前后的 token ID 完全一致。证明不了就停下来告诉编排者，不要自己决定。
> 4. 去空白后正文为空：返回 `InvalidArgument`，并有测试。（如果你认为应该是别的行为，写明理由，由编排者决定。）
> 5. 新增测试：
>    - `e` 加组合重音与预组合 `é` 得到相同的 token ID 和相同向量（已有，保留，对 Qwen 和 E5 都跑）；
>    - 正文加尾随空格、尾随换行、前导空格，与不加时的向量逐元素相同（两个模型）；
>    - 超长边界（接受 `max_tokens`、拒绝 +1）在带尾随空白的输入上仍然成立。
> 6. 在 `embed` 的文档（README 和代码注释）里写明这条预处理规则，并说明：改这条规则会改变已存向量，所以和 llama.cpp 的版本一样要当作带版本号的规则对待。**记在哪个版本号上由编排者决定**：你在 PR 描述里提出建议（`format_version`、`extractor_version` 都不合适，因为向量化规则既不是索引格式也不是提取规则；你判断是否需要在 `EmbeddingProfile` 之外新增一个预处理版本字段，这是接口变更，只提建议，不要实现）。
> 7. 通知 B5 复跑（#19 里的脚本），把修改前后 E5 和 Qwen 的正常文本数据写进 PR 描述。
> 8. 验证：`cargo test --locked -p mk-embed`（CPU）、`cargo test --locked -p mk-embed --features metal`、`cargo clippy --locked -p mk-embed --all-targets -- -D warnings`、Android 双 ABI 交叉编译；PR 上的 CI 全部通过。PR 描述里“实际验证”只写在当前提交上跑过的结果。

### 7.3 给 B5（PR #19，保持草稿）

> 编排者评审了 #19：转换（逐字节可复现）、分块预算复验、150 条 PDF 风格样本的验证脚本和边缘输入记录都认可。门槛已确认（见本节开头）。请做下面几件事，等 #22 按 7.2 修改完成后再复跑：
>
> 1. **预处理**：给 `b5_pdf_reference.py` 增加明确的预处理步骤（NFC，再去首尾空白），规则和 #22 一致，写在脚本和说明里。参考向量一侧和 `embed` 的输入必须用同样的预处理才可比。
> 2. **复跑**：E5、Qwen 在 macOS CPU、macOS Metal、iOS 模拟器 Metal 三个后端各复跑一遍。按新门槛判定并更新 PR 描述的表：
>    - 产品后端（Metal）逐条是否 ≥ 0.999；
>    - 其他后端平均是否 ≥ 0.999、最低是否 ≥ 0.998。
>    iPhone 真机的结果留给 C1，写“未验证”。
> 3. **原样输入对照保留**：同样的样本不做预处理，比较向量，说明预处理前后的差异（尤其是 E5 的尾随空白）。
> 4. **补一项分析**：Qwen 在 CPU 和 iOS 模拟器 Metal 上，有一部分向量低于 0.999（此前 29/300 和 51/300，最低 0.9986 和 0.9983），token ID 都一致，是 Q8_0 权重和 FP32 参考之间的数值差异。请分析：低于 0.999 的向量在长度、语言上有没有规律；如果官方有 Qwen 的 FP16 或其他量化版本的 GGUF，同一批输入对照一次，帮助判断 Q8_0 的差异是否合理。找不到就写“没有可用对照”。
> 5. **模型说明**：把边缘输入的已知偏差整理成表（输入、HF 的 token ID、GGUF 的 token ID、余弦、对产品的影响），放进随 E5 文件一起发布的 `MODEL.md`，Qwen 的偏差也写进目录数据说明。
> 6. 不要创建 Release，不要上传 E5 文件；托管和上传在门槛通过、用户确认后由编排者安排。

### 7.4 给 B3a（PR #21，合并后）

> 编排者评审了 #21，通过。合并后：
> 1. 用 `workflow_dispatch` 触发 `pdfium-archives`：`tag=pdfium-8193-1`，先 `dry_run=true`。核对六个目标都构建成功、汇集的清单（`pdfium-archives.json`）和 Release 说明正确，把运行链接和核对结果写在 PR #21 的评论里。
> 2. 核对无误后，再触发一次 `dry_run=false`，创建**草稿** Release（草稿只有仓库协作者能看到）。**不要发布。** 通知编排者，编排者请用户检查草稿的 13 个附件、SHA-256 和许可证后发布。
> 3. 发布后，另开分支 `feat/b3a-pdfium-archives-consume`，做第二个 PR：
>    - 新增 `crates/pdf/native/archives.json`：每个目标的下载地址（Release 附件的公开地址）和 SHA-256，从已发布的清单复制，不手写；
>    - `pdf.yml` 的 Linux 和 Android 任务改用 `install.sh <目标> <地址> <SHA-256> <缓存目录>`，缓存键用 SHA-256，**不再从源码构建，也不保留“下载失败就回退到源码构建”的分支**；
>    - 更新 `crates/pdf/README.md`；
>    - 验证：Linux CI 测试通过，记录冷缓存和命中缓存各自耗时；Android 两个 ABI 构建通过且静态链接和 16 KiB 对齐检查通过；本机用 `install.sh` 下载 `aarch64-apple-darwin` 归档后 `cargo test --locked -p mk-pdf` 通过；iOS 两个切片用下载的归档做 `--no-run` 构建。
> 4. 在 PR 描述里列出 B3f 需要的信息：每个目标归档的文件大小、解压后 `libpdfium.a` 的大小、许可证文件清单。

### 7.5 给 B3e（M2 方案）

> 见本文第五节，指令不变：现在开始写 M2 方案，**不写实现**。补充两点：
> 1. #22 之后 `embed` 对所有模型统一做“NFC 加去首尾空白”的预处理，`domain` 不重复做，传给 `embed` 的是分块原文。方案第 7 项按这一点写。
> 2. 方案写完、开草稿 PR（分支 `feat/b3e-m2-design`）后通知编排者评审；检索参数和查询超长的处理由用户拍板，拍板后才开始实现。

---

## 八、2026-12-07：#22 的疑问、#19 验收后的下一步

### 背景

B5 在 #19 里发现：对固定的 E5 GGUF，输入 `"ạ́"`（`a` 后面跟两个组合附加符号，顺序不是规范顺序）先做 NFC 后，正文 token ID 从 `[392, 7035]` 变成 `[125576, 4868]`。7.2 第 3 条要求“E5 加 NFC 前后 token ID 完全一致”，这个前提不成立。

编排者的判断：这条前提本身定得过严，不是方案的问题。NFC 只改变表示，不改变文本的含义（规范等价）；E5 的原分词器对同一段文字的不同规范写法给出不同的 token，先做 NFC 反而让 E5 对规范等价的输入得到相同的向量，和 Qwen 的情况一样。要验证的应该是：**同样预处理后的输入，GGUF 的 token ID 与原模型的 token ID 一致**，而不是“预处理前后一致”。预处理仍然对所有模型统一（NFC，再去首尾空白），不按模型分支。

预处理规则改变会改变已存向量，要带版本号。编排者提出了提案 `docs/proposals/2026-12-07-embedding-preprocessing-version.md`（给 `EmbeddingProfile` 增加 `preprocessing_version`），待用户确认。#22 的预处理实现不依赖这个提案，可以先完成并合并。

### 8.1 给 B3b（PR #22，在原分支继续提交）

> 编排者已评估你遇到的问题（E5 加 NFC 后部分组合字符的 token ID 改变）。结论：**按 7.2 的方案继续，对所有模型统一做“NFC，再去首尾空白”**；7.2 第 3 条的前提作废，改成下面的验证。
>
> 1. 去掉按池化方式分支的写法，对所有模型统一预处理，顺序：NFC，再去首尾空白（`char::is_whitespace`）。前缀原样拼接。`count_tokens`、`embed_documents`、`embed_query` 用同样处理后的文本。
> 2. 去空白后正文为空：返回 `InvalidArgument`，并有测试。
> 3. 测试（两个模型都跑）：
>    - 规范等价的输入得到相同的 token ID 和相同的向量：`e` 加组合重音与预组合 `é`；`a` 加 U+0301 加 U+0323 与 `a` 加 U+0323 加 U+0301；
>    - 正文加尾随空格、尾随换行、前导空格，与不加时的向量逐元素相同；
>    - 超长边界（接受 `max_tokens`、拒绝 +1）在带尾随空白、带组合字符的输入上仍然成立。
> 4. **不要**再证明“E5 加 NFC 前后 token ID 不变”。与原模型的对照由 B5 做：原模型一侧使用同样预处理后的输入（见 8.2）。
> 5. 在 `embed` 的 README 和代码注释里写明这条预处理规则，并注明“改这条规则会改变已存向量，版本号见提案 2026-12-07-embedding-preprocessing-version（待评审）”。**不要**在本 PR 里加 `preprocessing_version` 字段或常量，等提案通过后另开 PR。
> 6. 做完通知 B5 复跑，PR 描述里写当前提交上实际运行的验证：`cargo test --locked -p mk-embed`、`cargo test --locked -p mk-embed --features metal`、`cargo clippy --locked -p mk-embed --all-targets -- -D warnings`、Android 双 ABI，以及 PR 上的 CI。

### 8.2 给 B5（PR #19，保持草稿）

> 编排者验收了你这一轮的工作：原样输入对照、Qwen 的 F16 对照（F16 的余弦在 0.9999992 以上，说明 Q8_0 下低于 0.999 的部分是量化带来的数值差异，不是分词或实现问题）、Qwen 偏差记录和 E5 的 `MODEL.md` 都认可。你发现的 E5 NFC 问题，编排者的结论见本节背景：验证方式改为“同样预处理后的输入，GGUF 与原模型的 token ID 一致”。
>
> 等 B3b 按 8.1 更新 #22 后：
>
> 1. **正式复跑**：用 #22 的最新提交，对 E5、Qwen 在 macOS CPU、macOS Metal、iOS 模拟器 Metal 三个后端复跑 150 条 PDF 风格样本。原模型一侧使用同样预处理（NFC，再去首尾空白）后的输入。按门槛判定：
>    - 产品后端（Metal）：逐条 ≥ 0.999 的情况分别给出 macOS Metal 和 iOS 模拟器 Metal 的结果；iPhone 真机留给 C1，写“未验证”；
>    - 其他后端：平均 ≥ 0.999 且最低 ≥ 0.998。
> 2. **token ID 对照**：预处理后的输入，GGUF 与原模型的完整 token ID 一致的比例，两个模型分别给出；不一致的逐条列出。
> 3. **边缘输入**：`"ạ́"` 等组合字符样本，在预处理后，GGUF 与原模型的 token ID 和余弦；规范等价的两种写法是否得到相同的向量。
> 4. 更新 `MODEL.md`（E5）和 Qwen 的偏差说明，以预处理后的结果为准，原样结果作为对照保留。
> 5. 如果预处理后 E5 在正常文本上仍然达不到门槛，不要改转换或分词，把数据交给编排者。
> 6. 不要创建 Release，不要上传 E5 文件。

### 8.3 给 B3a（草稿 Release `pdfium-8193-1`）

> 草稿 Release 已经创建（13 个附件），但它是 `dry_run=false` 那次**重新构建**的产物，归档的字节和 SHA-256 与你在 PR #21 评论里核对的 dry-run 产物不同（例如 `aarch64-apple-ios` 的大小从 7044425 变成 7044418）。请在发布之前，对**草稿里的附件**重做一遍核对：
>
> 1. 下载草稿的 13 个附件，逐个重算 TGZ 的 SHA-256，与 `.sha256` 文件、`pdfium-archives.json`、Release 说明里的校验表一致；
> 2. 每个归档的 `TARGET`、`REVISION`、`VERSION`、`args.gn`、补丁哈希、许可证文件清单与固定输入一致；Apple 三个目标的平台标识和最低版本（27.0），Android 和 Linux 的 ELF 架构；
> 3. 用草稿里的 `aarch64-apple-darwin` 归档通过 `install.sh`（地址用草稿附件的下载地址，或下载后用本地路径）安装，`cargo test --locked -p mk-pdf` 通过；
> 4. 把结果写成 PR #21 的新评论，并说明两次构建的归档不能逐字节复现（原因如果知道也写上）。
> 5. 不要发布。编排者确认核对结果后，请用户发布。

### 8.4 给编排者自己的待办

- 提案 `2026-12-07-embedding-preprocessing-version` 等用户确认；确认后写 `ports` 修改的任务说明（由 `ports` 的负责方按“夹具和 Fake → 一致性测试 → 真实实现”的顺序做）。
- 评审 B3e 的 M2 方案（PR #23，草稿）。

---

## 九、2026-12-07：预处理版本提案已批准；B3e M2 方案评审

### 9.1 给 `ports` 的负责方：增加 `preprocessing_version`，写明 `put_vectors` 语义

> 提案 `docs/proposals/2026-12-07-embedding-preprocessing-version.md` 已批准（MineKnowledge 仓库，只读），api-v0 §15 已同步。在 mk-core 从最新 `main` 开分支 `feat/ports-preprocessing-version`，一个 PR 完成：
>
> 1. **`ports`**：
>    - `EmbeddingProfile` 增加 `pub preprocessing_version: u32`，注释照提案第 1 条（版本 1：NFC，再去首尾空白；前缀原样拼接；不同版本的向量不可比）。
>    - `EmbedderFactory::load` 的注释：`descriptor.profile.preprocessing_version` 不是实现支持的版本时返回 `InvalidArgument`。`Embedder` 的注释写明预处理在 `embed` 里做、`count_tokens` 对预处理后的正文计数、预处理后正文为空返回 `InvalidArgument`。
>    - `put_vectors` 的注释：原子地替换文档在该 profile 下的全部向量，按分块写入顺序一一对应；数量不等于分块数或维度不符返回 `InvalidArgument`；失败时保留原来的向量；同样的参数重复调用结果相同。`vector_profiles` 的注释：只列出向量完整的 profile。
>    - Fake：`FakeEmbedderFactory` 同样拒绝不支持的版本；`FakeEmbedder` 按版本 1 的规则预处理正文（NFC，再去首尾空白；`unicode-normalization =0.1.26`），预处理后为空返回 `InvalidArgument`。
>    - 一致性套件：`embedder_factory_suite` 增加“版本不符返回 `InvalidArgument`”；`embedder_suite` 增加“尾随空白和规范等价写法得到相同向量”“预处理后为空返回 `InvalidArgument`”；`index_store_suite` 增加“只有 `preprocessing_version` 不同的两个 profile，向量互不影响”“`put_vectors` 数量不符失败后原来的向量还在”。每个新用例都要有一个故意写错的实现证明套件能发现错误（沿用 A4 的做法）。
> 2. **为了让 `main` 保持能编译和通过**，同一个 PR 里做下面这些机械修改（编排者已授权，只做到能编译、能通过的程度，不改其他行为）：
>    - 所有构造 `EmbeddingProfile` 的地方加 `preprocessing_version: 1`（`crates/embed`、`crates/index` 的源码、测试和 example）；
>    - `crates/index`：表结构的 profiles 表加一列，并加入唯一约束；读写 profile 时带上这一列；`format_version` 不变（第一版没有已存数据，不写迁移）；
>    - `crates/embed`：导出 `pub const PREPROCESSING_VERSION: u32 = 1;`，`LlamaEmbedderFactory::load` 校验版本，不符返回 `InvalidArgument`（预处理本身由 PR #22 实现，不在本 PR 里做）；
>    - 如果 `crates/api` 的 Fake 目录（`fixtures/embedding_models.json` 和读取它的代码）构造了 ports 的 `EmbeddingProfile`，同步加字段，值为 1。
> 3. 验证：`cargo test --workspace --exclude mk-pdf --exclude mk-embed`、`cargo test --locked -p mk-ports --all-features`、`cargo test --locked -p mk-index`、`cargo test --locked -p mk-embed`（本机有原生工具链时）、`cargo clippy` 同样范围 `-D warnings`、`python3 scripts/check-deps.py`、`scripts/check-bindings.sh`（绑定必须没有变化）。PR 上的 CI 全部通过。
> 4. 和 PR #22 的先后：两者都改 `crates/embed`。谁后合并谁 rebase；#22 的预处理实现和本 PR 的版本校验不冲突。
> 5. 改动涉及 B3b（`embed`）、B3c（`index`）的目录，PR 描述里列出每处改动，便于它们核对；不要改这些 crate 的其他行为。

### 9.2 B3e M2 方案的评审结论

方案（PR #23）整体认可：数据模型、按文档和批次恢复、下载与原子安装、`Embedder` 缓存与检索优先、切换状态机、坐标换算、测试矩阵和 M2a/M2b/M2c 的拆分都合理。`display_rects` 四种旋转的换算公式编排者逐条推导过，正确。下面是逐项结论：

| 方案 §10 的提议 | 结论 |
|---|---|
| 检索结果增加 `semantic_status`（对外接口新增字段） | **待用户决定**，编排者建议不加（见 9.4 第 1 项） |
| `put_vectors` 原子替换、`vector_profiles` 只列完整集 | 采纳，并入 9.1 的 `ports` 修改 |
| 新增 `PortError::OutboundDenied`，策略拒绝时不再尝试下一个镜像 | **不采纳**。目录里的地址都是 https 常量，策略拒绝只可能来自某个镜像的重定向，换下一个镜像正是想要的行为；按 `ModelDownloadFailed` 处理，尝试下一个地址 |
| 向量输入版本 `input_version` | 已由批准的提案实现，字段名是 `preprocessing_version`，按 9.1 使用 |
| 输入边界：纯空白正文 | `embed` 预处理后为空返回 `InvalidArgument`（已写进 api-v0 §15）。`domain` 不应产生纯空白分块，见 9.3 第 1 项 |
| 取消向量化任务后，尚未完成的成员记为失败（错误码 `Cancelled`），可用 `retry_failed` 重新开始 | 采纳。向量库的状态只有空、就绪、向量化中、部分失败四种，这样处理和现有状态一致。编排者把它写进 api-v0 §5 |
| 只有成功的检索（含零命中、只做了关键词检索）写历史，失败和取消不写 | 采纳，写进 api-v0 §6 |
| 模型切换提交后、清理期间取消返回 `NotAllowed` | 采纳，写进 api-v0 §9 |
| 剩余空间的查询 | 采纳“由组合根注入”的做法：`domain` 的构造参数接收一个查询可用空间的函数或 trait，`domain` 里不写平台相关的代码（architecture.md §4.4），测试注入假值；真实实现由 B3f 提供 |

### 9.3 给 B3e

> 编排者评审了 M2 方案（PR #23），整体认可，结论见 MineKnowledge `B3-followups-2026-12-06.md` 第 9.2 节。还有几项要等用户决定（9.4），决定后编排者通知你开始 M2a。在等待期间先做：
>
> 1. **M1 的一个修正（单独开小 PR，分支 `fix/b3e-m1-whitespace`）**：
>    - 分块不产生只含空白的分块（这种分块对关键词检索和向量化都没有用，`embed` 会拒绝它）。其余分块的 ID 不变（ID 由文档级偏移决定）。`chunker_version` 仍是 1（第一版没有发布）。
>    - “没有文字层”的判定改为：所有页面去掉空白后都为空，才记为 `PdfNoText`。pdfium 会给扫描页生成空白字符，只看“文字是否为空字符串”会把这类扫描版 PDF 当成有文字的 PDF。编排者会同步改 api-v0 §15 的那句注释。
>    - 测试：纯空白页不产生分块；全部页面只有空白时导入结果为 `PdfNoText`；混合页的分块 ID 与修改前相同。
> 2. **更新方案文档**：按 9.2 改 §10（`OutboundDenied` 不采纳、`input_version` 改为 `preprocessing_version`、剩余空间由构造参数注入），等用户决定 9.4 后再补 §6 的最终参数。
> 3. 不开始 M2 的实现。

### 9.4 需要用户决定的事项（用户 2026-12-07 已决定：三项都按编排者的建议）

1. **检索时语义路没执行的原因要不要告诉 App。** 方案建议在 `SearchCoverage` 里新增 `semantic_status`（区分“模型没下载”“没有已向量化的文档”“模型加载失败”“查询太长”），这是对外接口的新增字段（小版本，App 要相应改界面）。编排者建议**第一版不加**：api-v0 §6 已经规定“模型没下载时只做关键词检索，`semantic_docs` 为 0”，App 可以从 `EmbeddingModelService` 知道模型是否下载；加载失败和查询太长都很少见，第一版统一提示“本次未使用语义检索”即可。
2. **检索参数**：每路候选取 `max(50, limit)`；RRF 常数 `k = 60`；同一个分块同时出现在两路候选里才算 `Both`。编排者建议照方案采纳。
3. **查询超过模型的最大 token 数**：只做关键词检索，`semantic_docs` 为 0，照常写历史。编排者建议采纳；如果第 1 项不加新字段，App 看到的就是“本次未使用语义检索”。

---

## 十、2026-12-07：M2 的三项决定；新增“数字状态码”提案

### 10.1 结论

- 9.4 的三项用户都按建议决定：**不加 `semantic_status`**；每路候选 `max(50, limit)`、RRF `k = 60`、同一分块两路都命中才是 `Both`；查询超长只做关键词检索，`semantic_docs` 为 0，照常写历史。api-v0 §6 已写入。
- 用户新增要求：各类执行结果（未执行、失败、成功等）以数字状态码向外传递，代码里不含错误描述文字。编排者起草了提案 `docs/proposals/2026-12-07-numeric-status-codes.md` 和状态码表 `docs/status-codes.md`，**待用户确认**。这是对外接口的大改动，会影响 `domain` 的错误和状态类型。

### 10.2 给 B3e

> M2 方案的三项待定事项已由用户决定（MineKnowledge `docs/api-v0.md` §6 已写入）：不新增 `semantic_status`；两路各取 `max(50, limit)` 个候选，RRF `k = 60`，同一分块同时出现在两路候选里才标 `Both`；查询超过最大 token 数时只做关键词检索，`semantic_docs` 为 0，照常写历史。
>
> 另外，用户要求把错误和各类状态统一成数字状态码，并且代码里不含错误描述文字。编排者的提案 `docs/proposals/2026-12-07-numeric-status-codes.md`（状态码表 `docs/status-codes.md`）正在等用户确认，它会改 `ErrorInfo`、各种状态枚举，以及 `domain` 构造错误的方式。所以：
>
> 1. 先完成 9.3 的两件事：M1 的空白分块修正（单独小 PR）、更新方案文档（§6 写入上面三项决定，§10 按 9.2 修改）。
> 2. M1 修正的 PR 里**不要新增**任何带描述字符串的错误构造；已有的不用现在改，等提案通过后统一改。
> 3. **M2a 先不要开始写**，等编排者通知状态码提案的结论；通过后 M2a 直接按新接口写，避免返工。

---

## 十一、2026-12-07：数字状态码提案已批准，各 agent 的下一步

用户已批准提案 `docs/proposals/2026-12-07-numeric-status-codes.md`（第 6 节四项都按建议）。已同步：`docs/status-codes.md`（状态码表）、`docs/api-v0.md`（§1.6 `Status`、§1.8、各状态记录、§12、§13 `AdapterError`、§15 第 7 条）、`docs/architecture.md` §5.2、`AGENTS.md` §3.7（错误和状态只用数字状态码，代码里不写错误描述）。

### 11.1 顺序

| 步骤 | 内容 | 负责方 | 依赖 |
|---|---|---|---|
| P1 | `EmbeddingProfile.preprocessing_version`（9.1） | `ports` 负责方 | 无，进行中 |
| P2 | `ports` 增加状态码表模块，`PortError` 去掉描述文字 | `ports` 负责方 | P1 合并后 |
| P3 | `api` 改用 `Status`、状态记录、数字 `AdapterError`；Fake、契约用例、绑定；版本 `0.2.0` | `api` 负责方 | P2 |
| P4 | `domain` 改用状态码，去掉错误描述字符串 | B3e | P2；可与 P3 并行 |
| P5 | `pdf`、`embed`、`index`、`llm` 去掉自己 crate 里的错误描述字符串 | B3a、B3b、B3c、B3d | P2 |
| P6 | 发布 `0.2.0-rc.1` | 合并 agent 触发发布流水线，用户确认 | P3、P4、P5 |

**状态码表只有一份，放在 `ports`**：`domain` 和 `api` 都依赖 `ports`，表放在这里，两边共用，不各写一份。

### 11.2 给 `ports` 的负责方（P2，在 9.1 的 PR 合并之后另开分支 `feat/ports-status-codes`）

> 用户已批准“错误和各类执行状态统一用数字状态码、代码里不写错误描述”（MineKnowledge `docs/proposals/2026-12-07-numeric-status-codes.md`，状态码表 `docs/status-codes.md`，规则见 `AGENTS.md` §3.7）。请在 `ports` 里：
>
> 1. 新增模块 `status`（`crates/ports/src/status.rs`，公开）：
>    - 状态码表里每个码一个常量，名字用表里的标识（例如 `pub const NOT_FOUND: u32 = 40400;`），数值和表完全一致；
>    - `pub fn retryable(code: u32) -> bool`：按表的“可重试”列；1xxxx、2xxxx 返回 false；
>    - 测试：常量没有重复；每个码的第一位在 1、2、4、5 之内；`retryable` 与表一致（把表的“可重试”列写成测试数据）。
> 2. `PortError`：去掉所有 `#[error("…")]` 描述，增加 `pub fn code(&self) -> u32`（每个变体映射到状态码表里最接近的码，例如 `Io(_)` → `FILE_UNREADABLE` 还是 `INTERNAL` 由你按 `error.rs` 里现有的对照表确定，写成注释表）；`Display` 只输出 `E` 加状态码。携带的非文字数据（`io::ErrorKind`、`EmbeddingFailure`）保留。
> 3. 一致性套件的 `SuiteError::Violation("…")` 是测试断言，**不在范围内**，保持不变。
> 4. 验证：`cargo test --locked -p mk-ports --all-features`、整仓测试和 clippy（排除 `mk-pdf`、`mk-embed`）、`scripts/check-bindings.sh`（绑定必须没有变化）、PR 上的 CI 全部通过。
> 5. 不改 `api`、`domain` 和各实现 crate（它们在 P3～P5 里改）。如果改 `Display` 导致别处的测试断言失败，只改那些测试的断言，不改行为，并在 PR 描述里列出。

### 11.3 给 `api` 的负责方（P3，P2 合并后，分支 `feat/api-status-codes`）

> 用户已批准“错误和各类执行状态统一用数字状态码、代码里不写错误描述”。按 MineKnowledge 的 `docs/api-v0.md`（2026-12-07 修订版：§1.6、§1.8、§3～§11 的状态记录、§12、§13）和 `docs/status-codes.md` 修改 `crates/api`：
>
> 1. **类型**：`ErrorInfo` 改为 `Status { code: u32, retryable: bool }`，删除 `detail`；`CoreError::Failure { status }`；`EmbeddingState`、`LibraryStatus`、`TurnStatus`、`DownloadState`、`JobState`、`ImportOutcome`、`ConnectionTestResult`、`BackgroundRunOutcome` 改为 api-v0 写的“`status` 加可选数据字段”的记录，删除 `PauseReason`；`AdapterError` 改为 `{ code: u32 }`，删除 `Io`、`Unexpected` 的 `detail`；未声明的回调错误转成 50000。状态码常量和 `retryable` 用 `mk_ports::status`，`api` 里不再写一份。
> 2. **代码里不写错误描述**（`AGENTS.md` §3.7）：去掉 `crates/api/src` 里所有 `#[error("…")]`、`ErrorInfo::new(…, "…")` 的描述字符串（现在在 `error.rs`、`adapters.rs`、`fake_errors.rs`、`state.rs`、`services/{chats,documents,jobs,providers}.rs`）。
> 3. **Fake 和契约**：Fake 按新类型返回；`crates/api/contract/cases/*.json` 里的错误码名字和状态枚举改为数字状态码与数据字段（这些用例由你负责）；Rust 和 Kotlin 两个契约执行器同步修改；每个数据字段“在哪些状态码下必有”加断言。
> 4. **绑定和版本**：重新生成 `bindings/`；根目录 `[workspace.package] version` 改为 `0.2.0`（`scripts/check-bindings-version.sh` 要求绑定变化时版本号同时变化）。这是大版本变更，PR 标题和描述写明。
> 5. **验证**：`cargo test -p mk-api`、`scripts/run-contract-rust.sh`、`scripts/run-contract-kotlin.sh`、整仓测试和 clippy（排除 `mk-pdf`、`mk-embed`）、`scripts/check-bindings.sh`、`scripts/check-bindings-version.sh origin/main`、`scripts/build-ios-fake.sh`；PR 上的 CI 全部通过。
> 6. 不改 `ports`、`domain` 和各实现 crate。

### 11.4 给 B3e（P4；现有的 9.3、10.2 继续有效）

> 用户已批准数字状态码提案（`docs/proposals/2026-12-07-numeric-status-codes.md`、`docs/status-codes.md`、`AGENTS.md` §3.7）。顺序：
>
> 1. 先完成 9.3：M1 空白分块的修正（小 PR）、更新 M2 方案文档。
> 2. **P2 合并后**，另开分支 `refactor/b3e-status-codes`：`domain` 的错误和状态改用状态码——`types.rs` 里的 `ErrorCode` 枚举和带 `detail` 的 `ErrorInfo` 改为 `{ code: u32, retryable: bool }`（常量和 `retryable` 用 `mk_ports::status`）；去掉所有构造错误时的描述字符串（现在在 `documents.rs`、`jobs.rs`、`lib.rs`、`store.rs`、`types.rs`）；`PortError` 到状态码的映射只在 `domain` 边界做一次。M1 的测试按新类型改断言，行为不变。
> 3. 这个 PR 合并后，开始 M2a，按 M2 方案、9.2 的结论和新的状态码写。

### 11.5 给 B3a、B3b、B3c、B3d（P5，P2 合并后，各自一个小 PR）

> 用户已批准“错误和各类执行状态统一用数字状态码、代码里不写错误描述”（`AGENTS.md` §3.7）。P2（`ports` 的状态码表）合并后，检查你负责的 crate：
>
> 1. 生产代码里不能有错误描述字符串：`#[error("…")]`、构造错误时传入的描述、把第三方库的错误信息转成字符串保存或传递。已知的一处：`crates/llm/src/download.rs` 的 `attempt.error("model download redirect rejected")`（B3d：改为传一个只携带状态码的错误类型）。其余由你按 `AGENTS.md` §3.7 第 6 条的关键词自查。
> 2. **不在范围内**：测试断言、`build.rs` 和脚本的报错、`expect("…")` 这类程序错误断言。
> 3. 行为不变，测试全部通过；PR 描述里列出改了哪些地方、哪些按规则保留。
> 4. 你们手上还在进行的任务（B3a 8.3、B3b 8.1）照常做，不受影响；P5 另开分支。

### 11.6 给合并 agent

> 合并顺序（每次一个；`Cargo.lock` 冲突让负责方 rebase 后用 `cargo build` 重新生成）：
>
> 1. B3e 的 M1 空白分块修正（验收后）；PR #22（B3b，验收后）；`ports` 的 P1（9.1，验收后）。#22 和 P1 都改 `crates/embed`，后合并的一方先 rebase。
> 2. P2（`ports` 状态码）→ P3（`api`）和 P4（`domain`）→ P5（四个实现 crate）。
> 3. 全部合并后，用 `release.yml` 发布 `0.2.0-rc.1`：发布前先告诉编排者，由用户确认后再触发。
>
> 每个 PR 都要先经编排者验收，再合并。

---

## 十二、2026-12-07 验收结果和下一步

### 12.1 验收结果

编排者复验了 `main`（`0440a85`）和各开放 PR。`main` 上：`cargo fmt`、`clippy -D warnings`、整仓测试（排除 `mk-pdf`、`mk-embed`）137 项、依赖图、绑定检查全部通过；`ports` 的状态码常量与 `docs/status-codes.md` 逐项核对一致（52 个码，数值和可重试列都相同）；`domain`、`ports`、`index`、`pdf` 里没有错误描述字符串。

| PR | 内容 | 结论 |
|---|---|---|
| #22、#24、#25、#26、#28、#31、#32（已合并） | B3b 统一预处理；B3e M1 空白分块；`ports` 的预处理版本和状态码；`domain` 的状态码；检查点校验；Fake 测试 | 事后复验通过（合并时没有等编排者验收，见 12.2） |
| #30 | `api` 数字状态码，0.2.0 | **通过**。48 个 `mk-api` 测试、Rust 契约、绑定检查、版本检查 `0.1.0 → 0.2.0` 我都复跑通过，Kotlin 契约由 CI 通过 |
| #29、#27 | `llm` 重定向错误改用状态码；`embed` 的 Metal 补丁去掉一条日志 | **通过** |
| #33 | B3e M2a（向量库、向量化、模型下载） | **通过**。44 个 `domain` 测试通过，M2a 的 19 个场景连续跑 10 轮没有一次失败 |
| #23 | M2 方案 | **通过**，已吸收评审结论 |
| #19 | B5：统一预处理后的复验 | **通过**，见 12.3 |
| #21 的草稿 Release `pdfium-8193-1` | pdfium 归档 | B3a 已复核 13 个附件，**等用户发布** |

**对 #30 的修改**：`AdapterError` 在 UniFFI 里必须是枚举，所以实现是 `AdapterError::Failure { code }`（和 `CoreError` 一样只有一个变体），不是 api-v0 原来写的记录。编排者已把 api-v0 §13 改成这样。

**取消 #30 自设的合并门槛**：#30 的描述写“合并前需要 iOS App 工作流运行成功”。现在没有 App 仓库，B1 也还没开始，没有消费方会被 0.2.0 的变更破坏，这个条件不需要。#30 可以合并。

### 12.2 对所有 agent 的流程提醒

> 已合并的 #22、#24、#25、#26、#28、#31、#32 在合并前没有经过编排者验收，违反了“每个 PR 先经编排者验收，再合并”。这次事后复验没有发现问题，下不为例：**只合并编排者在对话里明确标为“验收通过”的 PR。** 编排者的验收结论会写在本文第十二节和给你的指令里。拿不准的 PR 先问，不要合并。

### 12.3 B5 的结论

统一预处理后（NFC，再去首尾空白）：
- E5：三个后端的 450 个完整 token ID 全部与原模型一致，300 个向量全部 ≥ 0.999（最低 0.99982），原来 71 个不达标的向量没有了。
- Qwen：macOS Metal 300 个向量全部 ≥ 0.999（最低 0.99932）；CPU 和 iOS 模拟器按其他后端的门槛（均值 ≥ 0.999 且最低 ≥ 0.998）通过，最低 0.99864 和 0.99835。token ID 全部一致。

满足 §11 的“模型转换一致性（正常文本）”，iPhone 真机的判定留给 C1。E5 的 GGUF 现在可以上传，等用户确认（见 12.5）。

### 12.4 下一步指令

**给合并 agent**

> 编排者验收通过的 PR：#30、#29、#27、#19、#23、#33。按这个顺序合并，每次一个，合并后删除分支：
> 1. **#30 先合并**。它把 workspace 版本改成 `0.2.0`，会让所有其他分支的 `Cargo.lock` 冲突。
> 2. 其余的 PR 逐个通知负责方 rebase 到最新 `main`（冲突只会在 `Cargo.lock`，用 `cargo build` 重新生成，不手工合并），CI 通过后再合并：#29（B3d）→ #27（B3b）→ #19（B5）→ #23（B3e 方案文档）→ #33（B3e M2a）。
> 3. **#30 的描述写着“合并前需要 iOS App 工作流成功”，这条门槛编排者取消**（没有 App 仓库，没有消费方）。
> 4. 全部合并后告诉编排者各合并提交的 SHA 和 `main` 上 CI 的结果。**不要发布版本**：发布 `0.2.0-rc.1` 要用户确认。

**给 B3e**

> #33（M2a）和 #23（方案）验收通过，请按上面的顺序配合 rebase。接着开始 M2b（模型切换），按方案 §5 的状态机和 §8、§9：分支 `feat/b3e-m2b`，在 M2a 合并后基于最新 `main` 开始。要点：估算和拒绝条件（`InvalidArgument`、`JobConflict`、`StorageFull`）、下载依赖、抢占（`Paused { Preempted }` 即状态码 10301）、取消只清目标向量、提交前取消和提交后取消（40300）、重启恢复、提交后旧查询保持可用直到结束再清理。测试按方案 §8 的测试矩阵里 M2b 相关的行。M2c（检索和历史）在 M2b 合并后再开始。

**给 B3b、B3d**：#27、#29 通过，等合并 agent 通知 rebase。B3b 之后没有待办；B3d 之后没有待办。

**给 B5**：#19 通过，等合并 agent 通知 rebase。用户确认后（12.5）准备 E5 的草稿 Release：标签 `models-multilingual-e5-small-1`，附件 `multilingual-e5-small-Q8_0.gguf`、`SHA256SUMS`、`LICENSE`、`NOTICE`、`MODEL.md`，用草稿 Release（不发布），SHA-256 必须是 `613d25eb9e37f15dcac006d3172dbce1b66b05e784fd96d5ef3c28417db84159`；创建后匿名核验之前先通知编排者，发布由用户做。

**给 B3a**：#21 通过并已合并。草稿 Release 等用户发布。发布后另开分支 `feat/b3a-pdfium-archives-consume`，做第二个 PR（本文 7.4 第 3 项）。

### 12.5 需要用户做的两件事

1. **发布 pdfium 草稿 Release `pdfium-8193-1`**：B3a 已复核 13 个附件。两次构建里 `libpdfium.a` 及所有归档成员的内容逐字节相同，只有 tar 成员时间戳和 gzip 头不同，发布和消费用草稿清单里实际的 SHA-256。
2. **确认上传 E5 模型**：B5 的验收门槛已达到，可以把 `multilingual-e5-small-Q8_0.gguf` 作为 mk-core 的 Release 附件发布。

---

## 十三、2026-12-07 合并结果验收

### 13.1 结果

`main` 在 `95cced0`（版本 `0.2.0`），#30、#29、#27、#19、#23、#33 已按顺序合并。编排者在 `main` 上复验：`cargo fmt`、`clippy -D warnings`、整仓测试（排除 `mk-pdf`、`mk-embed`）161 项、依赖图及自测、绑定检查、Rust 契约测试全部通过；`mk-pdf` 用**已发布的** `aarch64-apple-darwin` 归档（经 `install.sh` 下载，核对 SHA-256）12 项测试通过；`mk-core` 的非测试源码里没有 `#[error(`、`detail`、`ErrorInfo`、`ErrorCode`。`main` 上 ci、contract、domain、llm、ports 工作流都通过。

两个 Release 都已发布，匿名下载核对：`pdfium-8193-1` 的 `pdfium-archives.json` 列出六个目标，darwin 归档的 SHA-256 与清单一致；`models-multilingual-e5-small-1` 的 GGUF 为 132441760 字节，SHA-256 `613d25eb…84159`，和 `SHA256SUMS`、B5 验收值一致。

### 13.2 待处理

1. **远端还有 8 个已合并的分支没有删除**：`feat/b3b-qwen-nfc`、`feat/b3c-index`、`feat/ports-preprocessing-version`、`feat/ports-status-codes`、`fix/b3e-m1-whitespace`、`fix/b3e-status-checkpoints`、`fix/fake-persist-recovery-test`、`refactor/b3e-status-codes`。
2. **`mk-app-ios` 仓库是公开的**（编排者建议私有）。公开仓库不要提交签名团队 ID、证书、描述文件和任何令牌（AGENTS.md §2.6）；如果用户希望私有，在仓库设置里改。
3. B3a 的第二个 PR（`pdf.yml` 改用已发布的归档）还没有开始。

### 13.3 下一步指令

**给合并 agent**

> 编排者验收通过 #30、#29、#27、#19、#23、#33 的合并结果。接着：
> 1. 删除上面 13.2 第 1 项列出的 8 个已合并的远端分支（先确认每个分支都已在 `main` 里：`git merge-base --is-ancestor origin/<分支> origin/main`）。
> 2. 保留 `feat/b3e-m2b`（#34，进行中）。
> 3. **发布 `0.2.0-rc.1` 前先等用户确认**，不要自己触发 `release.yml`。

**给 B3a**

> `pdfium-8193-1` 已发布。请开分支 `feat/b3a-pdfium-archives-consume`，做第二个 PR（本文 7.4 第 3、4 项）：
> - 新增 `crates/pdf/native/archives.json`，每个目标的下载地址（`https://github.com/CHEN010615/mk-core/releases/download/pdfium-8193-1/<文件名>`）和 SHA-256，从已发布的 `pdfium-archives.json` 复制，不手写；
> - `pdf.yml` 的 Linux 和 Android 任务改用 `install.sh <目标> <地址> <SHA-256> <缓存目录>`，缓存键用 SHA-256，**不再从源码构建，也不保留回退分支**；
> - 更新 `crates/pdf/README.md`；
> - 记录冷缓存和命中缓存各自的耗时，Android 两个 ABI 的静态链接和 16 KiB 对齐检查继续通过；
> - 在 PR 描述里列出 B3f 需要的信息：每个目标归档的字节数、解压后 `libpdfium.a` 的大小、许可证文件清单。
> - 编排者已核对：已发布归档的 SHA-256 与清单一致，`mk-pdf` 用 darwin 归档 12 项测试通过。

**给 B3e**

> M2a 和方案已合并。继续 M2b（#34）：做完把 PR 从草稿转为正式 PR，通知编排者验收；验收通过前不要合并。M2c 在 M2b 合并后开始。

**给 B5**

> #19 已合并，E5 的 Release 已发布，编排者已匿名下载并核对 SHA-256。B5 完成，没有待办。

**给 iOS agent（B1）**

> 任务说明见 `docs/plans/tasks/B1-ios-app.md`。`mk-app-ios` 仓库已创建（目前是公开的，不要提交签名团队 ID、证书和令牌）。`0.2.0-rc.1` 发布前先按任务说明的“开工条件”用本地构建的 Fake XCFramework 搭工程。开工前先回答任务说明 §1 的两项，交给编排者。

### 13.4 编排者的待办

- B3f 的任务说明（`B3f-api-root.md`）写于数字状态码、`EmbeddingConfig`、`preprocessing_version`、自建 pdfium 归档、`llm` 的 Android 初始化入口之前，要重写；在 M2b、M2c 完成前更新即可。
- M2b 开放后评审。

---

## 十四、2026-12-07：用户确认发布 `0.2.0-rc.1`；`mk-app-ios` 暂不改成私有

用户已确认：发布 `0.2.0-rc.1`（Fake 版）；`mk-app-ios` 仓库暂时保持公开（不提交签名团队 ID、证书、描述文件和任何令牌，见 B1 任务说明和 AGENTS.md §2.6）。

编排者已预检：在 `main`（`95cced0`，版本 `0.2.0`）上运行 `scripts/check-release-version.sh 0.2.0-rc.1`，通过；仓库现有 tag 只有 `v0.1.0-rc.1`。

### 给合并 agent：发布 `0.2.0-rc.1`

> 用户已确认发布。`main` 的 `95cced0`（或之后只增加文档的提交）已通过全部检查。请：
> 1. 先确认 `main` 的 CI 通过，且 `main` 上 `Cargo.toml` 的版本是 `0.2.0`。
> 2. 在 GitHub Actions 手动触发 `release` 工作流，`version` 填 `0.2.0-rc.1`。**只触发一次**；失败时先告诉编排者原因，不要重复触发（工作流会打 tag，已发布的版本不能覆盖，见 architecture.md §7.1）。
> 3. 工作流跑完后核对并回报：
>    - 创建了 tag `v0.2.0-rc.1` 和预发布 Release，附件包括 `MKCoreFake.xcframework.zip` 和它的 `.sha256`、调试符号、体积表、Android AAR；
>    - `Package.swift` 里的校验和与附件的 SHA-256 一致；
>    - Maven `com.mineknowledge:core-fake:0.2.0-rc.1` 已发布；
>    - 体积表里每一项都在限制内（Fake 版 8 MiB 检查）；
>    - 工作流里 iOS 和 Android 的验收任务（模拟器）都通过。
> 4. 把结果和各任务的运行链接告诉编排者；编排者再在 Mac 上按 tag 依赖 `MKCoreFake` 做一次验证，通过后通知 iOS agent 把依赖从本地路径改为 `v0.2.0-rc.1`。

### 给 iOS agent（B1）

> `0.2.0-rc.1` 发布并经编排者验证后会通知你，再把对 core 的依赖从本地路径改成 tag `v0.2.0-rc.1`。仓库保持公开，注意不要提交签名团队 ID、证书、描述文件和令牌。其余见 `docs/plans/tasks/B1-ios-app.md`。

---

## 十五、2026-12-07：B3f 任务说明评审；各 agent 的下一步

### 15.1 B3f 说明评审

执行第 13 节的 agent 重写了 `B3f-api-root.md`。编排者评审后**保留大部分改动**，只做了几处修订：

**保留的（更新得对）**：接口基线改为 0.2.0 数字状态码；`EmbeddingConfig { batch_size, catalog, factory, downloader, available_space }` 的装配方式与 M2a（#33）实际代码一致；两个模型的目录表（SHA-256、字节数、维度、`max_tokens`、前缀、池化、下载地址、`preprocessing_version`）与 B5 验收值逐项一致；PDFium 消费已发布归档；`llm::initialize_android_tls` 和“未初始化返回 52600”；共用 Tokio runtime；契约测试里指出真实 `domain` 要求目录里的下载地址是 HTTPS，所以测试要通过 `EmbeddingConfig.downloader` 注入固定的模型传输。

**编排者修订的**：
1. 删除 `ios-ui-full` 和“约定的自架 runner”：这在 mk-core 里不存在（没有这个工作流，仓库也不能用 self-hosted runner，B3e 的 `domain.yml` 已经因此返工过），是不属于本项目的内容。
2. 恢复被删掉的“容易踩的坑”（新增 §3.7）：两个 product 导出相同的 C 符号、libc++ 的声明方式、**不要为了让契约测试通过在 `api` 里补 `domain` 的行为**、Fake 版的现有测试不能受影响。
3. Android 的 JNI 入口：UniFFI 无法表达 JNI 的 `Context`，需要只在 Android 上存在的原生入口。这是接口变更，**要先在 `docs/proposals/` 提交提案**，评审前不实现。
4. 新增 §3.6 **阶段 0：体积探针**。各原生库单独测量的 Android 增量加起来已经有 10 MB 以上（pdf 约 4.1、embed 约 5.1～5.5、index 约 1.35），还没算 `llm` 和 `domain`，离 20 MiB 的限制可能不远。现在就让 B3f 用 `real` 特性把所有原生库链接进 `libmkcore`、测量体积，不改任何导出，不等全部接线完成。

### 15.2 状态

| PR | 内容 | 状态 |
|---|---|---|
| #34 | B3e M2b（模型切换） | 已转正式，CI 通过，**等编排者验收** |
| #35 | B3a 用已发布的 PDFium 归档 | 已转正式，CI 通过，**等编排者验收** |

远端已合并的旧分支已清理，只剩 `feat/b3a-pdfium-archives-consume`、`feat/b3e-m2b` 和 `main`。`mk-app-ios` 仓库已有推送（默认分支 `main`），iOS agent 已开始。

### 15.3 下一步指令

**给负责 B3f 的 agent**

> 编排者评审了你对 `B3f-api-root.md` 的重写，大部分保留，有四处修订（见本文 15.1，请重读 `docs/plans/tasks/B3f-api-root.md`）。接着：
> 1. **现在就开始阶段 0（§3.6）**：新分支 `feat/b3f-size-probe`。加 `real` 特性（`default` 仍是 `fake`，两者互斥并用 `compile_error!` 拦截），把五个原生 crate 链接进 `libmkcore`，不改导出，绑定逐字节不变；测量 iOS 两个切片的链接增量和 Android 两个 ABI 的 `libmkcore.so`，记录每个原生库的占用；结果写进 PR 描述。超过或接近 20 MiB 时先报告，不要裁功能。
> 2. **同时写 Android 原生入口的提案**（§3.1 第 6 项）：形状、App 启动时的调用方式、没有初始化时的行为、对 B2 的影响，放到 `docs/proposals/`。
> 3. 其余装配（§3.1～§3.5）要等 B3e 的 M2b、M2c、M3 全部合并后再开始，现在不要写。
> 4. 不自己合并；PR 经编排者验收后才合并。

**给 B3e**

> #34（M2b）等编排者验收，验收通过前不要合并，也不要开始 M2c。M2b 合并后：M2c（检索和历史）→ M3（厂商、对话、历史），都按 M2 方案和 api-v0 的数字状态码写。M3 的内置厂商名单、系统提示、引用格式等要先提方案，由用户拍板（`B3e-domain.md` §1）；**M2c 开始时就可以先准备 M3 的方案**，让它们并行。

**给 B3a**

> #35 等编排者验收，验收通过前不要合并。合并后 B3a 没有待办。

**给合并 agent**

> 只合并编排者明确标为“验收通过”的 PR：目前 #34、#35 都还没有。收到通知再合并，合并后删除分支。

**给 iOS agent（B1）**

> 继续。依赖 core 用 tag `0.2.0-rc.1`（见 `B1-ios-app.md` §1.1，已验证的接入方式）。仓库公开，不要提交签名团队 ID、证书、描述文件和令牌；先回答 §1 的两项。第一个 PR 开出来后编排者验收。

### 15.4 编排者的待办

验收 #34 和 #35；评审 B3f 的体积探针结果和 Android 入口提案；M3 方案。

---

## 十六、2026-12-07：#34、#35 验收通过

| PR | 结论 | 编排者核对 |
|---|---|---|
| #35（B3a 消费已发布的 PDFium 归档） | **通过** | `archives.json` 的六个目标的地址和 SHA-256 与已发布的 `pdfium-archives.json` 逐项一致；`pdf.yml` 只用 `install.sh` 安装，没有源码构建和回退分支；缓存键用归档 SHA-256；CI 20 项通过，冷暖缓存的安装耗时都在 1 秒以内（旧的源码构建步骤是 201 秒） |
| #34（B3e M2b 模型切换） | **通过** | `mk-domain` 57 项测试通过；M2a 的 19 个和 M2b 的 8 个共享场景连续跑 8 轮没有失败；fmt、clippy、依赖图通过；`domain` 源码里没有 `#[error(`、`detail`、`ErrorInfo`，也没有新增 `unwrap_or`、`.ok()`、`let _ =`；`SwitchPhase`（`Recompute` / `Abort` / `Committed` / `Done`）和旧模型读 lease 与 M2 方案 §5 一致；提交后取消返回 40300 有测试；方案矩阵里的估算与拒绝、下载依赖、下载失败保留旧模型、提交前取消、抢占、重开恢复、清理都有对应测试 |

### 给合并 agent

> #34 和 #35 编排者验收通过，可以合并，两者互不依赖（一个改 `crates/domain`，一个改 `crates/pdf` 和 `pdf.yml`），顺序任意。合并前确认 CI 通过，合并后删除分支，把合并提交的 SHA 告诉编排者。

### 给 B3e

> M2b 验收通过。#34 合并后开始 M2c（检索和历史），按 M2 方案 §6、§8、§9 和 api-v0 §6、§8：关键词和语义两路各取 `max(50, limit)`，RRF `k = 60`，同一分块两路都命中才标 `Both`，查询超过 `max_tokens` 时只做关键词检索，成功的检索写历史（零命中也写），失败和取消不写；语义路在向量查询返回前持有旧 profile 的 lease（M2b 交接里写了）；`display_rects` 的四种旋转按方案 §6 的公式。**同时准备 M3 的方案**（`B3e-domain.md` §1：系统提示、每轮检索片段数、回答预留长度、内置厂商名单、引用格式），交给用户拍板，不要等 M2c 做完。

### 给 B3a

> #35 验收通过，合并后 B3a 没有待办。

---

## 十七、2026-12-09：Fake 的“取消向量化”与契约不一致；B1b 第二轮验收

### 17.1 问题

iOS 的 B1b 发现（记录在 `mk-app-ios/docs/handoff/B1b-core-embedding-cancellation.md`）：对 Fake `0.2.0-rc.1`，用 `cancel_job` 取消只含一个成员的向量库的向量化任务（排队中取消、运行中取消两种时机），读到的是成员 10000（未向量化）、库 20000（就绪），`retry_failed` 返回的 `embed_job` 是空。

契约（api-v0 §5.2，2026-12-07 补充）：取消后未完成的成员记为失败，状态码 49900（`retryable` 为 false），库状态是 20600，`retry_failed` 把它们重新排队并返回新的向量化任务。

**真实的 `domain` 按契约做了**（`crates/domain/tests/m2a.rs` 里取消向量化任务后，文档状态是 49900，再次 `retry_failed` 创建新任务）。**Fake 没有**：`crates/api/src/services/jobs.rs` 的 `cancel_job` 在 `JobKind::Embed` 分支把排队的文档重置为 `NOT_STARTED`，任务结果的 `failed_docs` 为空。这段 Fake 的代码写在契约补充之前，没有契约用例覆盖。Fake 要和真实版行为一致（api-v0 §14.2、architecture.md §5.5），所以要修 Fake。

编排者结论：**不是 App 的问题，也不改接口和状态码表**，iOS 的入口条件（库为 20600 时显示“重试失败任务”）是对的。

### 17.2 给 `api`（Fake）的负责方

**完整的任务说明已经写成独立文档 [A9-fake-embed-cancel.md](A9-fake-embed-cancel.md)，让负责的 agent 读那份文件执行；下面是摘要。** 分支 `fix/fake-embed-cancel`：

> iOS 发现 Fake 取消向量化任务的行为和 api-v0 §5.2 不一致（见本文 17.1）。请修正，并补契约用例：
> 1. **`crates/api/src/services/jobs.rs` 的 `cancel_job`，`JobKind::Embed` 分支**：取消时，队列里和正在处理但还没完成的文档，向量化状态记为 49900（`retryable` 为 false），不再重置为 10000；已经完成的文档保持 20000。任务自己的状态是 49900。任务结果 `JobResult::Embed { failed_docs }` 的取值，**对照真实 `domain` 的行为**（`crates/domain/src/jobs.rs` 里 `failed_docs` 的构造和 `crates/domain/tests/m2a.rs` 的取消用例）保持一致，不要自己另定。
> 2. **库状态**：没有进行中的工作、至少一个成员的向量化状态是失败（含 49900）时，库状态是 20600，`failed_docs` 为失败成员数（api-v0 §5.1）。
> 3. **`retry_failed`**：把失败的成员（含 49900）重新排队，返回新的 `embed_job`（需要下载模型时同时返回下载任务）；新任务在前台正常完成后，成员和库都是 20000；没有失败成员时两个任务 ID 都是空（api-v0 §5.2）。
> 4. **契约用例**（`crates/api/contract/cases/`，Rust 和 Kotlin 两个执行器都要跑）：新增两个场景，对应 iOS 记录里的两条路径：（A）后台时建库，排队中取消；（B）前台运行中收到 10200 后取消，读到任务流结束再取值。两个场景的断言都是：原任务终态 49900；成员 49900 且 `retryable` 为 false；库 20600 且 `failed_docs == 1`；`retry_failed` 返回新的 `embed_job`；新任务完成后成员和库都是 20000。
> 5. 取消**下载任务**和**切换模型任务**的 Fake 行为，同样对照真实 `domain` 检查一遍（依赖这个下载的向量化任务以 50201 结束；取消切换只清目标向量），不一致的一并修，并写进 PR 描述。
> 6. 验证：`cargo test -p mk-api`、`scripts/run-contract-rust.sh`、`scripts/run-contract-kotlin.sh`、整仓 fmt/clippy/测试、`scripts/check-bindings.sh`（绑定不能变）、`scripts/check-bindings-version.sh origin/main`（绑定没变，通过）。不改 `ports`、`domain`。
> 7. 这是行为修正，不改接口，不需要提案；发布 `0.2.0-rc.2` 要用户确认（17.4）。

### 17.3 B1b（PR #2）第二轮验收：通过

`mk-app-ios` 的 PR #2（`feat/b1b-pages`，提交 `888aa7c`）：评审里要求的四项（提交规范和交接文件、两处重试入口、不稳定的 UI 测试、iCloud 备份排除）都已完成。我完整复跑：56 项通过，0 失败，0 警告；页面边界检查通过。详见 [PR #2 的复验记录](https://github.com/CHEN010615/mk-app-ios/pull/2)及 [`888aa7c` 的完整 UI CI](https://github.com/CHEN010615/mk-app-ios/actions/runs/48145863946)。**可以合并，合并后关闭 PR #1。**

### 17.4 下一步

| 对象 | 指令 |
|---|---|
| 合并 agent（`mk-app-ios`） | 合并 PR #2，关闭 PR #1，删除已合并的分支；不要发布任何东西 |
| `api`（Fake）负责方 | 17.2 |
| 合并 agent（`mk-core`） | 17.2 的 PR 验收后再合并；合并后，**等用户确认**再触发 `release` 发布 `0.2.0-rc.2`（Fake 版，行为修正，绑定不变） |
| iOS agent | PR #2 合并后：等 `0.2.0-rc.2` 发布，另开小 PR 升级依赖 tag，并把 iOS 记录里的两条取消路径做成端到端 UI 测试 |
| 用户 | 确认发布 `0.2.0-rc.2`（等 17.2 的修复合并后） |

---

## 十八、2026-12-09：PR #36（A9，Fake 取消向量化）验收通过

**结论：通过，可以合并。** 编排者核对：

- 代码：`cancel_job` 里手写的取消逻辑改为复用 `state.rs` 的 `fail_model_job`（传入 49900），Embed 分支把未完成的成员记为 49900、任务结果的 `failed_docs` 取这些成员（排序后输出，结果稳定）；`persist.rs` 允许恢复快照里新出现的成员状态 49900；绑定没有变化。
- 本机复跑：`mk-api` 55 项、整仓 168 项（排除 `mk-pdf`、`mk-embed`）通过；fmt、rustfmt、clippy `-D warnings` 通过；Rust 契约 38 项通过；`check-bindings.sh` 通过，`check-bindings-version.sh` 显示绑定没有变化；依赖图通过；CI 14 项通过。Kotlin 契约因本机没有 Java，由 CI 验证。
- **反例验证**：把 `jobs.rs`、`state.rs`、`persist.rs` 换回 `main` 上的旧代码，新增的两条契约用例（`cancel-queued-embedding-and-retry`、`cancel-running-embedding-and-retry`）失败，复现的现象和 iOS 报告的完全一致（成员 10000，库 20000，没有失败成员），所以这两条用例确实能发现这个缺陷。
- 契约用例和 A9 说明的两个场景、四条断言一致：原任务终态 49900；成员 49900 且 `retryable` 为 false；库 20600 且 `failed_docs == 1`；`retry_failed` 返回新任务；新任务完成后成员和库 20000。
- 7 项新回归测试覆盖：排队中取消且幂等、运行中取消、已完成的成员保持 20000、`errors` 场景锁存、重新打开持久化的 Fake、取消下载任务时依赖它的向量化任务以 50201 结束、取消目标模型下载时只让依赖它的切换失败。
- 顺带修正了一个原有缺陷：旧实现取消任何下载任务时，会误终止**所有**未结束的向量化任务；现在只影响真正依赖这个下载的任务（和真实 `domain` 一致）。
- 保留的差别（PR 描述已写明）：真实 `domain` 的任务会累计该任务里已经失败的文档，Fake 的模拟失败直接结束整个任务。可以接受。

### 下一步

| 对象 | 指令 |
|---|---|
| `mk-core` 合并 agent | 合并 #36；同时 #34（B3e M2b）和 #35（B3a 消费 PDFium 归档）都已验收通过，目前**还没有合并**，一并合并；三者互不依赖（`crates/domain`、`crates/pdf` 和 `pdf.yml`、`crates/api`）。每个合并前确认 CI 通过，合并后删分支，回报提交 SHA |
| 用户 | #36 合并后，**确认发布 `0.2.0-rc.2`**（Fake 版，只是行为修正，绑定不变），由合并 agent 触发 `release`，版本填 `0.2.0-rc.2`，只触发一次 |
| iOS agent | `0.2.0-rc.2` 发布后：升级依赖 tag，把取消的两条路径做成端到端 UI 测试（通过条件见 A9 第 2 节） |

---

## 十九、2026-12-10：`0.2.0-rc.2` 验收通过

**结论：`v0.2.0-rc.2` 验收通过，可以让 iOS 依赖。**

- `main` 在 `aedd69d`：#34（B3e M2b）、#35（B3a 消费 PDFium 归档）、#36（A9）都已合并；`main` 上 ci、contract、domain、llm、ports 工作流通过。`mk-app-ios` 的 PR #2 已合并，PR #1 已关闭。
- 发布工作流 `Release 0.2.0-rc.2`：preflight、android、ios、publish、verify-android 五个任务全部成功。tag 提交 `4e4b2a9`（`aedd69d` 之上只改了 `Package.swift`）；`Package.swift` 里的校验和 `39f2ea91…c831` 与我下载的 `MKCoreFake.xcframework.zip` 算出的 SHA-256 一致。
- **在 iOS 27.1 模拟器上按 tag 依赖 `MKCoreFake` 实测**（临时 SwiftPM 工程，`exact: "0.2.0-rc.2"`）：`default` 场景里正在向量化的库“笔记库”（4/8 个文档已完成）：取消它的向量化任务后，库状态 **20600**，`failedDocs` 为 **4**；4 个未完成成员都是 **49900**，`retryable` 全是 false；任务状态 **49900**；`retry_failed` 返回**新的** `embedJob`。与 A9 的契约一致，rc.1 的缺陷已修复。
- 两处发布细节，不影响使用，但要你知道：
  1. **`v0.2.0-rc.2` 在 GitHub 上不是“预发布”，并且是现在的 “Latest release”**。发布工作流对带 `-` 的版本号会加 `--prerelease`（rc.1 就是预发布），所以是创建之后被人改过。如果不是有意的，建议改回预发布（`gh release edit v0.2.0-rc.2 --prerelease --latest=false`）。我没有改，由你决定。
  2. rc.2 的附件比 rc.1 少三个：`core-fake-…aar`、`android-sizes.md`、`ios-sizes.md`。发布工作流的附件清单本来就只有 6 个文件，AAR 通过 GitHub Packages（Maven）发布（`verify-android` 验证通过），体积表写在 Release 正文里；rc.1 多出来的三个应该是当时手工补的。

### 下一步

| 对象 | 指令 |
|---|---|
| iOS agent | 另开分支：把依赖升到 `0.2.0-rc.2`（工程和 `AppModules` 的 `Package.swift`、`Package.resolved`、README）；把 `B1b-core-embedding-cancellation.md` 里的两条取消路径做成端到端 UI 测试（排队中取消、运行中取消；通过条件：取消后成员 49900、库 20600 且 `failedDocs == 1`；点“重试失败任务”后返回新任务；新任务在前台完成后成员和库都是 20000）；`B1b-core-embedding-cancellation.md` 在测试合入后删除，或保留并写明已解决；PR 描述写实际运行的命令和结果，不自己合并 |
| 用户 | 决定 rc.2 要不要改回预发布（上面第 1 点） |
| B3e | M2c（检索和历史），同时准备 M3 的方案（见第十五节） |
| B3f 的 agent | 阶段 0 体积探针和 Android 入口提案（见第十五节） |

---

## 二十、2026-12-13：iOS 的下一步执行计划；一处更正

### 20.1 iOS 的执行计划

iOS 验收 agent 写了全局规划建议稿（`mk-app-ios/docs/handoff/2026-12-10-next-phase-plan.md`）。编排者据此给 iOS 开发 agent 定了执行计划：`mk-app-ios/docs/handoff/2026-12-13-ios-execution-plan.md`。要点：

- B1 已完成，iOS 在真实版 core 发布前只做四件小事：I1 提交交接文档（`B1b-core-embedding-cancellation.md` 删除）；I2 页面里 6 处手写的本地失败状态统一到一个构造函数；I3 在真机上验证平台适配器和前后台（iCloud 文件、文件夹、杀掉后恢复、Keychain、后台暂停、后台时间到期保存 50401、备份排除属性），这些都在 App 里，和 Fake 还是真实版无关；I4 写 C1 的测试方案（只写文档）。
- 做完就停下，C1 等真实版 RC 发布、编排者给出任务说明后再开始。

### 20.2 更正第十五节 15.1 第 1 点

15.1 说 B3f 说明里的 `ios-ui-full` “在 mk-core 里不存在”。准确地说：`ios-ui-full` 是 **`mk-app-ios`** 仓库的工作流（`.github/workflows/ios-ui-full.yml`，跑完整 UI 测试，PR 转为可评审时或手动触发，用 GitHub 托管的 `xcode-27` runner），不在 `mk-core` 里，也不是自架 runner。B3f 的说明里不放它是对的：它属于 C1（iOS 改为依赖真实版 core 之后跑完整 UI 测试），由 C1 的任务说明安排。

### 20.3 关键路径上的工作目前都没有人在做

截至 2026-12-13，`mk-core` 自 12-09 起没有新的 PR：

| 工作 | 状态 | 指令 |
|---|---|---|
| B3e M2c（检索和历史） | 未开始 | 第十六节 |
| B3e M3 方案（内置厂商、系统提示、引用格式等，要用户拍板） | 未开始 | 第十六节、`B3e-domain.md` §1 |
| B3f 阶段 0 体积探针、Android 原生入口提案 | 未开始 | 第十五节、`B3f-api-root.md` §3.6 |
| B4 模拟厂商服务、端到端脚本、评测集 | 没有负责方，也没有任务说明 | 编排者待写任务说明 |
| api-v0 里带日期的“补充”条目是否都有契约用例（A9 就是因为缺用例漏掉的） | 没有负责方 | 建议作为 A10 交给 `api` 的负责方盘点 |
