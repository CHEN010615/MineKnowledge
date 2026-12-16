# B3c `index`：用 SQLite 实现 `IndexStore`

- 仓库：`mk-core`
- 分支：新建，例如 `feat/b3c-index`
- 依赖的接口：api-v0 §15 的 `IndexStore`、`Chunk`、`IndexHit`、`DocSet`、`EmbeddingProfile`（以合并后的 `crates/ports` 为准），语义见 [ports 缺口提案](../../proposals/2026-12-02-ports-gaps.md)第 1、2、6、7 条；存储规则见 architecture.md §6、§6.1、§6.4
- 共同约定：[README.md](README.md)，特别是“B3 真实 core 的共同约定”
- **开工条件**：见 README；另外 §1 的量化方案要先得到编排者确认
- 后续使用方：`domain`（B3e）；`api` 组合根（B3f）

## 0. 目标

`crates/index` 提供一个类型（例如 `SqliteIndexStore`），用 SQLite 实现 `IndexStore`：分块和词法索引（FTS5）、int8 向量、按 `DocSet` 过滤、同一文档多份 `EmbeddingProfile` 的向量并存。通过 `index_store_suite`，并在 20 万分块的规模上满足 architecture.md §11 的延迟和内存要求。

## 1. 开工前要确认的事

> **第 1 项已确认（用户 2026-12-06）**：每个向量一个缩放系数（`max|x_i| / 127`），architecture.md §6 已改。C1 之前用模型目录里每个模型的真实向量做 int8 与 f32 的 top-10 对照，重合率不低于 95%（architecture.md §11）。词法检索的自建倒排表也已写进 architecture.md §6。

1. **int8 量化方案**：architecture.md §6 写的是“归一化后存为 int8（每维一个缩放系数）”，这句话有歧义：可以理解为每个向量一个缩放系数，也可以理解为每一维一个。建议每个向量一个缩放系数（`scale = max|x_i| / 127`），不依赖数据集统计，写入时就能确定。提出方案和误差评估方法（例如随机单位向量和真实模型向量上，int8 与 f32 的 top-10 重合率），交给编排者确认，编排者据此修改 architecture.md。
2. **SQLite 来源**：用 `rusqlite` 的 `bundled` 特性，把 SQLite 编进库里，所有平台同一个版本，不用系统自带的 SQLite（iOS 和 Android 系统版本不同，FTS5 的支持情况也不同）。确认 FTS5 和 trigram 分词器可用（SQLite ≥ 3.34），需要的编译选项写进交接说明。

## 2. 要做的事

### 2.1 存储

1. **构造**：`SqliteIndexStore::open(path, options)`，`options` 来自组合根（例如读连接数）。打开时设置 WAL、`synchronous = NORMAL`、外键。
2. **`format_version()`** 返回 1，写进数据库的 `user_version`。打开时 `user_version` 不是 1 且不是新建的空库，返回 `StorageCorrupted`。第一版没有旧数据，不写迁移（缺口提案第 7 条）。
3. **词法规则版本并入 `format_version`**（缺口提案第 7 条）：归一化和切词规则写在一个地方，注释说明“改规则必须升 `format_version`”。
4. **向量按 profile 分开存**：profile 的键由 `EmbeddingProfile` 的全部字段决定（`ports` 的注释：索引项按全部字段区分），例如对全部字段做稳定的哈希。`vector_profiles(doc)` 返回这个文档已有向量的全部 profile。
5. **原子性**（缺口提案第 6 条）：`put_chunks` 在一个事务里替换文档的全部分块、词法索引，并删除这个文档在所有 profile 下的向量。`put_vectors` 在一个事务里替换这个文档在该 profile 下的向量；向量数必须等于分块数、维度必须等于 `profile.dimensions`，否则返回 `InvalidArgument`。
6. **`document_chunks(doc)`** 按写入顺序返回全部分块，文档不存在时返回 `InvalidArgument`（缺口提案第 1 条）。
7. **错误映射**：`SQLITE_FULL` → `StorageFull`；`SQLITE_CORRUPT`、`SQLITE_NOTADB` → `StorageCorrupted`；`SQLITE_NOMEM` → `OutOfMemory`；被取消中断的查询 → `Cancelled`；其余 → `Internal`。

### 2.2 关键词检索

完全按缺口提案第 2 条实现，要点：

