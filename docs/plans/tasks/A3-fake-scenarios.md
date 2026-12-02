# A3 Fake 场景与夹具补全（剩余部分）

- 仓库：`mk-core`
- 分支：`feat/a3-fake-scenarios`（已有未提交的第一批改动，见 §1）
- 依赖的接口：api-v0（已冻结），重点是 §3.2、§6.3、§10、§12、§14
- 共同约定：[README.md](README.md)
- 后续使用方：A5 契约测试读取本任务产出的夹具数据文件；iOS App（B1）用这些场景开发和测试界面

## 0. 目标

让 Fake 版 core 能够：
- 稳定触发 §12 的全部 41 个错误码；
- 在重启后保留状态；
- 返回的高亮坐标对应真实 PDF 上的文字。

iOS 开发者只靠 Fake 就能做出并检查所有正常、空状态和出错的界面。

## 1. 现状

第一批改动已经验收通过：fmt、clippy、全部测试、依赖图检查都通过，绑定和 `main` 相比 0 行差异。这批改动在 `~/Documents/Projects/mk-core` 的工作区里，**还没有提交**。已完成的内容：

| 项目 | 状态 |
|---|---|
| `errors` 场景 | 已覆盖 13 个错误码：导入时按文件名触发 3 个，`test_connection` 按模型名触发 10 个。有测试 `tests/errors.rs` |
| `large` 场景 | 有分页遍历测试 `tests/large.rs`，记录了各列表接口的耗时 |
| 示例 PDF | `fixtures/pdf/` 下有 `sample.pdf`（10 页）、`passages.json`、生成脚本和 3 张高亮截图；**运行时还没有使用它们** |
| 场景说明 | `docs/fake-scenarios.md` |
| 测试辅助 | 适配器替身搬到了 `tests/support/mod.rs` |

**注意分支位置变了：**
- 编排者合并 PR #2 时，在共用检出目录里切换过分支。
- 现在 `feat/a3-fake-scenarios` 已快进到 `main`（`e9bf8d4`，多了一个删除 `a2-handoff.md` 的提交）。
- 未提交的改动原样保留，已核对过没有变化。
- 先把这批改动提交到该分支，再按 README 建自己的 worktree 继续。

## 2. 范围

| 可改 | 不可改 |
|---|---|
| `crates/api/src/`、`crates/api/tests/`、`crates/api/fixtures/`、`docs/fake-scenarios.md`、`crates/api/Cargo.toml` 的 `[dependencies]`（只允许新增 `serde`、`serde_json`） | 导出的接口形状（绑定必须和 `main` 一致）；`scripts/`、`.github/`；其他 crate |

## 3. 要做的事

### 3.1 坐标改用字符的完整字形框（loose box）

**问题**：生成脚本现在用的是 `get_charbox(index)`，也就是 PDFium 的紧框（只包住墨迹）。编排者用 PDFKit 独立核对时发现了两个后果：
- 每行末尾的“，”和结尾的“。”的墨迹偏左下，按紧框合并出来的矩形只到标点墨迹的右边缘。用 PDFKit 的 `page.selection(for: rect)` 取文字时，10 个片段全都漏掉了这些标点。
- 各行矩形的高度不一致，有的 15.31 点，有的 14.85 点。

**要求**：改用 `get_charbox(index, loose=True)`，对应 PDFium 的 `FPDFText_GetLooseCharBox`，然后重新生成 `passages.json` 和截图。真实的 `pdf` crate（B3a）也会按这条规则取框。

**验收方法**：重新生成后，用 PDFKit 在每个片段的 `rects` 里取文字，去掉空白后应该等于片段原文。编排者会用自己的检查程序复核，所以 PR 里也要附上你的核对方法和结果。

### 3.2 运行时使用示例 PDF 和片段坐标

1. 删掉 `state.rs` 里的 `SAMPLE_PDF` 常量，改为把 `fixtures/pdf/sample.pdf` 用 `include_bytes!` 嵌入，`open_core` 时写入 `data_dir/samples/sample.pdf`。
2. `make_hit` 不再硬编码 612×792 的页面和固定矩形，改为从 `passages.json` 读取每个片段的 `Location`。用 `include_str!` 嵌入，`serde_json` 解析，解析失败直接 `expect`，因为这是编译进来的数据。
3. 夹具文档的检索结果、问答引用、历史快照的坐标都来自这份数据。`App` 用 `pdf_file_path` 打开 `sample.pdf` 时，高亮要落在对应的文字上。

### 3.3 夹具数据迁出 Rust 代码

把场景的初始数据从 Rust 常量迁成 `fixtures/` 下的 JSON 文件，A5 的契约用例会引用里面的值。要迁的数据：
- 片段原文：现在的 `PASSAGES`，迁后和 `passages.json` 合并成一份，不要两处维护。
- 文档名：`DOC_NAMES`。
- 预置的厂商和模型。
- 问答的固定回答模板。
- 各场景的数量参数。

Rust 侧在编译期嵌入这些文件，启动时解析，不从磁盘读。

