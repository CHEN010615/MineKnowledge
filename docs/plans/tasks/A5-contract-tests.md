# A5 契约测试

- 仓库：`mk-core`
- 分支：新建，例如 `feat/a5-contract`，基于 `main`（`ada36f3` 或更新）
- 依赖的接口：api-v0 全文，重点是 §1.4（流的规则）、§1.5（数据变化通知）、§7.2（回答流）、§10（任务）、§12（错误码）、§14（Fake）；architecture.md §3.4 第 2 条、§5.5 第 4 条
- 依赖的产出：A3 的夹具数据（`crates/api/fixtures/*.json`）和场景说明（`docs/fake-scenarios.md`）
- 共同约定：[README.md](README.md)
- 后续使用方：B3f（真实版 core 必须通过同一批用例）；B1、B2（App 开发者通过用例了解接口的行为）

## 0. 目标

把“App 调用 core 时会看到什么”写成**和语言无关的数据文件**。也就是给一串调用，写明期望的返回值、错误码和事件序列。然后用两个执行器跑同一批用例：

1. **Rust 执行器**：直接调用 `mkcore` crate。
2. **Kotlin 执行器**：通过 UniFFI 生成的 Kotlin 绑定，在 JVM 上调用宿主机构建的 `libmkcore`。它的作用是证明 Kotlin 绑定本身是可用的，包括异步方法、流、回调式适配器和错误的转换（architecture.md §3.4 第 2 条）。

现在两个执行器都只跑在 Fake 上。B3f 完成后，同一批用例再跑在真实版 core 上（architecture.md §5.5 第 4 条）。

## 1. 范围

| 可改 | 不可改 |
|---|---|
| `crates/api/contract/`（新建：用例、用例格式说明、Kotlin 执行器工程）；`crates/api/tests/contract.rs`（新建：Rust 执行器）；`scripts/run-contract-*.sh`（新建）；`.github/workflows/contract.yml`（新建） | `crates/api/src/` 和 `crates/api/fixtures/`（只读）；`.github/workflows/ci.yml`（A6 正在改，避免两个任务改同一个文件）；`bindings/`（归 A6）；其他 crate |

1. 发现 Fake 的行为不符合 api-v0：**不要改 Fake，也不要改用例去迁就 Fake。** 把用例标记为 `known_failure`，写上原因和对应的 api-v0 条目，在交接说明里列出来，由编排者安排修复。
2. Kotlin 绑定生成到临时目录，不写入 `bindings/`。A6 合并后，再由编排者决定是否改成使用提交的绑定。

## 2. 用例格式

格式由你设计，写在 `crates/api/contract/FORMAT.md`。至少要满足下面几条。

1. **一个用例的内容**：
   - 场景（`default`、`empty`、`errors`、`large`）和 `FakeOptions` 的参数；
   - 适配器替身的配置，例如某个文件读到一半返回 `PermissionDenied`，或者 `SecretStore` 返回 `Unavailable`；
   - 依次执行的步骤。
2. **一个步骤的内容**：
   - 调用哪个服务的哪个方法，参数是什么；
   - 期望的结果：成功时的返回值，或者失败时 §12 的错误码和 `retryable`；
   - 如果步骤会打开流（`AnswerStream`、`JobStream`、`ChangeStream`），还要写期望的事件序列。
3. **变量**：
   - ID、时间戳这类每次运行都不同的值不写死。
   - 可以把某一步返回的 ID 存成变量（例如 `$doc1`），后面的步骤引用它。
   - 时间戳只检查先后关系，或者忽略。
4. **事件序列的匹配**：
   - 支持“恰好是这些事件”和“按顺序包含这些事件”。
   - 支持“某类事件出现一次或多次”，用来匹配 `Delta`、`ProgressChanged` 这类重复出现的事件。
   - 支持“以某个事件结束，之后返回 `None`”。
   - 不能依赖具体的时序。`speed` 调大之后结果要稳定，CI 上满载时也要稳定。
5. **夹具里已有的值不要抄进用例**，例如文档名、片段原文、厂商名、模型名。用例要引用 `crates/api/fixtures/*.json` 里的值，否则夹具一改，用例就会悄悄失效。
6. **适用范围标签**：每个用例标明是只适用于 Fake（`fake_only`，例如用 `fake-` 前缀的输入触发错误），还是真实版 core 也必须通过。

## 3. 用例要覆盖的内容