1. `q` 是用户原文，自己转义，任何输入都不能引起 FTS 语法错误。
2. 归一化：NFKC，再转小写；建索引和查询用同一套规则。
3. 切词：拉丁字母和数字按整词匹配；汉字串长度 ≥ 3 时拆成重叠的三字子串，长度 1～2 时整串按子串匹配。
4. FTS5 的 trigram 分词器匹配不了 1～2 个字，也匹配不了不足 3 个字母的英文词（例如 `AI`、`Go`）。用什么办法补上由你设计（例如另建一张表，或在候选集上扫描），但要满足 §2.4 的延迟要求。在交接说明里写清楚做法。
5. 召回：命中任意一个词；排序：分数越高越靠前，命中的词越多分数越高。
6. `IndexHit.matches`：每个命中词在 `chunk.text` **原文**中的位置，按 Unicode 标量计数，升序、不重叠。归一化会改变长度（`ﬁ` → `fi`、全角转半角），需要保存原文和归一化文本之间的位置映射。
7. 没有可检索的词时返回空列表。

### 2.3 向量检索

1. 全量扫描，SIMD 内积（architecture.md §6）。可以用 `std::simd` 以外的稳定方案（例如按目标特性手写的内积，或成熟的 crate），在交接说明里写明。
2. 20 万分块时每次查询都从 SQLite 读 200 MB 的 BLOB 太慢。可以在内存里缓存当前 profile 的向量，但要守住 architecture.md §11 的内存上限（检索时常驻内存增量 ≤ 300 MB）。缓存必须在 `put_vectors`、`delete_vectors`、`delete_document`、`put_chunks` 之后保持正确。
3. `DocSet` 过滤：SQLite 的参数个数有上限（默认 32766），文档数多时不能把 ID 逐个拼进 `IN (...)`。可以用临时表，或在内存里过滤。空的 `DocSet` 不匹配任何文档。
4. **取消**：扫描时每处理一批（例如 4096 个向量）检查一次；SQLite 查询用 progress handler 检查取消，中断后返回 `Cancelled`。

### 2.4 规模测试

写一个基准测试（不在每次 CI 里跑），生成 20 万个分块（中英文混合，平均 500 字符）和 1024 维向量，在开发机上测量并写进交接说明：

| 项目 | 目标（architecture.md §11，以手机为准） |
|---|---|
| 向量检索 top-50 | P95 ≤ 150 ms |
| 关键词检索 | P95 ≤ 50 ms，分别测中文 1 个字、2 个字、长句，英文短词、长词 |
| 检索时常驻内存增量 | ≤ 300 MB |
| 写入 20 万分块和向量的总时间 | 记录即可 |

开发机比手机快很多，开发机上勉强达标的方案在手机上一定不达标。开发机结果超过目标的一半时，在交接说明里提出来。手机上的测量由 C1 完成。

### 2.5 测试

1. `index_store_suite` 通过（含缺口提案新增的用例）。
2. 本 crate 自己的测试：
   - 关键词检索：缺口提案第 2 条表格里的每一行都有用例；
   - `put_chunks` 中途失败（例如构造一个违反约束的分块）时，文档保持调用前的状态；
   - 新旧两个 profile 的向量并存，删除一个不影响另一个；
   - `DocSet` 含 4 万个文档时检索正确；
   - 重新打开数据库后数据完整；
   - 读写并发：一个线程持续 `put_vectors`，另一个线程检索，检索结果正确且不会长时间阻塞（architecture.md §11“建库期间检索”）。

## 3. 容易踩的坑

- FTS5 的查询语法里，`"`、`*`、`^`、`:`、`(`、`)`、`-`、`+`，以及大写的 `AND`、`OR`、`NOT`、`NEAR` 都有特殊含义。每个词用双引号包起来，内部的双引号写两遍。
- trigram 分词器有 `case_sensitive` 和 `remove_diacritics` 选项。归一化已经在 Rust 里做了，FTS 里不要再做一遍不同的规则，否则 `matches` 的位置会对不上。
- `bm25()` 的值越小越相关，返回时取负。
- WAL 模式下长时间不结束的读事务会让 WAL 文件一直变大。检索结束后及时释放读事务。
- 删除文档后，内存里的向量缓存也要删。

## 4. 完成标准

| 检查 | 方法 |
|---|---|
| 一致性测试 | `cargo test -p mk-index`，`index_store_suite` 通过 |
| 本 crate 测试 | §2.5 第 2 项全部通过 |
| 规模测试 | §2.4 的数值写进交接说明，附运行命令 |
| lint | `cargo clippy -p mk-index --all-targets -- -D warnings` |
| 依赖图 | `python3 scripts/check-deps.py` |
| Android | `cargo ndk -t arm64-v8a -t x86_64 build -p mk-index --release` |
| iOS | 编排者在 Mac 上验证 |
| CI | `index.yml` 在 PR 上通过 |

## 5. 交接

除了 README 要求的内容，PR 描述里还要写：

- 表结构，以及量化方案（§1 第 1 项的确认结果）；
- 1～2 个字的中文和短英文词的匹配做法；
- 向量缓存的做法和内存占用；
- §2.4 的测量结果；
- SQLite 的版本和编译选项，以及让 Android 每个 ABI 的 `.so` 增加的字节数。
