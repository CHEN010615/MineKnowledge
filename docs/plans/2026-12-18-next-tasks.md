# 2026-12-18 各工作区下一步任务（0.3.1 发布与 TestFlight 准备）

**取代** [2026-12-16 计划](2026-12-16-next-tasks.md)的任务安排；各任务的历史、合并记录和细节沿用该文。

用户 2026-12-18 决定：① 排序改动单独发 0.3.1；② 写 TestFlight 发布任务说明，开发者账号正在审批，审批结束即可执行发布；③ Android 先不急。

## 0. 基线（2026-12-18 核对）

- [`versions.lock`](../../versions.lock) = mk-core **v0.3.0**（`390c3ff`）+ mk-app-ios **0.1.0**（`4cecd14`），由 M3 流水线生成，只随端到端验收更新，禁止手改。
- mk-core 主线 `cda3f15`，相对 v0.3.0 只多 [#41](https://github.com/CHEN010615/mk-core/pull/41) 排序调整，未发布。0.3.1 只包含它（及超时实测发现的修复，若有）。
- mk-app-ios 远端主线 `ecfd9eb`；本机检出仍停在旧的 `c6dd18e`（#5），上面还有未提交的交接文档改动（见 W2）。各任务从远端最新主线新建分支或 worktree，不以本机旧检出为基线。
- 调试中间产物（截图、录屏、日志、xcresult、运行时导出、临时脚本、构建缓存）不上远端的规则继续有效；交接只写脱敏的文字结论和必要命令，推送前检查暂存区和每个待推送的提交。

## 1. 任务总表

| 顺序 | 编号 | 任务 | 负责方 | 前置 |
|---|---|---|---|---|
| 1 | W1 | 移除完整 UI 工作流上传 `.xcresult` 的步骤 | mk-app-ios | 无 |
| 2 | W2 | 交接文档收尾 + 页面本地失败状态统一（两个 PR） | mk-app-ios | 无 |
| 3 | W3 | 正式版超时实测 4 项 | mk-core、MineKnowledge | 无 |
| 4 | W4 | Core 0.3.1 发布 | mk-core | W3 结论 |
| 5 | W5 | iOS 精确依赖升到 0.3.1 | mk-app-ios | W4 |
| 6 | W6 | 端到端验收并更新 `versions.lock` | MineKnowledge | W5、W7a、W7c 合并 |
| 7a | W7a | TestFlight 工程准备：Bundle ID 改名、图标、隐私清单、加密声明（§3） | mk-app-ios | W5 合并（同改 `project.pbxproj`） |
| 7b | W7b | TestFlight 签名、归档、上传与验收（§3） | mk-app-ios + 用户 | W6 完成 |
| 7c | W7c | e2e 校验改用新 Bundle ID（§2） | MineKnowledge | 与 W7a 同步合并 |
| 8 | W8 | M4 检索评测集（低优先级，可与 1–7 并行） | MineKnowledge | 语料经用户确认 |
| 9 | W9 | iCloud 导入与首次解锁前真机补验（旧 I3 a、b、d） | mk-app-ios + 用户 | W2 合并；用户配合手机操作 |

每项独立分支、独立 PR，执行者不自行合并，由用户验收后合并；交接按 [AGENTS.md](../../AGENTS.md) §2.4–§2.6。顺序：W1–W5 依次推进；W5 合并后做 W7a 和 W7c（互相配套，同步合并）；两者合并后做 W6；最后 W7b。W8、W9 不阻塞主线。

## 2. 任务说明

### W1 移除 `.xcresult` 上传（mk-app-ios，小）

- [ ] 删除 [.github/workflows/ios-ui-full.yml](https://github.com/CHEN010615/mk-app-ios/blob/ecfd9eb73785033decf3245cf2d005ae82125a89/.github/workflows/ios-ui-full.yml) 里 “Preserve test results and screenshots” 这一步（`actions/upload-artifact@v4`，上传含截图的 `.xcresult`）。工作流里没有下载引用，其余步骤不动，保留原测试和失败状态。整合仓已在 #4 移除对应上传，这里不动。
- [ ] 同步 iOS README 对工作流的说明。
- [ ] **删除已上传的历史附件**（用户 2026-12-18 已批准）。2026-12-18 核对 mk-app-ios 共 20 个未过期附件，名称均为 `ios-ui-<提交>`，即该步骤上传的 `.xcresult`。用有仓库权限的身份，先 `gh api repos/CHEN010615/mk-app-ios/actions/artifacts --paginate` 列出并核对名称前缀 `ios-ui-`，只删这一类，再逐个 `gh api -X DELETE repos/CHEN010615/mk-app-ios/actions/artifacts/<id>`，最后重新列出确认为 0。交接只写删除数量。只删附件，不删工作流运行记录和日志。
- [ ] 整合仓只读核对：当前 6 个附件是 `m3-versions`、`m3-tests`，不是 `.xcresult`；其中 `m3-tests` 的内容由编排者核对是否含截图或原始日志，执行者不动。
- [ ] 修订后的提交触发一次完整 UI 回归（在 W1 分支上手动 `workflow_dispatch`，或 PR 由草稿转为可评审），核对通过且运行页无调试附件。

完成标准：工作流不再产生上传产物；在下一次完整回归之前完成。

该工作流只由手动触发和 PR 的 `ready_for_review`（草稿转可评审）触发。W1 合并前，其他 mk-app-ios 分支不手动触发它，也不把草稿 PR 转为可评审；直接以非草稿创建的 PR 不会触发。

### W2 两个收尾 PR（mk-app-ios，小，无需连真机）

PR A `docs/handoff-2026-12`：

- [ ] 未提交改动在本机旧检出 `c6dd18e` 上（见 §0），先把它们带到基于远端 `ecfd9eb` 的新分支，再处理。
- [ ] 处理工作区未提交改动：对照主线核对 `B1-handoff.md`、`B1b-acceptance.md` 的修改，落实 `B1b-acceptance-review.md` 的删除；保留用户改动，排除 A9 临时稿。
- [ ] 不提交的过时文件：`2026-12-10-next-phase-plan.md`、`2026-12-13-ios-execution-plan.md`（已被后续计划取代，本地丢弃）、`B1b-core-embedding-cancellation.md`（A9 已在 rc.2 修复，测试已合入）。
- [ ] README 补测试分层说明和本机耗时。
- [ ] 交接只写脱敏文字结论和必要命令，不附截图。

PR B `refactor/local-status`：

- [ ] MKPages 剩余 4 处手写 `Status(...)` 收敛到构造函数：`ImportPage` 50001 可重试；`PDFReaderPage` 42200、42201 与 `StatusMessage` 50000 不可重试（按[状态码表](../status-codes.md)）。
- [ ] 保留已有 50001 测试，补齐其余配对；文案和按钮行为不变。

完成标准：两个 PR 的 CI 通过（现有 58 项 + 新增单元测试）。

### W3 正式版超时实测 4 项（mk-core、MineKnowledge，小）

按 [api-v0 §11.2](../api-v0.md#112-调用规则)，让正式版自行超时：

- [ ] 普通问答分别测**建连停滞**和**已连接后停读**，两项上限各 60 秒，检查终态 50400 且可重试。
- [ ] 连接探测分别测上述两种情况，两项上限各 15 秒，检查返回 50400 且可重试、`latency_ms` 为空。
- [ ] 分别记录开始建连或最后收包到超时的实际耗时。

用整合仓[回环模拟厂商](../../mock-vendor/README.md)在正式版上实测；core 侧需要补契约或一致性用例时一并补上。

模拟厂商现状：已有的 `slow` 动作（首段后停 65 秒）只覆盖**已连接后停读**。**建连停滞**目前没有对应动作，需要整合仓在 `mock-vendor/` 补一个（例如监听但不接受连接的端口，使 TCP 握手挂起），并补 `test_server.py` 用例和 README 动作表；不得用外部不可路由地址代替，结果随本机网络变化。注意：HTTP 下服务器已接受连接但不回响应头属于停读，不算建连停滞。

驱动方式：用 iOS 模拟器上的真实版 App（core 正式版产物），沿用 `e2e/` 现有真实版 UI 测试的搭法；不新增任何上传步骤。发现问题先报编排者，修复随 0.3.1 发布；修复涉及接口变更时按 AGENTS.md §2.2 走提案，不得顺带修改。

### W4 Core 0.3.1 发布（mk-core，小，用户已批准单独发布）

- [ ] 内容 = v0.3.0 + #41 排序调整 + W3 发现的修复（若有）。
- [ ] 版本：mk-api `0.3.0 → 0.3.1`，绑定 `Package.swift` 同步。运行 [`scripts/check-release-version.sh 0.3.1`](https://github.com/CHEN010615/mk-core/blob/cda3f1530306a165ddd0133c2173689bac4e5899/scripts/check-release-version.sh)，其核对 mk-api 版本、tag 不重复、bindings 无破坏性删除，三项都须通过。
- [ ] 工作流：ci、contract、domain、llm、ports（及受影响的 crate）全绿。
- [ ] PR 合入后，经用户确认，在 `main` 上手动触发 `release.yml`（`workflow_dispatch`，输入 `version=0.3.1`，不带 `v`）。它不由推送 tag 触发，执行者不要手动打 tag，tag `v0.3.1` 由 publish 任务创建。preflight、ios、android、publish、verify-android 五任务全绿；publish 写 SwiftPM 校验和并打 tag；AAR 发 GitHub Packages，由 verify-android 在 Android 14 模拟器消费验证。

完成标准：Release 发布为正式版（latest），附件 SHA-256 与 tag 提交一致，AAR 消费验证通过。

### W5 iOS 升级 0.3.1（mk-app-ios，小）

- [ ] `AppModules/Package.swift` 与 pbxproj 的 `exactVersion` 从 `0.3.0` 改为 `0.3.1`，同时更新两份 `Package.resolved`（`AppModules/` 与 `MineKnowledge.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/`）。
- [ ] 模拟器真实版与 Fake 冒烟通过，CI 全绿；PR 不自行合并。
- [ ] 只换依赖，不做功能改动。

### W6 端到端验收与 `versions.lock`（MineKnowledge，中）

- [ ] 更新 [e2e/README.md](../../e2e/README.md) 候选表：mk-core 换成 `v0.3.1` tag 提交，mk-app-ios 换成 W7a 合并后的主线提交（含 W5 的依赖升级和新 Bundle ID）。
- [ ] 触发 `ios-ui-full` 完整验收通过后，用授权用户身份运行 `bash e2e/apply-lock.sh "$RUN_ID"`，核对 `git diff --cached -- versions.lock` 后提交（脚本自动核对整合仓推送 CI、完整验收、iOS 固定提交的推送 CI 及其独立 `ios-ui-full`，四项均成功才下载补丁）。

完成标准：`versions.lock` 中 mk-core = 0.3.1（新 tag 提交）、mk-app-ios = W7a 合并后的提交。

### W7c e2e 校验改用新 Bundle ID（MineKnowledge，小）

iOS 的 Bundle ID 改为 `com.chenjy.mineknowledge`（见 W7a 第 0 项）。整合仓里依赖旧 ID 的是 [`e2e/run.py:104`](../../e2e/run.py)：校验 `CFBundleIdentifier == "com.mineknowledge.ios"`。

- [ ] 改为 `com.chenjy.mineknowledge`；全仓库 grep `com.mineknowledge.ios`，凡是 iOS App 或其 Fake 的 ID 一并更新。`com.mineknowledge.m3`（驱动程序）和 Maven 的 `com.mineknowledge:core` 与 iOS Bundle ID 无关，不要改。
- [ ] 与 W7a 同步合并：e2e 针对固定的 iOS 提交运行，W7a 合并前改动会让校验失败，所以不单独验证，由 W6 的端到端验收一并验证。

完成标准：W6 的 `ios-ui-full` 和端到端验收通过。

### W8 M4 检索评测集（MineKnowledge，中，低优先级）

- [ ] 按 [v1-scope §6.5](../v1-scope.md#65-mineknowledge整合仓库) 和 B4 在 `eval/` 写明格式，整理至少 50 条中英文问题及预期命中片段。
- [ ] F2D665 的 88 道合成题可作候选，纳入前须获用户确认；只提交整理后的问题和预期片段，禁止提交原始导出。逐题对照正式版与只改排序的版本，按[架构 §11](../architecture.md#11-验证标准)分别记录向量、混合检索 Recall@10，检查中文混合检索召回率不低于纯向量。

### W9 iCloud 导入与首次解锁前真机补验（mk-app-ios + 用户，小）

用户 2026-12-18 确认 iCloud 配额已充足。沿用[旧 I3 遗留事项](2026-12-16-next-tasks.md)，在真机上做，只交付脱敏文字。需要用户在手机上操作，开始前先约定时间。

- [ ] **a、b 云端部分。** 重新隔离安装临时应用。把合成样本放进 iCloud 云盘，确认已同步且手机上仍有未下载的文件，由用户在选择器里手选。分别核对在线导入 20000、离线 50303、含占位 PDF 的子目录和非 PDF 过滤。若选择器先下载或拦截，单列结果。样本只用合成文件，不放真实资料。
- [ ] **d 首次解锁前。** 用户配合重启设备，在首次解锁前验证 50302；已测的合成凭据跨进程保存和服务隔离，故障注入不能替代真机结果。
- [ ] 收尾：临时应用和专用凭据清理，不删除用户现有安装（旧 ID `com.mineknowledge.ios*` 的安装是否删除由用户决定）；iCloud 里的合成样本由用户确认后删除。交接只写状态码和结论，截图、录屏、日志只留本地。

完成标准：a、b、d 各有真机结论（通过，或不通过并附状态码）。发现问题先报编排者，不顺手修。

## 3. W7 TestFlight 发布任务说明（mk-app-ios + 用户，分 W7a、W7b）

工程现状（2026-12-18 按远端 `ecfd9eb` 核对）：真实 target 的 Bundle ID 仍是 `com.mineknowledge.ios`，Fake 是 `com.mineknowledge.ios.fake`（不上传），测试 target 为 `.fake.uitests`、`.fake.foundationtests`、`.fake.keychaintests`，共 10 处在 `project.pbxproj`；该 ID 已被用户原个人团队占用，付费团队无法注册，W7a 第 0 项改为新 ID；仅 iPhone（`TARGETED_DEVICE_FAMILY = 1`），最低 iOS 27.0；`MARKETING_VERSION` 0.1.0、`CURRENT_PROJECT_VERSION` 1；真实 target 已有显示名和启动屏配置（`INFOPLIST_KEY_UILaunchScreen_Generation`）；`Signing.xcconfig` 引用 `Signing.local.xcconfig`（`.gitignore` 已忽略 `*.local.xcconfig`、`*.p8`、`*.mobileprovision`、`/.secrets/`）。缺：**没有** AppIcon（唯一的资源目录是 MKPages 的厂商图标），**没有** `PrivacyInfo.xcprivacy`，没有 entitlements 文件。core 联网用 Rust `reqwest` + `rustls`（证书校验走 `rustls-platform-verifier`），不是系统的 URLSession 加密。

用户负责：开发者账号、证书、App Store Connect 的应用条目与内测组、图标素材、加密问卷的最终回答（agent 无权限或不应代为决定的部分）。agent 负责其余准备，并在权限允许时执行。

### W7a 工程准备（不需要开发者账号，W5 合并后开始）

分支 `chore/testflight-prep`，一个 PR：

- [ ] 0. **Bundle ID 改名**（用户 2026-12-20 确定，已在账号侧注册成功）。真实 target 改为 `com.chenjy.mineknowledge`，Fake 为 `com.chenjy.mineknowledge.fake`，测试 target 随 Fake 改为 `com.chenjy.mineknowledge.fake.uitests`、`.fake.foundationtests`、`.fake.keychaintests`（`project.pbxproj` 共 10 处），同步 README 的对照表。**不要改**钥匙串服务名 `com.mineknowledge.ios.providers`（`ProviderConfiguration.swift`）和测试里的 `com.mineknowledge.ios.core.tests.*`：它们是字符串标识，不要求等于 Bundle ID，改了会让已装开发版里保存的 Key 找不到。改完全文 grep `com.mineknowledge`，剩余的每一处在交接里说明保留理由。整合仓的配套改动见 W7c，两边同步合并。
- [ ] 1. **图标（亮色、深色两套）**。用户 2026-12-19 指定素材在本机 mk-app-ios 旧检出根目录（未跟踪文件，文件名与用途**看起来相反**，以此表为准）：

  | 系统外观 | 素材 | 画面 | sha256 前 16 位 |
  |---|---|---|---|
  | 亮色模式（AppIcon 默认槽） | `mk-app-ios/dark_icon.png` | 黑底白线 | `ef185dbba0c55d65` |
  | 深色模式（dark 外观槽） | `mk-app-ios/light_icon.png` | 白底黑线 | `093b74ca43042305` |

  两张均为 1024×1024、RGB 无 alpha、底色铺满画布（2026-12-19 复核），满足商店图标要求。新建真实 target 的 Assets 目录与 AppIcon.appiconset，`Contents.json` 用单尺寸 1024 的 `ios` 通用图标：默认槽放 `dark_icon.png`，`appearances` 为 `luminosity = dark` 的槽放 `light_icon.png`。复制进去（不要引用原路径），重命名为不易混淆的名字（如 `AppIcon-light-mode.png`、`AppIcon-dark-mode.png`），原样使用，不要重新编码或加圆角，复制后核对哈希与上表一致。两个源文件留在旧检出根目录，不要把它们提交到仓库根目录；新分支基于远端主线创建，需要从旧检出路径复制。Fake 是否也用图标不在范围内。模拟器与真机上切换亮色、深色外观，分别核对主屏图标；App Store Connect 商店图标用默认槽（亮色）那张。
- [ ] 2. **隐私清单**。新建 `PrivacyInfo.xcprivacy` 并加入真实 target。MKCore 是静态链接进 App 的，required-reason API 要按最终可执行文件核对：Release 构建后用 `nm -u` 查 App 可执行文件，对照 Apple 的 required-reason 列表（如 `stat`/`fstat`/`getattrlist` 对应 FileTimestamp，`statfs` 对应 DiskSpace，`mach_absolute_time` 对应 SystemBootTime，`UserDefaults` 对应 UserDefaults），逐项写理由。追踪声明为否；数据收集声明与 App Store Connect 的 App Privacy 问卷一致：联网问答会把问题、对话历史和检索到的片段发送给用户所选厂商，文档与索引只存本机。问卷由用户填写，agent 在交接里给出建议答案。
- [ ] 3. **加密声明**。core 用自带的 rustls 做 TLS，问卷里“是否在系统加密之外使用标准加密算法”应如实回答“是”。agent 只在交接里写明这一事实和用到的 TLS 库；是否按豁免处理、是否在 Info.plist 写 `ITSAppUsesNonExemptEncryption`，由用户确认问卷结论后再落到工程里，不预先写死。
- [ ] 4. Fake 与 CI 不受影响：现有测试全绿，`check-page-boundary.py` 通过。

### W7b 签名、归档、上传与验收

前置：① 开发者账号已审批通过；② W5、W7a 已合并（真实版依赖 core 0.3.1，使用新 Bundle ID）；③ W6 已完成，上传与 `versions.lock` 一致的组合。

- [ ] 1. **签名**。用户已选择“登录账号”方式：Xcode 已登录付费开发者账号，真实 target 用自动签名，不使用 App Store Connect API 密钥。`Signing.local.xcconfig` 填 `DEVELOPMENT_TEAM`（只留本地，不入库）；Team ID 由用户派发 W7b 时直接提供，不写进仓库文档、交接和日志。`com.chenjy.mineknowledge` 已在账号里注册（用户已完成）。
- [ ] 2. **版本与构建号**。`MARKETING_VERSION` 0.1.0 不变；构建号每次上传 +1（当前 1），在归档命令里用 `CURRENT_PROJECT_VERSION=<n>` 覆盖，不为每次上传单独提交；交接写明对应的提交和构建号。
- [ ] 3. **归档与上传**。`xcodebuild archive` 真实 target（Release，不含 Fake）→ 用已登录账号的 `xcodebuild -exportArchive`（App Store 导出并上传）或 Transporter 上传，构建进入 TestFlight 内测组。archive、ipa、导出选项文件放仓库外（`.gitignore` 没有覆盖这些产物）。
- [ ] 4. **验收**。内部测试员真机安装启动，核对图标和启动画面，冒烟导入、检索、问答；交接报告只写脱敏文字（版本、构建号、处理状态、验收结果），截图、日志、archive 只留本地。推送前核对暂存区不含本地签名配置和任何上述产物。

完成标准：TestFlight 有可安装的内部测试构建，测试员安装运行通过。内部测试组不需要 Beta App Review；以后加外部测试员时，要另走审核并补测试信息，不在本任务范围。

范围外：不上传 Fake；不自动发布 App Store 公开版本（等审核结果和用户决定）；不新增自动上传步骤。

## 4. 决策与暂缓（2026-12-18 更新）

| 事项 | 状态 |
|---|---|
| 排序改动发 0.3.1 | 已决定：单独发布（W4） |
| TestFlight | 任务说明见 §3；W7a 现在可做，W7b 等开发者账号审批通过 |
| App 图标素材 | 已定：亮色 `mk-app-ios/dark_icon.png`（黑底），深色 `mk-app-ios/light_icon.png`（白底），文件名与外观相反属有意（W7a 第 1 项） |
| iOS Bundle ID | 已定：`com.chenjy.mineknowledge`（用户 2026-12-20，已在账号侧注册成功）；见 W7a 第 0 项、W7c |
| 加密出口合规问卷 | 待用户确认：core 自带 rustls，按豁免处理与否由用户决定（W7a 第 3 项） |
| 历史运行里已上传的 `.xcresult` 附件 | 用户已批准删除，并入 W1 |
| Android（C2 提案、A1 骨架、负责人与环境） | 暂缓，等用户再启动 |
| iCloud 导入与首次解锁前的真机补验 | iCloud 配额已充足，已列为 W9，开始前与用户约定时间 |
| F2D665 语料用于 M4 | W8 纳入素材前须用户确认 |
| 性能测量 | 继续暂缓，保留 `perf/kv-reset-experiment` 分支 |
