# 2026-12-18 各工作区下一步任务（0.3.1 发布与 TestFlight 准备）

**取代** [2026-12-16 计划](2026-12-16-next-tasks.md)的任务安排；各任务的历史、合并记录和细节沿用该文。

用户 2026-12-18 决定：① 排序改动单独发 0.3.1；② 写 TestFlight 发布任务说明，开发者账号正在审批，审批结束即可执行发布；③ Android 先不急。

## 0. 基线（2026-12-18 核对）

- [`versions.lock`](../../versions.lock) = mk-core **v0.3.0**（`390c3ff`）+ mk-app-ios **0.1.0**（`4cecd14`），由 M3 流水线生成，只随端到端验收更新，禁止手改。
- mk-core 主线 `cda3f15`，相对 v0.3.0 只多 [#41](https://github.com/CHEN010615/mk-core/pull/41) 排序调整，未发布。0.3.1 只包含它（及超时实测发现的修复，若有）。
- mk-app-ios 主线 `ecfd9eb`，工作区还有未提交的交接文档改动（见 W2）。
- 调试中间产物（截图、录屏、日志、xcresult、运行时导出、临时脚本、构建缓存）不上远端的规则继续有效；交接只写脱敏的文字结论和必要命令，推送前检查暂存区和每个待推送的提交。

## 1. 任务总表

| 顺序 | 编号 | 任务 | 负责方 | 前置 |
|---|---|---|---|---|
| 1 | W1 | 移除完整 UI 工作流上传 `.xcresult` 的步骤 | mk-app-ios | 无 |
| 2 | W2 | 交接文档收尾 + 页面本地失败状态统一（两个 PR） | mk-app-ios | 无 |
| 3 | W3 | 正式版超时实测 4 项 | mk-core、MineKnowledge | 无 |
| 4 | W4 | Core 0.3.1 发布 | mk-core | W3 结论 |
| 5 | W5 | iOS 精确依赖升到 0.3.1 | mk-app-ios | W4 |
| 6 | W6 | 端到端验收并更新 `versions.lock` | MineKnowledge | W5 |
| 7 | W7 | TestFlight 发布（§3 任务说明） | mk-app-ios + 用户 | W5 合并；账号审批通过 |
| 8 | W8 | M4 检索评测集（低优先级，可与 1–7 并行） | MineKnowledge | 语料经用户确认 |

每项独立分支、独立 PR，执行者不自行合并；交接按 [AGENTS.md](../../AGENTS.md) §2.4–§2.6。W1–W7 按顺序推进，W8 不阻塞主线。

## 2. 任务说明

### W1 移除 `.xcresult` 上传（mk-app-ios，小）

- [ ] 删除 [.github/workflows/ios-ui-full.yml](https://github.com/CHEN010615/mk-app-ios/blob/ecfd9eb73785033decf3245cf2d005ae82125a89/.github/workflows/ios-ui-full.yml) 里 `actions/upload-artifact@v4` 上传含截图的 `.xcresult` 的步骤及对它的下载引用。保留原测试和失败状态。整合仓已在 #4 移除对应上传，这里不动。
- [ ] 同步 iOS README 对工作流的说明。
- [ ] 修订后的提交触发一次完整 UI 回归，核对通过且运行页无调试附件。

完成标准：工作流不再产生上传产物；在下一次完整回归之前完成。旧工作流在修订前避免触发（可转草稿或手动触发）。

### W2 两个收尾 PR（mk-app-ios，小，无需连真机）

PR A `docs/handoff-2026-12`：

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

用整合仓[回环模拟厂商](../../mock-vendor/README.md)在正式版上实测；core 侧需要补契约或一致性用例时一并补上。发现问题先报编排者，修复随 0.3.1 发布；修复涉及接口变更时按 AGENTS.md §2.2 走提案，不得顺带修改。

### W4 Core 0.3.1 发布（mk-core，小，用户已批准单独发布）

- [ ] 内容 = v0.3.0 + #41 排序调整 + W3 发现的修复（若有）。
- [ ] 版本：mk-api `0.3.0 → 0.3.1`，绑定 `Package.swift` 同步。运行 [`scripts/check-release-version.sh 0.3.1`](https://github.com/CHEN010615/mk-core/blob/cda3f1530306a165ddd0133c2173689bac4e5899/scripts/check-release-version.sh)，其核对 mk-api 版本、tag 不重复、bindings 无破坏性删除，三项都须通过。
- [ ] 工作流：ci、contract、domain、llm、ports（及受影响的 crate）全绿。
- [ ] PR 合入后打 `v0.3.1` 触发 `release.yml`：preflight、ios、android、publish、verify-android 五任务全绿；publish 写 SwiftPM 校验和并打 tag；AAR 发 GitHub Packages，由 verify-android 在 Android 14 模拟器消费验证。

完成标准：Release 发布为正式版（latest），附件 SHA-256 与 tag 提交一致，AAR 消费验证通过。

### W5 iOS 升级 0.3.1（mk-app-ios，小）

- [ ] `AppModules/Package.swift` 与 pbxproj 的 `exactVersion` 从 `0.3.0` 改为 `0.3.1`。
- [ ] 模拟器真实版与 Fake 冒烟通过，CI 全绿；PR 不自行合并。
- [ ] 只换依赖，不做功能改动。

### W6 端到端验收与 `versions.lock`（MineKnowledge，中）

- [ ] 更新 [e2e/README.md](../../e2e/README.md) 候选表：mk-core 换成 `v0.3.1` tag 提交，mk-app-ios 换成 W5 合并提交。
- [ ] 触发 `ios-ui-full` 完整验收通过后，用授权用户身份运行 `bash e2e/apply-lock.sh "$RUN_ID"`，核对 `git diff --cached -- versions.lock` 后提交（脚本自动核对整合仓推送 CI、完整验收、iOS 固定提交的推送 CI 及其独立 `ios-ui-full`，四项均成功才下载补丁）。

完成标准：`versions.lock` 中 mk-core = 0.3.1（新 tag 提交）、mk-app-ios = W5 提交。

### W8 M4 检索评测集（MineKnowledge，中，低优先级）

- [ ] 按 [v1-scope §6.5](../v1-scope.md#65-mineknowledge整合仓库) 和 B4 在 `eval/` 写明格式，整理至少 50 条中英文问题及预期命中片段。
- [ ] F2D665 的 88 道合成题可作候选，纳入前须获用户确认；只提交整理后的问题和预期片段，禁止提交原始导出。逐题对照正式版与只改排序的版本，按[架构 §11](../architecture.md#11-验证标准)分别记录向量、混合检索 Recall@10，检查中文混合检索召回率不低于纯向量。

## 3. W7 TestFlight 发布任务说明（mk-app-ios + 用户）

前置：① 开发者账号审批通过（用户跟踪）；② W5 已合并（真实版依赖 core 0.3.1）；③ 建议 W6 完成后上传与锁一致的组合。

工程现状（2026-12-18 核对）：真实 target `com.mineknowledge.ios`，Fake `com.mineknowledge.ios.fake`（不上传）；`MARKETING_VERSION` 0.1.0、`CURRENT_PROJECT_VERSION` 1；`Signing.xcconfig` 引用 `Signing.local.xcconfig`（已被 .gitignore 忽略，凭据只留本地）；工程目前**没有** AppIcon 资源目录，真实 target **没有**启动屏配置（仅 Fake 有 `INFOPLIST_KEY_UILaunchScreen_Generation`），**没有** `PrivacyInfo.xcprivacy`，没有 entitlements 文件。

用户负责：开发者账号、证书、App Store Connect 的应用条目与内测组（agent 无权限的部分）。agent 负责其余全部准备，并在权限允许时执行。

- [ ] 1. **签名**。`Signing.local.xcconfig` 填 `DEVELOPMENT_TEAM`（只留本地，不入库）；真实 target 用自动签名；推送前核对暂存区不含本地配置文件。`com.mineknowledge.ios` 须先在账号里注册（用户）。
- [ ] 2. **图标与启动屏**。新建 Assets 目录与 AppIcon.appiconset（含 1024×1024 商店图标）；真实 target 补启动屏配置（与 Fake 一致用 `INFOPLIST_KEY_UILaunchScreen_Generation`）；模拟器与真机核对图标和启动画面。
- [ ] 3. **隐私**。新建 `PrivacyInfo.xcprivacy`，按工程实际 API（UserDefaults 等 required-reason API）声明及数据收集声明；App Store Connect 的 App Privacy 问卷说明联网问答会把问题、对话历史和检索到的片段发送给用户所选厂商，文档与索引只存本机。
- [ ] 4. **版本与构建号**。`MARKETING_VERSION` 0.1.0 不变；构建号每次上传 +1（当前 1）。
- [ ] 5. **加密合规**。默认 HTTPS，App Store Connect 选择标准豁免（或在 Info.plist 写 `ITSAppUsesNonExemptEncryption = false`）。
- [ ] 6. **归档与上传**。`xcodebuild archive` 真实 target（Release，不含 Fake）→ 导出 App Store → Transporter 上传，构建进入 TestFlight 内测组。
- [ ] 7. **验收**。内部测试员真机安装启动，冒烟导入、检索、问答；交接报告只写脱敏文字（版本、构建号、审核状态、验收结果），截图、日志、archive 只留本地。

完成标准：TestFlight 有可安装的内部测试构建，测试员安装运行通过。

范围外：不上传 Fake；不自动发布 App Store 公开版本（等审核结果和用户决定）；不新增自动上传步骤。

## 4. 决策与暂缓（2026-12-18 更新）

| 事项 | 状态 |
|---|---|
| 排序改动发 0.3.1 | 已决定：单独发布（W4） |
| TestFlight | 任务说明见 §3；等开发者账号审批通过，随时可执行 |
| Android（C2 提案、A1 骨架、负责人与环境） | 暂缓，等用户再启动 |
| iCloud 导入与首次解锁前的真机补验 | 等用户安排时间和 iCloud 配额（旧 I3 a、b、d） |
| F2D665 语料用于 M4 | W8 纳入素材前须用户确认 |
| 性能测量 | 继续暂缓，保留 `perf/kv-reset-experiment` 分支 |
