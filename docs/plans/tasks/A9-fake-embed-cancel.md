# A9 修正 Fake 的“取消向量化”行为，使它和契约、真实 `domain` 一致

- 仓库：`mk-core`
- 分支：从最新 `origin/main` 新建 `fix/fake-embed-cancel`，用独立 worktree（不要在共用检出目录里切换分支）
- 范围：`crates/api/`（Fake 的实现和契约用例）；不改 `ports`、`domain`、其他实现 crate、`bindings/`
- 共同约定：MineKnowledge 仓库的 `AGENTS.md`（全部适用，特别是 §2.4 完成标准、§3 不写防御性代码、§3.7 错误和状态只用数字状态码）；`docs/plans/tasks/README.md`
- 依赖的接口：`docs/api-v0.md` §5.1（向量库状态）、§5.2（`retry_failed`）、§10（任务）、§14.2（Fake 的行为）、§12 和 `docs/status-codes.md`
- 来源：iOS 的 B1b 发现并记录了这个问题，见 `mk-app-ios` 仓库 `docs/handoff/B1b-core-embedding-cancellation.md`

## 0. 问题

对 Fake `0.2.0-rc.1`：用 `cancel_job` 取消一个向量库的向量化任务，读到的是——

| 返回字段 | 现在（错） | 契约要求 |
|---|---|---|
| 成员的向量化状态 `members[i].embedding.status` | 10000（未向量化） | **49900**，`retryable` 为 false |
| 向量库状态 `summary.status.status.code` | 20000（就绪） | **20600**（部分失败），`failed_docs` 为失败成员数 |
| `retry_failed` 返回的 `embed_job` | 空 | **新的向量化任务 ID** |

契约依据：api-v0 §5.2 的 `retry_failed` 一行（2026-12-07 补充）：“用 `cancel_job` 取消向量化任务后，尚未完成的成员记为失败（状态码 49900），也可以用 `retry_failed` 重新开始”；以及 `docs/status-codes.md` 第 1 节第 3 条：`retryable` 只管通用的“重试”按钮，用户取消（49900）的 `retryable` 是 false，重新开始用 `retry_failed`。

**真实的 `domain` 已经按契约做了**：见 `crates/domain/tests/m2a.rs` 里的 `cancelled_download_fails_dependent_and_cancelled_members_can_retry`——取消一个向量化任务后，文档的向量化状态是 49900、`retryable` 为 false，再次 `retry_failed` 会创建新任务。**Fake 要和真实版行为一致**（api-v0 §14.2），所以要修 Fake。这不是接口变更，不需要提案；状态码表和 App 都不改。

## 1. 代码位置和做法

都在 `crates/api/src/`：

1. `services/jobs.rs` 的 `cancel_job`，`JobKind::Embed` 分支：现在是把队列里的文档的向量化状态重置为 `NOT_STARTED`，并写入 `JobResult::Embed { failed_docs: vec![] }`。要改成：这些文档的向量化状态记为 `Status::new(status::CANCELLED)`（49900），任务结果的 `failed_docs` 取这些文档。
   - 现成的写法可以参考 `state.rs` 里 `fail_model_job` 的 `JobKind::Embed` 分支（把队列里的文档全部记为给定的错误状态，并把它们作为 `failed_docs`），取消时传入 49900 即可；不要另写一套。
   - 任务自己的状态本来就是 49900（取消），保持。
2. **“正在处理的那个文档”要一起算**：取消发生在运行中（任务状态 10200）时，正在处理但还没完成的文档也要记为 49900，已经完成的文档（20000）保持不变。先读 `state.rs` 里向量化任务的 worker（队列怎么出队、当前文档是否还在 `embed_queue` 里），确认运行中取消和排队中取消都被覆盖；如果当前文档不在队列里，要单独处理。
3. 向量库状态：`state.rs` 的 `library_summary` 已经按“没有进行中的工作且有失败成员 → 20600，带 `failed_docs`”计算（`is_failure()` 包含 49900），一般不用改；改完用测试确认。
4. `services/libraries.rs` 的 `retry_failed`：已经用 `emb.status.is_failure()` 选出失败成员（包含 49900）再 `request_embed`，一般不用改；改完用测试确认它对 49900 的成员返回新的 `embed_job`，新任务完成后成员和库都是 20000。
5. 对照真实 `domain` 决定 `failed_docs` 到底包含哪些文档：读 `crates/domain/src/jobs.rs` 里构造 `JobResult::Embed { failed_docs }` 的地方（`embed.failed()`）和 `crates/domain/src/embedding.rs`，**以真实 `domain` 的行为为准**，Fake 和它保持一致；不一致就在 PR 描述里写明差别和原因，不自己另定规则。
6. `errors` 场景有“失败只触发一次，重试后恢复”的锁存逻辑（`state.rs` 的 `first_embedding_error`，靠已保存任务结果的 `failed_docs` 判断）。取消把文档放进 `failed_docs` 后，同一文档在 `errors` 场景下重试时不会再触发模拟的失败。这是可以接受的，但要有测试说明这一点，并在 PR 描述里提一句。

