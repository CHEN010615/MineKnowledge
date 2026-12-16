# 任务说明的共同约定

本目录每个文件是一份可以直接交给智能体的任务说明。总计划见 [../2026-12-01-v1-remaining-work.md](../2026-12-01-v1-remaining-work.md)。所有任务都遵守整合仓库的 [AGENTS.md](../../../AGENTS.md) 和 `mk-core` 根目录的 `AGENTS.md`。下面几条对每个任务都适用，各任务说明里不再重复。

## 工作区

1. **在自己的 worktree 里工作。** 多个智能体共用 `~/Documents/Projects/mk-core` 这个检出目录，在里面切分支会把别人未提交的改动带到另一个分支上。开工时用 `git worktree add ../mk-core-<任务编号> -b <分支名> origin/main` 建自己的目录，只在那里改代码和切分支。
2. 一个任务一个分支，通过 PR 合并到 `main`，不直接推送 `main`。
3. 提交用 GitHub noreply 邮箱：在自己的 worktree 里执行 `git config user.email 61571652+CHEN010615@users.noreply.github.com`。不要用全局配置里的个人邮箱。
4. 提交信息用 `类型: 说明`，一个提交只做一件事。

## 不变的约束

1. **接口形状不变。** api-v0 已冻结。除非任务说明明确允许，导出的类型、方法签名和错误码都不能改。验证方法：从 `main` 和自己的分支分别生成 Swift 绑定，用 `diff -ru` 比较，结果必须是 0 行。命令见 [附录](#附录绑定一致性检查)。
2. 需要改接口或改 `ports` 的 trait 形状时，停下来，到整合仓库的 `docs/proposals/` 写提案，不在代码里预先实现。
3. 遇到任务说明没覆盖、而且猜错了代价大的问题，停下来问编排者。

## 交付

1. **完成标准里的每条命令都要实际运行**，把命令和结果贴进 PR 描述。没运行的写“未验证”。
2. **交接说明写在 PR 描述里**（AGENTS.md §2.5），不要提交成仓库里的文件。内容包括：做了什么、验证结果、保留的防御写法及理由、没做完和发现但不在范围内的问题。
3. 任务做到一半需要交接时，也按上面的格式写进 PR 描述，PR 标成草稿。

## 附录：绑定一致性检查

在自己的 worktree 根目录运行：

```bash
git worktree add --detach /tmp/mk-main origin/main
(cd /tmp/mk-main && CARGO_TARGET_DIR=/tmp/mk-main-target cargo build -p mk-api && CARGO_TARGET_DIR=/tmp/mk-main-target cargo run -p uniffi-bindgen -- generate --library /tmp/mk-main-target/debug/libmkcore.dylib --language swift --out-dir /tmp/bind-main)
cargo build -p mk-api && cargo run -p uniffi-bindgen -- generate --library target/debug/libmkcore.dylib --language swift --out-dir /tmp/bind-branch
diff -ru /tmp/bind-main /tmp/bind-branch
git worktree remove --force /tmp/mk-main
```

在 Linux 上把 `libmkcore.dylib` 换成 `libmkcore.so`。

## B3 真实 core 的共同约定

B3a～B3f 各一份说明，下面几条对每一份都适用。交给智能体执行时的流程（阶段、停下来确认的点、交接）见 [B3-dispatch.md](B3-dispatch.md)。第一次验收后的修改要求见 [B3-review-2026-12-03.md](B3-review-2026-12-03.md)。后续任务（pdfium 归档发布、int8 量化验证、模型转换与托管）的转发说明见 [B3-followups-2026-12-06.md](B3-followups-2026-12-06.md)。Fake 取消向量化行为的修正见 [A9-fake-embed-cancel.md](A9-fake-embed-cancel.md)，iOS App 的任务说明见 [B1-ios-app.md](B1-ios-app.md)，Android 工程骨架的任务说明见 [B2-android-skeleton.md](B2-android-skeleton.md)。

### 开工条件

1. [A4](A4-ports.md)（`mk-core` PR #6）已合并，并且包含 [ports 缺口提案](../../proposals/2026-12-02-ports-gaps.md)（已批准）的修改，见 A4 §5。合并前不开工：trait 的形状还在改。
2. 编排者已在 `main` 上建好空 crate 骨架：`crates/{pdf,embed,index,llm,domain}`，包名 `mk-<目录名>`，加入 workspace 的 `members`，并在 CODEOWNERS 里登记负责方（mk-core PR #10）。骨架由编排者一次建好，各任务就不用同时改根目录的 `Cargo.toml`。骨架的 `Cargo.toml` 不声明依赖（空 crate 声明了会触发 cargo 的 unused dependency 警告），负责方开工时自己加上 `mk-ports`，测试用的 dev-dependency 开启 `testing` 特性。

### 范围

| 可改 | 不可改 |
|---|---|
| 自己的 `crates/<名称>/`；新增 `.github/workflows/<名称>.yml`（只跑自己 crate 的检查，参照 `ports.yml`）；`Cargo.lock` 里因为自己的依赖产生的变化 | 其他 crate、`ports`、`api`、根目录 `Cargo.toml`、`scripts/`、已有的工作流、`bindings/` |

- `Cargo.lock` 冲突时，rebase 到最新的 `main`，再运行一次 `cargo build` 重新生成，不手工合并。
- 根目录 `Cargo.toml` 确实要改（例如 workspace 级的 `[patch]`、profile），写进交接说明交给编排者。

### 规则

1. **黑盒**：实现 crate 只依赖 `mk-ports` 和外部库，彼此不依赖，也不依赖 `domain`（architecture.md §4.2）。`scripts/check-deps.py` 已经包含所有计划中的 crate。
2. **只公开一个类型**：只公开实现 trait 的类型，以及构造它需要的参数类型（例如 `SqliteIndexStore::open(path, options)` 和 `IndexOptions`）。其余都是私有的。
3. **一致性测试**：在自己 crate 的 `tests/` 里调用 `mk_ports::conformance` 的套件，`mk-ports` 作为 dev-dependency 开启 `testing` 特性。套件失败时修实现，不改套件；认为套件写错了，停下来告诉编排者。
4. **错误在边界映射一次**：外部库（pdfium、llama.cpp、SQLite、HTTP）返回错误的地方，直接映射为 `PortError`；能对应到具体变体的，不用 `Internal`。映射表写进代码注释。
5. **不按平台写条件编译**：只有 `embed` 可以按构建特性选择推理后端（architecture.md §4.4）。
6. **资源参数从构造参数传入**：线程数、批大小、内存预算来自 api-v0 §2 的 `DeviceProfile`，由组合根（B3f）传入，crate 里不写死。
7. **日志**：不记录 API Key、请求头、文档正文、用户问题（architecture.md §6）。

### 平台验证

负责方在 Windows（WSL2）上开发，能直接验证的是 Linux 和 Android：

| 目标 | 谁来验证 |
|---|---|
| `x86_64-unknown-linux-gnu`：测试、clippy | 负责方，每次提交 |
| `aarch64-linux-android`、`x86_64-linux-android`：用 `cargo ndk` 交叉编译 | 负责方，NDK 和 `cargo-ndk` 版本见整合仓库 `docs/toolchain.md` §3 |
| `aarch64-apple-ios`、`aarch64-apple-ios-sim`：交叉编译 | 编排者在 Mac 上验证，结果写进 PR 评论。带 C/C++ 依赖的 crate（`pdf`、`embed`、`index`）在交接说明里写清楚 iOS 的构建方式 |

### 体积

`pdf`、`embed`、`index` 引入了原生库。交接说明里写明：本 crate 让 Android 每个 ABI 的 `.so`（裁剪后）增加了多少字节。真实版 core 每个 ABI 合计不超过 20 MB（architecture.md §11），超出预期时先报告，不要自行裁功能。