| 方面 | 至少要有的用例 | 依据 |
|---|---|---|
| 主流程 | 导入（含重复跳过）→ 建库（先下载模型，再向量化）→ 检索 → 新建对话 → 两轮问答 → 历史记录 → 删除文档后，历史里对应位置变成空 | v1-scope §4；api-v0 §3～§8 |
| 回答流 | 正常结束；`stop` 和 `cancel()` 都以 `Finished`（状态为 `Stopped`）结束；释放流之后生成继续，`watch_active_turn` 能接上，接上后先收到 `Started` 和一个包含已生成全部文字的 `Delta`；上一轮还在生成时再提问，返回 `ChatBusy`；`retry_last` 的前提条件 | api-v0 §1.4、§7.2 |
| 任务 | 两条队列同时运行；`Embed` 打断 `SwitchModel`（状态变为 `Paused { Preempted }`）；`enter_background` 和 `enter_foreground`；`cancel_job` 和 `JobStream.cancel()` 的区别：后者只停止观察，任务继续；`job_result` 在任务结束前返回 `JobNotFinished`；`dismiss_job` | api-v0 §10 |
| 数据变化通知 | 增删改之后收到对应类别的 `DataChange`；同一类变化在短时间内合并成一次；`cancel()` 之后直接结束 | api-v0 §1.5 |
| 错误 | §12 的每个错误码至少有一个用例，触发方式按 `docs/fake-scenarios.md` 的表；同时检查 `retryable` 和 §12 一致；`detail` 里不出现 API Key 和用户问题 | api-v0 §1.6、§12 |
| 流的通用规则 | 返回 `None` 之后再调用 `next()` 仍然是 `None`；`cancel()` 之后先返回已排队的事件，再结束 | api-v0 §1.4 第 2、3 条 |
| 分页 | 游标翻页能取到全部数据且不重复；`limit` 的边界值 | api-v0 §1.7 |

**“未知事件”不在这次的范围内。** architecture.md §5.5 第 4 条原来提到契约测试要覆盖“未知事件”，现已改为不含（用户已确认）。原因是绑定和库是一起生成、一起发布的，运行时 App 不会收到它不认识的枚举值。api-v0 §1.8 要求 App 写默认分支，是为了 core 升小版本、新增枚举值之后 App 代码还能编译通过，这是 App 侧代码的要求，契约测试测不到。在 `FORMAT.md` 里写明这一点，不要硬造“未知事件”的用例。

## 4. 两个执行器

1. **Rust 执行器**（`crates/api/tests/contract.rs`）：
   - 读取全部用例，逐个执行。
   - 适配器替身可以参考 `crates/api/tests/support/`，复制一份过来，不要改原来的文件。
   - 失败时报告是哪个用例、第几步，以及期望值和实际值。
2. **Kotlin 执行器**（`crates/api/contract/kotlin/`）：
   - 用 Gradle 建一个 JVM 工程，依赖 JNA 和 kotlinx-coroutines。
   - 从宿主机的 `libmkcore`（Linux 上是 `.so`，Mac 上是 `.dylib`）生成 Kotlin 绑定，通过 `jna.library.path` 加载。
   - 读取**同一批**用例文件，用 Kotlin 实现同样的执行逻辑和 4 个适配器替身（`FileSource`、`FolderSource`、`SourceResolver`、`SecretStore`，再加上 `BackgroundScheduler`）。
   - JDK、Gradle、Kotlin 的版本由你选定，并在交接说明里写明，由编排者回填到整合仓库的 `docs/toolchain.md`。
3. 两个执行器各自维护一份方法名到实际调用的映射，覆盖用例里用到的全部方法。如果用例用到了某个执行器没有实现的方法，这个执行器要报错，不能跳过。
4. `scripts/run-contract-rust.sh` 和 `scripts/run-contract-kotlin.sh` 从仓库根目录一条命令就能运行。

## 5. CI

新建 `.github/workflows/contract.yml`，在推送和 PR 时，在 Ubuntu 上运行两个执行器。不要改 `ci.yml`。

## 6. 完成标准

| 检查 | 方法 |
|---|---|
| 格式和 lint | `cargo fmt --all --check`、`cargo clippy --workspace --all-targets -- -D warnings` 通过；Kotlin 工程能编译，没有警告 |
| 两个执行器都通过 | 两个脚本在本机和 CI 上都通过，`known_failure` 的用例除外，并且要逐条列出 |
| 执行器能发现错误 | 临时改坏一个用例的期望值，例如把错误码写错，或者少写一个事件，两个执行器都应该失败，附上输出 |
| 稳定 | 两个执行器各连续运行 5 次都通过；Rust 执行器在 CPU 满载时再运行 3 次。不要用延长等待时间的办法掩盖时序问题 |
| 覆盖 | 交接说明里有一张表，对照 §3 的每一行列出对应的用例，再列出 41 个错误码各由哪个用例覆盖 |
| 不影响对外接口 | `crates/api/src` 没有改动；绑定和 `main` 一致（README 附录的方法） |

## 7. 交接

除了 README 要求的内容，PR 描述里还要写：
- 用例格式的要点，以及在格式上做的取舍；
- 全部 `known_failure`：每一条写明原因和对应的 api-v0 条目；
- Kotlin 绑定在 JVM 上暴露出来的问题，例如异步方法、回调、错误类型转换出错的情况；
- 选定的 JDK、Gradle、Kotlin 版本。