### 3.4 `errors` 场景补齐全部 41 个错误码

1. 在 `docs/fake-scenarios.md` 里给 §12 的**每一个**错误码写一行，列出它的触发方式和覆盖它的测试函数名。
2. 分两类：
   - **自然触发**：真实规则本来就会产生的错误，任何场景都能触发，例如 `NotFound`、`InvalidArgument`、`NameConflict`、`NotAllowed`、`StorageLocked`、`LibraryEmpty`、`ChatReadOnly`、`ChatBusy`、`PrivacyNoticeRequired`（`empty` 场景）、`ModelNotConfigured`、`ApiKeyMissing`、`JobConflict`、`JobNotFinished`、`NotPdf`、`Cancelled`，以及适配器返回错误时映射出来的 `FileUnreadable`、`FilePermissionDenied`、`FileNotDownloaded`、`SecretUnavailable`。这些直接复用现有行为，补上测试即可。
   - **需要 `errors` 场景触发**：其余错误码，在 `errors` 场景里用固定输入触发。
3. 三方模型和网络这类错误，除了现有的 `test_connection`，还要能在**问答**里触发。
   - 在 `errors` 场景中，`ask` 的问题文本等于约定的触发词时，这一轮以 `Finished`（`TurnStatus::Failed`）结束，并带上对应的错误码。
   - `RateLimited` 和 `NetworkInterrupted` 要先输出一部分 `Delta`，再失败，这样能测试“已生成的部分要保留”。
4. 向量化相关的错误码（`ModelDownloadFailed`、`ModelChecksumMismatch`、`EmbeddingFailed`、`OutOfMemory`）要体现在任务和文档状态上：
   - 任务以 `Failed` 结束，或者文档变成 `EmbeddingState::Failed`；
   - 之后 `retry_failed` 能恢复。
5. `Internal`、`StorageFull`、`StorageCorrupted`、`ContextTooSmall` 的触发方式由你设计，写进说明。
6. 触发输入都用 `fake-` 前缀，非 `errors` 场景一律不生效。现有测试已经验证过这一点，新增的触发方式也要覆盖。

### 3.5 `persist`

已有的设计说明（`docs/fake-scenarios.md` 的“A3 待完成”）可以照做，要点如下：

1. `persist: true` 时，每次状态变化后把带版本号的快照写入 `data_dir`。写法是先写临时文件，再改名，避免写到一半时被终止留下坏文件。
2. 快照里**不保存 API Key**。重新打开时，先恢复厂商配置，再用 `SecretStore.list_keys` 同步 `has_api_key`。
3. 重新打开后：
   - 未结束的任务处于 `Paused { Background }`，`enter_foreground` 后从上次的进度继续；
   - 导入任务中还没复制的文件，用保存的持久令牌通过 `SourceResolver` 重新打开；打不开的记为 `ImportOutcome::Interrupted`（api-v0 §3.2 第 3 条）；
   - 正在生成的回答改为 `Failed { NetworkInterrupted }`，已生成的文字保留（api-v0 §7.2）。
4. 快照的版本号和当前版本不一致，或者文件损坏时，`open_core` 返回 `StorageCorrupted`，不要悄悄丢掉数据重新开始。
5. `persist: false` 时行为和现在完全一样，不写任何文件。

### 3.6 收尾

`docs/fake-scenarios.md` 只保留使用说明：场景、触发表、PDF 夹具。删掉“A3 待完成”“首批改动验证”这类过程记录，移到 PR 描述里。

## 4. 完成标准

在自己的 worktree 根目录运行，并贴出结果：

| 检查 | 命令或方法 |
|---|---|
| 格式 | `cargo fmt --all --check` 和 `rustfmt --edition 2021 --check crates/api/src/services/*.rs` |
| lint | `cargo clippy --workspace --all-targets -- -D warnings` |
| 测试 | `cargo test --workspace` |
| 依赖图 | `python3 scripts/check-deps.py` |
| 绑定一致 | README 附录的方法，`diff` 结果 0 行 |
| 错误码覆盖 | 用一个测试读取 `ErrorCode` 的全部 41 个变体，逐个确认每个都有触发用例。新增错误码而没有补触发方式时，这个测试应该失败 |
| persist | 至少包括：①关闭后重新打开，数据仍在；②导入进行到一半时关闭，重新打开后继续，失效的令牌记为 `Interrupted`；③向量化进行到一半时关闭，重新打开后从原进度继续；④快照里不出现 API Key（用测试检查文件内容）；⑤快照损坏时返回 `StorageCorrupted` |
| PDF 坐标 | 按 §3.1 用 PDFKit 核对，10 个片段的文字全部一致；重新生成的截图附在 PR 里 |
| iOS 产物 | `scripts/build-ios-fake.sh` 构建成功 |

## 5. 交接

除了 README 要求的内容，PR 描述里还要写：
- 错误码触发表相对上一版改了哪些；
- 快照格式和版本号的规则；
- 有没有哪个错误码在 Fake 里无法合理触发。如果有，写明原因，不要硬造。
