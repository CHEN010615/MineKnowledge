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
| 正常文本 | 代表真实 PDF 分块的样本：300～480 字，含行内换行、行尾空格、连续空格、断词连字符、全角标点；中文、英文、中英混排各至少 50 条 | 向量余弦全部 ≥ 0.999。在产品使用的推理后端上判定（第一版 iOS 是 Metal），CPU 同样测量并记录 |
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