## 2. 契约用例

用例在 `crates/api/contract/cases/`，格式见 `crates/api/contract/FORMAT.md`，Rust 执行器（`rust/`）和 Kotlin 执行器（`kotlin/`）都要跑通。新增一个用例文件（例如 `embed-cancel.json`），两个场景对应 iOS 记录里的两条路径：

- **场景 A：排队中取消。** 场景用 `default` 或 `empty`；前台导入一份 PDF 并等导入完成；`enter_background`；`create_library` 只含这个文档，拿到向量库 ID 和 `embed_job`；保持后台，`cancel_job(embed_job)`。
- **场景 B：运行中取消。** 同样建库，然后 `enter_foreground`；通过 `watch_job(embed_job)` 观察，收到状态码 10200 后调用一次 `cancel_job`，继续读到任务流结束。

两个场景之后断言相同：
1. 原向量化任务的终态状态码是 49900；
2. `get_library`：唯一成员的向量化状态是 49900，`retryable` 为 false；库状态是 20600 且 `failed_docs == 1`；
3. `retry_failed(库 ID)` 返回的 `embed_job` 不为空，且不等于原任务 ID；
4. 新任务在前台完成后：成员向量化状态 20000，库状态 20000。

用例里要等待的地方，按 `FORMAT.md` 已有的方式（按事件或按状态轮询），**不要用固定睡眠**。每个数据字段在哪些状态码下必有，沿用现有契约用例的断言写法（`failed_docs` 只在 20600 时有值）。

## 3. 测试（Rust）

在 `crates/api/tests/` 里加测试：
- 上面两个场景各一个（和契约用例互补，直接用 Fake 的公开接口）；
- 已经完成的文档在取消时保持 20000（库里有两个文档，取消时第一个已完成）；
- 取消两次或取消已结束的任务保持原行为（`cancel_job` 对已结束的任务直接返回成功）；
- `errors` 场景下取消再重试的行为（第 1.6 点）。

## 4. 顺便检查（不一定要改）

对照真实 `domain` 检查一遍 Fake 取消**下载任务**和**切换模型任务**的行为：
- 取消下载任务：依赖这个下载的向量化任务以 50201（`ModelDownloadFailed`）结束，成员记为失败（Fake 的 `fail_model_job` 已经这样做，确认即可）；
- 取消切换任务：只清掉目标模型的向量，当前模型不变。

不一致的一并修，写进 PR 描述；一致的写“已核对一致”。

## 5. 完成标准

在 PR 描述里贴出命令和结果（没运行的写“未验证”和原因）：

| 检查 | 方法 |
|---|---|
| 格式 | `cargo fmt --all --check`；`rustfmt --edition 2021 --check crates/api/src/services/*.rs` |
| lint | `cargo clippy --locked --workspace --exclude mk-pdf --exclude mk-embed --all-targets -- -D warnings` |
| 测试 | `cargo test --locked -p mk-api`；整仓 `cargo test --locked --workspace --exclude mk-pdf --exclude mk-embed` |
| 契约 | `scripts/run-contract-rust.sh`、`scripts/run-contract-kotlin.sh`（需要 JDK 17；本机没有 Java 时由 CI 验证，写明） |
| 绑定不变 | `scripts/check-bindings.sh` 通过；`scripts/check-bindings-version.sh origin/main` 通过（绑定没有变化） |
| 依赖图 | `python3 scripts/check-deps.py`、`scripts/test-check-deps.sh` |
| 防御写法 | 按 `AGENTS.md` §3.6、§3.7 的关键词自查，PR 描述列出保留的每一处和理由；新增代码里没有错误描述字符串 |
| CI | PR 上的 GitHub Actions 全部通过 |

## 6. 提交和交接

- 提交信息 `类型: 说明`（例如 `fix: Fake 取消向量化时把未完成的成员记为 49900`），一个提交只做一件事；作者用 GitHub noreply 邮箱（`git -c user.name=CHEN010615 -c user.email=61571652+CHEN010615@users.noreply.github.com commit ...`）。
- **不自己合并**，PR 经编排者验收后由合并 agent 合并。验收通过后，由用户确认发布 `0.2.0-rc.2`（Fake 版，行为修正，绑定不变）；**你不要自己触发发布**。
- PR 描述（交接说明）写：改了哪些文件；`failed_docs` 对照真实 `domain` 的结论；第 4 节检查的结果；实际运行的命令和结果；没验证的事项；`errors` 场景锁存的影响。
- iOS 的 B1b 会在 `0.2.0-rc.2` 发布后用同样的两条路径做端到端 UI 测试，所以第 2 节的通过条件要和 iOS 记录里的一致：取消后成员 49900、库 20600 且 `failed_docs == 1`；`retry_failed` 返回新的 `embed_job`；新任务完成后成员和库都是 20000。
