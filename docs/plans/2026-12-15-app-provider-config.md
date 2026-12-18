# 联网问答厂商配置移交 App 实施计划

> **执行说明**　按仓库归属逐项执行并勾选 `- [ ]`。使用 Superpowers 时，按任务选择 `superpowers:subagent-driven-development` 或 `superpowers:executing-plans`。

**目标**　内置和自定义厂商统一由 App 管理，Core 只接收当次调用需要的目标、模型预算、密钥和稳定引用。已有对话仍能查看和继续使用。

**架构**　App 非 UI 模块负责选模型、读配置和取密钥。Core 保留历史、联网确认、预算、检索和网络执行。两个 App 使用同一套目录约定，不共享用户配置或凭据。

**技术栈**　Rust、UniFFI 0.33、SQLite、Swift 6、Keychain、Kotlin/JVM、Android Keystore。

**依据**　[接口变更提案](../proposals/2026-12-15-app-provider-config.md) · [协作流程](../../AGENTS.md) · [现行接口](../api-v0.md) · [状态码](../status-codes.md)

**2026-12-15 · 已批准**　按发布决定直接采用正式版 `v0.3.0`，跳过原定的 `v0.3.0-rc.1`。见[发布交接](#core-030-正式发布与-ios-升级)和[本地真机记录](#ios-本地真机记录2026-12-15)。

**2026-12-17 核对**　任务 1～3 随 Core PR #40 交付。任务 4 的 B4 双协议联调和任务 5 已交付，任务 7 已验收 iOS 与 Core 的锁定组合。默认超时时长实测、Android 真实 AAR 和任务 6 尚未完成。见[各工作区下一步任务](2026-12-18-next-tasks.md)。旧版失败记录等缺少逐项证据的检查保留未勾选。

## 全局约束

- 先评审接口，再改夹具和 Fake、契约测试、真实实现，发布 Core 后升级 App。冻结文档与本稿冲突时，批准前遵守现行接口。
- 共享的 `api` 由接口负责方评审。保留 `ports` 形状和 crate 依赖方向。仅用脚本生成绑定，禁止手改。不得保留旧 API 包装或同时链接两套 Core。
- 正式网络请求和测试连接都走既有传输边界。只用合成凭据及回环模拟厂商做验收。日志只记录数字状态和非敏感标识。拒绝、取消或失败后不自动改投其他目标。
- 各任务先写失败用例并记录失败原因，再按最小范围实现、复跑、独立提交。迁移职责时保留同等行为覆盖，在交接说明列明旧测试与新测试的对应关系。
- 路径相对各自仓库根目录。核对基线为 MineKnowledge 的 `a083dfe`、mk-core 主线的 `d1e5ef3` 和 mk-app-ios 的 `c6dd18e`。M3 已随 #38 合入。#39 仅涉及 `crates/embed` 的 Metal 取消逻辑，本次不改。

## 评审重点

| 容易遗漏的场景 | 通过条件 | 验证任务 |
| --- | --- | --- |
| 地址、协议或内置目标发生变化 | 新地址收不到旧 Key，旧会话不改投新目标 | 5、7 |
| 取 Key 期间发生删除或切换 | 过期请求不能登记，已经开始的轮次继续用原配置 | 2、3、5 |
| 重新生成前置检查失败 | 不丢失上次的部分回答，不多出轮次 | 2、3、5 |
| 升级时磁盘写入失败或进程退出 | 历史和设置可恢复，重复启动不覆盖用户修改 | 1、5 |
| 安全存储未解锁或没有密钥 | 50302 与 40101 可区分，离线启动和历史不受阻 | 5、7 |

---

## 交付顺序与负责方

| 任务 | 负责方 | 输入 | 可交付结果 |
| --- | --- | --- | --- |
| 0　冻结新契约 | MineKnowledge 编排者及各端评审人 | 0.2.0 和提案 | 获批的 0.3.0 签名、升级边界和分工 |
| 1　Fake 与导出 | mk-core / api | 任务 0 | 新接口、Fake、快照迁移、生成绑定 |
| 2　跨语言契约 | mk-core / A5 | 任务 1 | Rust 与 Kotlin 执行相同用例 |
| 3　改造主线 M3 | mk-core / B3e | 任务 2 | 移除 domain 的厂商存储与密钥依赖，按当轮配置执行 |
| 4　装配与发布 | mk-core / B3f、发布负责人，MineKnowledge / B4 提供模拟服务 | 任务 3 | 正式版 `v0.3.0` 的 iOS 双产品和 Android Fake |
| 5　iOS 配置和调用 | mk-app-ios / B1、C1 | 任务 4 的精确标签 | 配置、密钥、升级及问答全流程 |
| 6　Android 接线 | mk-app-android / B2 | `core-fake:0.3.0` | 骨架编译、启动和平台说明 |
| 7　整合验收 | MineKnowledge / C1 | 任务 5、6 各端候选提交 | 按平台记录端到端证据，流水线只锁定已验证的组合 |

任务 1、2 在同一 Core 接口 PR 内按顺序提交和评审，避免旧执行器与新绑定混用。任务 5、6 可以分别推进。

## 任务 0　评审并同步文档

**文件**　`MineKnowledge/docs/` 下的 `api-v0.md`、`architecture.md`、`v1-scope.md`、`status-codes.md` 和 [总计划](2026-12-01-v1-remaining-work.md)。

- [x] 记录提案第 6 节的三项决议。核对已发布制品与真实数据范围。若真实 v7 已被用户使用，先补迁移方案和数据保留测试，不能按开发库处理。
- [x] 按提案第 2 节更新 api-v0 §1、§2、§7、§11、§13、§14。保留 §15。同步架构 §3–§6、§10 和首版范围 §3.4、§3.6、§6、§8。说明 40101、40402、50302 的本地来源与重试语义，保留已分配的码值。
- [x] 同步 [B3e](tasks/B3e-domain.md) 的 M3 职责变化、[B3f](tasks/B3f-api-root.md) 的装配签名、[B1](tasks/B1-ios-app.md) 与 [B2](tasks/B2-android-skeleton.md) 的适配器责任。明确 B3f 直接对接任务 3 的新构造参数，取消原计划中接入 `SecretStore` 的步骤。
- [x] 用 `git diff --check` 检查文档，逐一核对 14 个原方法的归属。将获批签名、状态表、目录样例和升级格式作为任务 1 的输入，单独提交文档修订。

## 任务 1　先让 Fake 接受当轮配置

**文件**　`mk-core/crates/api/` 下的 `Cargo.toml`、`fixtures/`、`src/{lib,adapters,types,validation,state,fixtures,persist,services}.rs`、`src/services/{core,chats,jobs,providers}.rs`、`tests/{smoke,errors,large,persist,persist_import,persist_folder}.rs` 及 `tests/support/`。同步根目录的 `Cargo.toml`、`Cargo.lock`、`bindings/`、`docs/fake-scenarios.md` 与 `scripts/build-ios-release.sh` 的 Swift 调用探针。

**接口**　按提案 §2.2 导出三参数 `open_core`、`ChatTarget`、`ChatConfig` 和 `ChatService`。保留 `ApiFormat`、`ModelRef`、`ConnectionTestResult`。

- [ ] 在 `tests/persist.rs` 先固定一份用旧版生成的合成 v2 快照，含自定义厂商、预置模型覆盖值、默认引用、已确认状态和有回答的对话。测试输入不能使用用户数据。增加以下断言，先用旧版跑出差异。

```text
upgrade_keeps_history      -> v3 中原对话和确认状态不变，无厂商列表、默认值或 Key
export_write_failure       -> v2 字节不变，重开可再导出
interrupt_after_export     -> 重开完成 v3，交接文件内容唯一且可读
invalid_snapshot           -> 50003，原文件不变
export_unsafe_url          -> 旧地址有用户信息、查询串或片段时，导出地址为 null，不含原值
```

- [x] 将 `fixtures/scenarios.json` 里的默认模型改为示例历史使用的固定引用，移除 Fake 对 `fixtures/providers.json` 的运行时依赖。给 App 交付[旧 Fake 目录样本](fixtures/providers-fake-v2.json)，保留原字段、ID 和 `default` 的两项模拟配置标记。`empty` 无默认选择和已配置密钥，内置模板仍由 App 展示。
- [ ] 在 `tests/smoke.rs`、`tests/errors.rs` 先覆盖提案 §3 的空白 Key、越界预算、过期引用、未授权和连接测试。测试连接时，显式传入空白 Key 会使 M3 抛 40000，Fake 则会按厂商的 `has_api_key` 判断。新接口统一按缺少 Key 处理，问答抛 40101，测试连接返回状态 40101。运行 `cargo test --locked -p mk-api --test smoke --test errors --test persist`，确认旧签名无法满足用例。
- [x] 合并 Fake 和 M3 已有的地址校验用例，覆盖用户信息、查询串、片段和调试 HTTP 限制。将 M3 的 `url` 解析规则用于 `api::validation::valid_base_url`，让两种构建在同一入口校验。保留 `llm` 发请求前的出站判定。
- [x] 移除 `ProviderService`、`SecretStore`、`Providers` 事件、启动扫描和测试替身。改造对话入口与参数校验，接入确认状态和测试连接。将 Fake 原有的 `context_window - max_output >= 6000` 替换为提案 §3 的 `fits_rag` 计算。Fake 保留无外网的正常及错误场景。所有 `open_core` 调用和发布探针一并更新。将 40402 和由密钥存储产生的 50302 场景转到任务 5，用实际保留的 Core 错误码集合逐项断言。
- [x] 按提案 §5.1 执行 v2 → v3。测试旧数据、升级中断和新建目录三条路径。只在版本迁移时读取旧厂商字段。保留未知版本拒绝测试。
- [x] 工作区版本改为 `0.3.0`，由 Cargo 更新锁文件，执行 `scripts/generate-bindings.sh` 和 `scripts/check-bindings.sh`。复跑上面的定向测试，逐项审阅 Swift、Kotlin 和头文件差异，提交 Fake 和绑定。

## 任务 2　用两种语言验证同一份调用契约

**文件**　`mk-core/crates/api/contract/` 下的 `FORMAT.md`、`cases/{main-flow,answer-stream,history-trimmed,changes,errors}.json`、`rust/{driver,adapters,view}.rs`、`kotlin/src/main/kotlin/contract/{Calls,Adapters}.kt` 以及 `crates/api/tests/contract.rs`。

**接口**　执行器调用 `chats.create_chat(library, ref)`、`chats.ask(id, question, config, key)`、`chats.retry_last(id, config, key)` 及提案 §2.2 的确认、预算和连接测试方法。用例只用无效的合成凭据。

- [ ] 先改 JSON，再运行 `scripts/run-contract-rust.sh` 和 `scripts/run-contract-kotlin.sh`，确认旧驱动无法执行新参数。为以下场景分别增加用例。

```text
privacy_before_send       -> 40302，无新轮
wrong_model_ref           -> 40000，无新轮
retry_preflight_failed    -> 错误前后最后一轮的 id、正文和状态相同
rag_budget_boundary       -> (6240, 2048) 为 false，(6241, 2048) 为 true
probe_result              -> 20000 有延迟，40100 无延迟
probe_blank_key           -> 空白 Key 返回结果状态 40101，无延迟、无请求
```

- [x] 在两端移除 `providers.*`、`adapters.secret_error` 和旧参数转换，消费相同的 `model_ref` 与 `target`。变更通知用两个仍有效的事件种类继续检验合并与取消。保留问答失败、重试、重连和唯一终态的原断言。
- [x] 对照 `docs/fake-scenarios.md` 逐项核对原有的 41 个错误码。Core 的 `all_frozen_error_codes_have_scenarios` 覆盖其中 39 个，40402 和 50302 转到 App 任务 5，对应测试见下方交接表。禁止只降低预期计数或伪造 Core 触发入口。
- [x] 两个脚本复跑通过，按 `crates/api/contract/cases/*.json` 的 `id` 和 `fake_only` 核对执行范围，Rust 和 Kotlin 各跑 Fake 38 项、真实版 16 项。随后执行 `cargo test --locked -p mk-api`、`scripts/check-bindings-version.sh origin/main`，提交两端驱动和用例，连同任务 1 一起评审。

## 任务 3　改造主线 M3 的对话与存储

**文件**　`mk-core/crates/domain/` 下的 `Cargo.toml`、`src/{lib,types,store,providers,chats,jobs,rag}.rs`、`src/chats/{storage,streaming}.rs` 和 `docs/m3-design.md`。同步根目录 `Cargo.lock`。测试涉及 `tests/{m3,providers,import,m2a,m2b,m2c}.rs`、`tests/support/{mod,chat}.rs` 和 `src/switching/tests.rs`。

**接口**　主线的 `mk_domain::ChatConfig { client, secrets }` 是启动依赖。将 `Config.chat` 和 `Shared.chat` 改为 `chat_client: Arc<dyn mk_ports::ChatClient>`，删除原启动类型。提案的 `ChatConfig` 只在 UniFFI 表示单次请求。领域层接收当次模型引用、名称、预算和已验证的 `Endpoint`，经既有 `ChatClient.stream` 调用网络。

- [x] 从任务 2 的变更继续。先跑 `cargo test --locked -p mk-domain --test m3 --test providers`，记录现有行为。将目录、默认值和密钥用例对应到任务 5。按已批准的提案 §6，原 `model_switch_during_secret_read_applies_only_to_the_next_turn` 改由下列两个切换用例和任务 5 的 `testSwitchDuringRead` 分别覆盖。
- [ ] 在 `tests/m3.rs` 和 `tests/providers.rs` 用记录调用的 FakeChatClient 先验证以下行为，运行 `cargo test --locked -p mk-domain --test m3 --test providers` 确认与旧实现的差异。

```text
switch_before_registration -> 旧引用返回 40000，调用数 0
switch_during_stream       -> 当轮为 A，下一轮为 B，重开后两轮分别保留 A、B
retry_with_new_key         -> 旧轮在前置失败时保留，成功登记后仅替换一次，使用新凭据
probe_without_documents    -> 只有 Reply OK.，输出上限 8，超时 15 秒，无历史写入
chat_budget_too_small      -> Finished(40002)，调用数 0
```

- [x] 移走目录和密钥管理，删除 `provider_writes`、`providers::cleanup`、`providers::init` 及已移到 api 的 `url` 依赖。保留 `ModelRef`、联网确认、连接测试和 `rag::fits_rag`。验证 v8 新库不含三张配置表，保留对话和轮次的两个 ID，重开可读取确认状态。v7 或未知库报 50003，文件保持原状。
- [x] 移除 `ChatService::begin` 中的读密钥步骤及 `chat.model = selected`。在 `chats/storage.rs` 的 `begin` 事务内先核对引用，再替换旧轮。保留 `available` 对忙、只读和可重试性的检查，包括终态写入失败时的 `unsaved_statuses`。保留挂起、取消、断流恢复、历史分页和删除来源的测试。
- [ ] 复跑定向测试及 `cargo test --locked -p mk-domain`、`cargo clippy --locked -p mk-domain --all-targets -- -D warnings`。检查数据库、WAL、快照和事件中没有凭据标记。通过后提交 M3 修改，附行为覆盖对照。

## 任务 4　装配真实版并交付同一版绑定

**文件**　沿用 [B3f §2–§4](tasks/B3f-api-root.md) 的 `crates/api/`、`scripts/`、`Package.swift`、`android/`、`.github/workflows/{ci,contract,release}.yml`。B4 提供本机模拟厂商，验收不依赖外部账号。

- [x] 先对两种协议各设一个回环目标，记录请求计数、路径和测试断言结果，不记录请求头或原文。用相同场景验证目标路径、分段 SSE、401、429、断流、取消和重定向拒绝。检查拒绝时第二个目标收到 0 次请求。见 [B4 双协议验证](https://github.com/CHEN010615/MineKnowledge/pull/3)，16 个场景通过。
- [x] 按任务 1 的签名接入任务 3。测试连接与问答共用传输检查。实现 B3f 的双构建契约执行方式，确保脚本实际加载选中的库，不能将默认 Fake 结果当作真实版结果。
- [ ] 核对真实版普通问答 60 秒和探测 15 秒的连接与空闲上限。已核对默认参数和短时测试，正式时长仍须分别实测，见[验收判据](2026-12-16-next-tasks.md#配置移交任务-4-的剩余验收)。
- [x] 执行下列检查。按 B3f 在具备原生依赖的环境执行真实版测试、绑定比较、iOS 两切片和 Android Fake 消费验证。Rust、Kotlin 均需列出执行总数和仅适用 Fake 的用例。两种构建生成的 Swift、Kotlin、C 绑定应逐字节一致。

```sh
cargo fmt --all --check
cargo clippy --workspace --exclude mk-pdf --exclude mk-embed --all-targets -- -D warnings
cargo test --workspace --exclude mk-pdf --exclude mk-embed
python3 scripts/check-deps.py
scripts/test-check-deps.sh
scripts/check-bindings.sh
scripts/check-bindings-version.sh origin/main
scripts/test-check-bindings-version.sh
scripts/build-ios-fake.sh
scripts/run-contract-rust.sh
scripts/run-contract-kotlin.sh
cargo test --locked -p mk-api --no-default-features --features real
cargo clippy --locked -p mk-api --no-default-features --features real --all-targets -- -D warnings
scripts/check-release-version.sh 0.3.0
```

- [x] 通过 CI 发布 `v0.3.0`，核对标签、下载地址、校验和、两个 SwiftPM 产品及 Android Fake 坐标。
- [ ] Android 真实版单独跟进 TLS 入口评审、AAR 和双 ABI 消费验证。

## 任务 5　iOS 接管配置、Keychain 和调用

**文件**　`mk-app-ios` 的 `App/MineKnowledgeApp.swift`、`App/UITestFixtures.swift`、`AppModules/Package.swift`、`MineKnowledge.xcodeproj/project.pbxproj`、项目的 `Package.resolved`。在 `AppModules/Sources/MKCoreAdapters/` 增加 `ProviderStore.swift` 和 `Resources/providers.json`，在包清单注册资源，复用 `KeychainSecretStore.swift`。在 `AppModules/Sources/MKPages/` 更新 `SettingsProviders.swift`、`SettingsProviderEditors.swift`、`ConversationExecution.swift`、`ConversationPages.swift`、`ConversationHistory.swift` 和相应文案。

**接口**　组合根按任务 4 的同一精确标签升级工程和本地包。非 UI 模块向页面提供不含密钥的目录、默认引用和配置操作。它负责为 `createChat`、`ask`、`retryLast`、`switchModel` 和 `testConnection` 准备对应参数，页面不读取已存 Key。

[iOS #6](https://github.com/CHEN010615/mk-app-ios/pull/6) 已合并，11 项指定用例及迁移对照见 PR。Debug、Release 厂商测试各 19/19，锁定提交的[完整回归](https://github.com/CHEN010615/mk-app-ios/actions/runs/49758205226/attempts/4) 98/98。[正式版真机](https://github.com/CHEN010615/mk-app-ios/pull/7)和[平台专项](https://github.com/CHEN010615/mk-app-ios/pull/8)另行记录，首次解锁前的 50302 尚未真机实测。

- [x] 新增 `Tests/ProviderStoreTests.swift`，并在 `KeychainSecretStoreTests.swift`、`SettingsUITests.swift`、`ConversationUITests.swift`、`FakeBoundaryPresentationTests.swift` 迁入旧服务的行为覆盖。
- [ ] 核对原计划要求的旧入口或旧行为失败记录。已有 Release 启动失败的复现，未见全部迁移用例在改造前的逐项结果。

```text
testCatalogAndOverrides   -> 预置顺序稳定，手填默认 8192/2048，覆盖值重开后仍在
testChangeDestination     -> 仅改名称保留引用，改地址或协议清空默认、旧 Key 不发出
testStaleRead             -> 取密钥期间删除或改址，问答和探测调用数均为 0
testSwitchDuringRead      -> 取 A 的 Key 时切到 B，不向任一方发送，草稿或原失败轮保留
testExpiredRead           -> 取 Key 期间取消或后台时间到期，读取完成后仍不发送
testUnavailableVsMissing  -> 首次解锁前 50302，未配置 40101，历史可读
testWriteRollback         -> 新关联持久化失败时旧关联有效，新 Key 不参与请求
testUnlinkBeforeDelete    -> 删除凭据失败有提示，重开不再绑定旧凭据
testImportOnce            -> 模拟写入前和提交后两次中断，历史保留、配置只导入一次
testImportSecrets         -> 旧键不自动复用，需重填的地址不能测试或提问
testRetryAfterRemoval     -> 40402，无网络，旧回答和草稿保留，显式重选后可继续
```

- [x] 按提案 §4 读入带版本的资源，保存用户改动和默认值。沿用 M3 已确认的 OpenAI、Anthropic、DeepSeek 顺序，按协议验收结果选择预置模型。Fake 场景单独匹配任务 1 的示例 ID，禁止用真实凭据填充夹具。接入 `fitsRag`，不在 Swift 复制预算公式。Keychain 调用离开主线程。配置和密钥各自隔离 Fake、UI 测试和真实版。
- [x] 按提案 §5 在旧 Fake 首次打开成功后、加载设置前消费交接文件。导入失败显示可恢复的错误，保留来源。保留旧 ID，不把示例凭据或旧联网确认带入真实版。
- [x] 切换启动、设置、默认选择、确认提示、发送、重新生成和历史恢复的全部调用。用 App 本地通知刷新设置与模型选择器。用户取消授权时既不取 Key 也不发送。取 Key 期间切换本对话模型、取消、配置过期或后台时间用尽，丢弃迟到结果。仅更改全局默认值时继续执行。
- [x] 重跑下方检查，要求 0 警告、测试通过。真实 target 按 C1 验证。提交依赖更新、配置实现及测试，附模拟器结果和 Keychain 真机检查记录。

```sh
scripts/check-page-boundary.py
xcodebuild -project MineKnowledge.xcodeproj -scheme 'MineKnowledge Fake' \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.0' \
  -derivedDataPath "$TMPDIR/mk-ios-derived" -onlyUsePackageVersionsFromResolvedFile \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= test
```

## 任务 6　Android 更新骨架

**文件**　按 [B2](tasks/B2-android-skeleton.md) 的 `gradle/libs.versions.toml`、`app/build.gradle.kts`、Application 组合根、启动测试及 `docs/android-adapters.md` 执行。若工程尚未建立，由 B2 在首次建仓时采用本契约，未执行前登记为未验证。

- [ ] 先在启动测试断言 `coreVersion() == "0.3.0"`，用三参数 `openCore` 打开 Fake，验证无密钥时可列文档。旧依赖应因签名或版本不符失败。
- [ ] 精确依赖 `com.mineknowledge:core-fake:0.3.0`，移除注入 Core 的密钥占位实现。在适配说明写明目录字段、Keystore、备份排除、换址解绑及 50302。Kotlin 请求样例使用独立 Key 参数，第一版不增加业务页面。
- [ ] 执行 `./gradlew assembleFakeDebug lintFakeDebug testFakeDebugUnitTest` 和 API 34 模拟器上的 `./gradlew connectedFakeDebugAndroidTest`，确认启动和版本断言通过后提交。

## 任务 7　端到端验收与回退

**本轮范围**　[整合仓 #4](https://github.com/CHEN010615/MineKnowledge/pull/4) 在模拟器使用正式 `MKCore`、App 适配器和 B4。真实 App 界面覆盖两项冒烟，其余业务流程使用独立入口。离线重开通过停用模拟厂商验证。升级使用[持久化 Fake](../../e2e/upgrade/README.md)，不涵盖旧开发版 SQLite 自动迁移。任务 6 仍待执行，Android 尚未入锁。

- [x] 在 B4 模拟服务上分别跑 OpenAI 和 Anthropic。新建选 A，改默认到 B，继续提问仍发 A。让 A 下一轮返回 429 并保留失败轮。将 A 改址，确认未重新输入 Key 时测试新址没有请求，旧对话重试被拦截且失败轮仍在。明确选择 B 后重新生成，只有 B 收到这次请求。另测未授权、删除、离线重开和取消。
- [x] 运行升级、全新安装和失败恢复三组测试。核对文档、对话 ID、轮次、引用、默认选择、密钥隔离和确认状态。确认测试连接请求不含用户问题、历史或检索片段。
- [x] 核对本轮 iOS、Core 和整合仓验收提交对应的 `push` CI。iOS 快速检查只含两项 UI 冒烟测试，重要合并或发布前在实际候选提交上运行 `ios-ui-full` 并确认成功。提交改变必须重跑，排队、跳过、取消和旧提交不算通过。
- [x] [完整验收](https://github.com/CHEN010615/MineKnowledge/actions/runs/49806158651)通过。流水线生成的 [`versions.lock`](../../versions.lock) 已记录 Core `v0.3.0`（`390c3ff`）和 iOS `0.1.0`（`4cecd14`）。后续更新按[版本锁流程](../../e2e/README.md#流水线和版本锁)执行，禁止手改。

**回退规则（本轮未触发）**　如任一阶段失败，停止推广该版本，未升级的 App 继续锁定原标签。已写入新格式的设备保留现有数据，修复后用更高版本前向升级。禁止用旧 Core 强开新库、清库、删除 Key 或覆盖已发制品。

## iOS 本地真机记录（2026-12-15）

本次仅覆盖一轮 DeepSeek 问答。使用 `mk-core` 基于 `d1e5ef3` 的本地修改和 `mk-app-ios` 基于 `c6dd18e` 的本地修改。两个提交号均为开发基线。正式依赖和 `versions.lock` 未变更。

1. 在 iOS 仓运行 `scripts/prepare-local-core.py real <mk-core 工作树路径>`，生成 `.local/real/MineKnowledge.xcodeproj`。工程和 AppModules 都使用本地 `MKCore`。启动入口 `App/MineKnowledgeApp.swift` 传入 `fake = nil` 并选择真实版配置。真实版与 Fake 分开安装，数据目录和钥匙串服务各自独立。
2. 核对真机链接使用的静态库和本地 `dist/MKCore.xcframework/ios-arm64/libMKCore.a`。该切片与真实版压缩包中的文件一致，SHA-256 为 `a5cbb89eec0e89b0114a8ab4334ae5385246506449335088b8e111d22c049956`。两版 `coreVersion()` 都是 0.3.0，仅看版本号无法区分。
3. iPhone 14 Pro、iOS 27.0。用户在真实版内保存 DeepSeek Key。临时联调入口驱动 App 的业务流程。导入一页合成 PDF 耗时 22 毫秒，资料库只有这个文档。取消样例触发的向量模型下载，关键词检索命中一条。问题中不含答案。
4. 首次未确认联网时收到 40302。确认后由 App 的 `ProviderStore` 从真实版钥匙串取密钥，通过真实 Core 向 `deepseek-chat` 发出一次问答。共 5 段增量，首段耗时 619 毫秒，623 毫秒完成，终态 20000。回答 `751879038 [1]` 与原文数字一致，PDFKit 核对第 1 页的引用高亮覆盖了原文。终止进程并重开后只有一轮，答案摘要和引用一致。
5. 移除临时入口，重新安装并启动正常真实版。保留 Fake 和原有数据。去敏记录在 iOS 工作树的 `.local/DeepSeek-联调-F38242/`，包括 `验收.md`、`ask-1.json`、`history.json`、`evidence.json`、`conversation.png` 和 `reference.png`。

样例模型下载取消时下载量为零，状态 49900，依赖的向量化任务为 50201。本次未覆盖语义检索、全程手动点击、其他厂商、Android 和远端 CI。后续正式包的接入与验收结果见任务 5、7。

## Core 初次实施交接（2026-12-15）

- **任务 0**　已记录决议并同步冻结接口、架构、范围、状态表和各端任务说明。
- **任务 1**　已改造 0.3.0 的 UniFFI、Fake 和 v2 → v3 升级流程。使用 0.2 生成合成旧快照，使用 `scripts/generate-bindings.sh` 生成 Swift、Kotlin 与 C 绑定。宿主编译只用于生成产物。
- **任务 2**　已修改两套契约执行器和用例。共享配置取自 `mk-core/crates/api/fixtures/chat.json`。旧模拟目录见[交接样本](fixtures/providers-fake-v2.json)，用于 App 对照旧 ID 及覆盖值。该样本不随 Core 打包。
- **任务 3**　M3 改为每次调用传 `TurnModel` 与 `Endpoint`。新建 SQLite v8，旧开发库报 50003，保留原件。若发现真实用户使用 v7，须先补迁移。
- **后续进展**　初次实现时按用户要求暂停验证。之后已完成本地真实版装配和 iOS 接入，真机结果见上节。下表记录各项行为对应的测试归属。

| 0.2 的行为或用例 | Core 0.3.0 | App 任务 5 |
| --- | --- | --- |
| 预置顺序、上下文覆盖、自定义项和默认值 | v2 只导出原值，保留历史引用 | `testCatalogAndOverrides`、`testImportOnce`、`testRetryAfterRemoval` |
| 未选模型 40402、安全存储暂不可用 50302 | Fake 错误场景按剩余 39 个码逐项断言，空 Key 仍为 40101 | `testRetryAfterRemoval`、`testUnavailableVsMissing` |
| 设置、删除、孤立键、写失败和换址 | 旧 Key 不导出，不再启动扫描。探测只用本次传入的目标与 Key | `testImportSecrets`、`testWriteRollback`、`testUnlinkBeforeDelete`、`testChangeDestination` |
| 读取凭据期间切换、删除或后台到期 | 过期引用在登记前报 40000，挂起后拒绝新请求，已登记的轮次保持原配置 | `testSwitchDuringRead`、`testStaleRead`、`testExpiredRead` |

## 提案阶段的基线检查（修改前）

2026-12-15 对照 `mk-core/main` 的 `d1e5ef3` 更新本计划和配套提案。iOS 仍依赖 `v0.2.0-rc.2`。以下记录只适用于变更前的主线。

- `git diff --check` 通过。用 `node --input-type=module` 和 Marked 校验了 23 处相对链接、7 张表格、37 个任务复选框和目录 JSON 示例。两段命令均通过 `bash -n` 语法检查。
- 用 `python3` 对照冻结接口、Fake、主线 M3 和状态码表，14 个旧方法的签名和去向、14 个引用的状态码、任务 0–7 与预算示例均通过检查。
- 在 `d1e5ef3` 上运行 `cargo fmt --all --check`、`cargo clippy --workspace --exclude mk-pdf --exclude mk-embed --all-targets -- -D warnings` 和 `cargo test --workspace --exclude mk-pdf --exclude mk-embed`，均通过。232 项测试通过，含 `m3` 16 项和 `providers` 11 项，0 失败、0 忽略。
- `python3 scripts/check-deps.py`、`scripts/test-check-deps.sh`、`scripts/check-bindings-version.sh origin/main`、`scripts/test-check-bindings-version.sh` 和 `scripts/build-ios-fake.sh` 均通过。另用 `git diff --exit-code v0.2.0-rc.2..origin/main -- crates/api bindings` 确认公开接口与绑定无变化。
- 以上结果仅对应提案阶段的旧代码与草案，不能用作 0.3.0 的验收证据。

## Core 0.3.0 正式发布与 iOS 升级

- [Core PR #40](https://github.com/CHEN010615/mk-core/pull/40) 将 `3085ceb` 合入 `main`。合并提交 [`d1b646c`](https://github.com/CHEN010615/mk-core/commit/d1b646c25bf4686e515258565f036dab12dcf162) 与发布分支的文件完全相同。分支推送、PR、[主线推送](https://github.com/CHEN010615/mk-core/actions/runs/49572556336) 各 8 个工作流全部通过。
- 本地工作区通过 223 项，PDF 与向量化通过 20 项，真实 API 通过 7 项。Rust、Kotlin 各通过 Fake 38 个用例和真实版 16 个用例，22 个仅适用于 Fake。绑定再生成、版本、格式、Clippy、依赖图与脚本自测通过。两版 XCFramework 的真机与模拟器切片均通过链接体积检查。
- [GitHub Release v0.3.0](https://github.com/CHEN010615/mk-core/releases/tag/v0.3.0) 共 10 个公开附件。正式标签提交 [`390c3ffff72134cc184973d0b137b8a6145c0dfa`](https://github.com/CHEN010615/mk-core/commit/390c3ffff72134cc184973d0b137b8a6145c0dfa) 仅修改 `Package.swift` 中的两个二进制地址和校验和。独立工程关闭依赖缓存后，SwiftPM 按精确版本解析到同一提交，下载并解压两个产品。下表校验和已由公开 ZIP 实测，与标签和附件一致。

| iOS 产品 | 下载 | SHA-256 |
| --- | --- | --- |
| `MKCore` | [MKCore.xcframework.zip](https://github.com/CHEN010615/mk-core/releases/download/v0.3.0/MKCore.xcframework.zip) | `2437950d051e4fceef537b57e3d9e487858001af702774b4308dddc31efa5dba` |
| `MKCoreFake` | [MKCoreFake.xcframework.zip](https://github.com/CHEN010615/mk-core/releases/download/v0.3.0/MKCoreFake.xcframework.zip) | `128cd8b00f4c1b5111683516a531f3c6c2db3dc497a2cad544002814da8a4cdf` |

[发布流水线 49572613600](https://github.com/CHEN010615/mk-core/actions/runs/49572613600) 五项任务全部通过，包括 Android 14 模拟器从 GitHub Packages 拉取 `com.mineknowledge:core-fake:0.3.0` 并运行消费测试。本次未发布 Android 真实版。

### 2026-12-16 · iOS 正式依赖交接

- `mk-app-ios` 的「模型接入页面优化」工作区已更新主工程、`AppModules/Package.swift` 和两份 `Package.resolved`，精确锁定远端 `0.3.0` 与上述标签提交。Xcode 和 SwiftPM 在空目录检出的 Git 版本和四个原生库切片均与发布包一致。
- `MineKnowledge` 方案选择 `MKCore`，`MineKnowledge Fake` 和回归测试选择 `MKCoreFake`。两版均通过 iPhone 目标 Debug、Release 和模拟器 Debug，共六次构建，零警告。签名、符号、同目录切换、页面边界和依赖检查均通过。
- iPhone 17、iOS 27.0 模拟器通过 95 项 Fake 回归，含 51 项基础测试、2 项 Keychain 和 42 项 UI 测试。第二组首次在测试进程启动时退出，重新启动后 25 项全部通过。两份最终报告有 95 个不同的用例，零失败、零跳过。证据在 iOS 工作区 `.local/remote-core-0.3.0/`。
- 以上为正式发布当天的记录。当时 iOS 更改尚未提交，整合仓 `versions.lock` 未更新。正式包接入、真机验收与版本锁更新见本计划任务 5、7。
