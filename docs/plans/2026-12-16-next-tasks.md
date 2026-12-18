# 2026-12-16 各工作区下一步任务

**2026-12-18 更新**　任务安排已由 [2026-12-18 计划](2026-12-18-next-tasks.md) 取代；本文保留各任务的历史、合并记录和细节。

**2026-12-17 更新**　C1、M1～M3、I1、I2 已合并。I3 已交付本轮真机记录，仍有交接、页面整理和真机补验。C2、A1、M4 尚未交付。任务编号沿用[原执行清单](https://github.com/CHEN010615/MineKnowledge/blob/06e82ec29c3a638654317ec6d8fa743accc6f586/docs/plans/2026-12-16-next-tasks.md)。

## 0. 下一步怎么排

| 顺序 | 负责方 | 下一步 | 完成条件 |
|---|---|---|---|
| 优先 | mk-app-ios | 处理完整 UI 工作流上传测试包的问题 | 在下一次完整回归前移除上传，保留原测试和失败信号 |
| 可并行 | MineKnowledge | 起草 C2 Android TLS 入口提案 | 提案交评审，不依赖 NDK 或 Android App 工程 |
| 可并行 | mk-core、MineKnowledge | 补测正式版连接和空闲超时 | 问答、探测共 4 项有实测记录，见 §1 |
| 可并行 | mk-app-ios | 整理 I3 遗留交接文档，统一页面本地失败状态 | 分两个 PR，见 §3。均无需再次连接手机 |
| 有条件再做 | mk-app-android、MineKnowledge、mk-app-ios | A1 Fake 骨架、M4 评测集、I3 真机补验 | 各自条件见 §4、§2、§3，互不阻塞 |

每项工作独立分支、独立 PR，执行者不自行合并。交接见 [AGENTS.md](../../AGENTS.md) §2.4–§2.6。iOS 两项任务都涉及 README，先更新工作流说明，再整理交接文档。

- [`versions.lock`](../../versions.lock) 由 M3 流水线生成，组合为 mk-core **v0.3.0**（`390c3ff`）与 mk-app-ios **0.1.0**（`4cecd14`）。Android 尚未入锁。只在端到端验收通过后由流水线更新，禁止手改。
- iOS 主线 `ecfd9eb` 相对锁定版本只增加两份真机报告。Core 主线 `cda3f15` 的排序调整尚未发版，M3 和 I2 的正式包结果不覆盖这次调整。
- [配置移交计划](2026-12-15-app-provider-config.md)的任务 1～3 和 5 仍有历史证据待核对，包括旧版失败记录及数据库、WAL、快照和事件的凭据检查记录。缺少原始证据的项目保持未勾选。
- 所有工作区禁止向远端推送调试中间产物。截图、录屏、调试日志、xcresult、运行时导出、临时脚本和构建缓存只保存在本地隔离目录，不得进入任何 Git 提交、PR 附件或评论，也不要手工上传或新增自动上传步骤。真机材料不得放进 CI 的上传路径。交接只写脱敏的文字结论和必要命令。推送前逐项检查暂存区和每个待推送的提交，避免先提交后删除、文件仍留在远端历史里。本条优先于旧计划中要求附图的条款。

## 1. mk-core

### C1 只合入排序（已合并，未发布）

[mk-core #41](https://github.com/CHEN010615/mk-core/pull/41) 合入 `cda3f15`。保留唯一编号同分优先和英文弱匹配重排，绑定未变。工作区 226 项、CPU 向量化与 PDF 21 项、Metal 10 项通过。长短查询隔离回归在 CPU、Metal 均通过。

主线 `llama_memory_clear` 保持 `true`。用户要求保留的 [KV 重置实验](https://github.com/CHEN010615/mk-core/tree/perf/kv-reset-experiment) 单独存档于 `perf/kv-reset-experiment`（`b5de6c2`），相对排序候选只改 `native.rs`，未合并。旧实验包同时包含两类改动，不能用其计时评价只改排序的版本。见[检索提案](../proposals/2026-12-16-search-ranking.md)和[实验记录](2026-12-16-search-ranking.md)。

### 配置移交任务 4 的剩余验收

已核对 `v0.3.0` 的默认参数和短超时测试。[M2](https://github.com/CHEN010615/MineKnowledge/pull/3) 用 350 毫秒验证错误映射，外部客户端等待 15 秒、60 秒验证了模拟服务能保持静默。M3 和 I2 主动取消慢回答，终态为 49900。按 [API §11.2](../api-v0.md#112-调用规则) 还须让正式版自行超时，分别记录开始建连或最后收包至超时的耗时。

- [ ] 普通问答分别测建连停滞和已连接后停读，两项上限各 60 秒，检查终态 50400 且可重试。
- [ ] 连接探测分别测上述两种情况，两项上限各 15 秒，检查返回状态 50400 且可重试、`latency_ms` 为空。

### C2 Android 真实版 AAR（待提案）

1. [ ] **现在可写提案。** 在整合仓 `docs/android-tls-init` 分支新增 `docs/proposals/<日期>-android-tls-init.md`。按 [B3f §3.1 第 6 条](tasks/B3f-api-root.md) 写明 Kotlin `external fun`、JNI 与 `mk_llm::initialize_android_tls` 的关系，App 在首次 HTTPS 前传入 `applicationContext`，未初始化返回 52600。保留 `open_core` 签名，说明对 B2 的影响。用户或编排者批准前不实现。
2. [ ] **获批后由 Core 实现。** 确认 NDK 构建环境或 CI 路径，在 `feat/android-real-aar` 构建 `com.mineknowledge:core`。核对 `arm64-v8a`、`x86_64` 的符号、动态依赖、16 KiB LOAD 对齐及每个裁剪后库的 20 MiB 上限。验收 `org.rustls:rustls-platform-verifier:0.2.0`、Manifest、资源、R8 和许可证。
3. [ ] **发布单独确认。** 用户确认后才触发 `release.yml` 发 RC。按 B3f §3.5、§4 从 Maven 解析并在模拟器验证消费，再交 A1 接入真实版。已有双 ABI 编译和 Android Fake 消费结果不能替代真实 AAR 验收。

## 2. MineKnowledge

| 任务 | 合并记录 | 已验证范围 |
|---|---|---|
| M1 文档 | [#2](https://github.com/CHEN010615/MineKnowledge/pull/2) · `f4ed0c2` | 同步配置交接、检索取舍、50302 映射和任务依赖 |
| M2 模拟厂商 | [#3](https://github.com/CHEN010615/MineKnowledge/pull/3) · `378f6b2` | [回环服务](../../mock-vendor/README.md) 自测 12 项，两种协议各 8 个传输场景，含 SSE、鉴权、限流、断流、取消、超时映射与拒绝重定向 |
| M3 端到端 | [#4](https://github.com/CHEN010615/MineKnowledge/pull/4) · `06e82ec` | 主线[快速检查](https://github.com/CHEN010615/MineKnowledge/actions/runs/49806158636)和[完整验收](https://github.com/CHEN010615/MineKnowledge/actions/runs/49806158651)通过，生成版本组合 |

[M3 验收说明](../../e2e/README.md)区分真实 App 的两项 UI 冒烟、独立入口的正式 Core 与 App 适配器联调，以及[持久化 Fake 升级](../../e2e/upgrade/README.md)。已覆盖导入、建库、检索、双协议问答、换址零出站、删除后历史、模型切换和重开。离线场景停用模拟厂商，未切断系统网络。旧开发版 SQLite 自动迁移未验证。

### M4 检索评测集（未开始，低优先级）

- [ ] 按 [v1-scope §6.5](../v1-scope.md#65-mineknowledge整合仓库) 和 [B4](2026-12-01-v1-remaining-work.md#b4-整合仓库测试设施m) 在 `eval/` 写明格式，整理至少 50 条中英文问题及预期命中片段。这是 B4 剩余的交付项。
- [ ] F2D665 的 88 道合成题可作候选，纳入前须获用户确认。只提交整理后的问题和预期片段，禁止提交原始导出。补充非模板语料，逐题对照正式版与只改排序的版本。按[架构 §11](../architecture.md#11-验证标准)分别记录每个模型的向量、混合检索 Recall@10，检查中文混合检索召回率不低于纯向量。

## 3. mk-app-ios

| 任务 | 合并记录 | 验收结论 |
|---|---|---|
| I1 App 接管配置 | [#6](https://github.com/CHEN010615/mk-app-ios/pull/6) · `4cecd14` | [完整 UI](https://github.com/CHEN010615/mk-app-ios/actions/runs/49758205226/attempts/4) 98/98，真实版和 Fake 分开链接。已修复厂商改址后旧引用复用和 Debug 地址阻塞 Release 启动的问题，补测迁移写入失败 |
| I2 正式版真机 | [#7](https://github.com/CHEN010615/mk-app-ios/pull/7) · `9229a7b` | [六步记录](https://github.com/CHEN010615/mk-app-ios/blob/9229a7b87561443b28f8ebf5f5bd08fae87f91a9/docs/handoff/C1-device-e2e.md)覆盖导入、Qwen3 与 e5、检索与 PDFKit 高亮、模拟问答、删除与重开。用户在 Release 页面亲测 DeepSeek，回答和引用定位正确 |
| I3 平台专项 | [#8](https://github.com/CHEN010615/mk-app-ios/pull/8) · `ecfd9eb` | [持久化 Fake 真机记录](https://github.com/CHEN010615/mk-app-ios/blob/ecfd9eb73785033decf3245cf2d005ae82125a89/docs/handoff/I3-device-validation.md)覆盖本地目录、进程中断恢复、凭据隔离、向量化暂停恢复、问答到期保留部分回答和 50401、备份排除属性 |

[#7 主线 CI](https://github.com/CHEN010615/mk-app-ios/actions/runs/49829673386/attempts/2) 和 [#8 主线 CI](https://github.com/CHEN010615/mk-app-ios/actions/runs/49830184684/attempts/2) 各通过 58/58，仅含两项 UI 冒烟。#7 本地全量首次 97/98，设置页输入后立即读值失败，原断言隔离复测 3/3。#8 全新模拟器完整回归 98/98。若再现，先核对读值时序，保留原断言。

### 下次完整 UI 回归前

- [ ] [iOS 完整工作流](https://github.com/CHEN010615/mk-app-ios/blob/ecfd9eb73785033decf3245cf2d005ae82125a89/.github/workflows/ios-ui-full.yml) 仍会自动上传含截图的 `.xcresult`。移除上传并同步 iOS README。保留原测试和失败状态，在修订后的提交核对运行结果及零调试附件。旧工作流可由草稿转待审或手动触发，修订前避免触发。整合仓 #4 已移除对应上传。

### I3 遗留事项（沿用 12 月 13 日 iOS 计划）

- [ ] **旧 I1 交接文档。** iOS 原工作区仍有未提交的改动。在新分支 `docs/handoff-2026-12` 对照主线核对 `B1-handoff.md`、`B1b-acceptance.md`、12 月 10 日和 13 日的计划，以及 `B1b-acceptance-review.md` 已暂存的删除和永久链接。保留用户改动，排除 A9 临时稿。README 已介绍测试分层，核对修订后的触发方式并补充本机耗时。
- [ ] **旧 I2 本地失败状态。** 在 `refactor/local-status` 统一 MKPages 剩余 4 处构造。`ImportPage` 的 50001 可重试，`PDFReaderPage` 的 42200、42201 和 `StatusMessage` 的 50000 不可重试。旧编辑器的两处 40000 已移除。保留已有 50001 测试，按[状态码表](../status-codes.md)补齐其余配对，文案和按钮行为不变。
- [ ] **旧 I3 a、b 云端部分。** 配额不足，按用户决定留待补验。确认合成样本同步且手机仍有未下载文件后，由用户手选，分别核对在线导入 20000、离线 50303、含占位 PDF 的子目录和非 PDF 过滤。若选择器先下载或拦截，单列结果。本地目录对照仅覆盖递归、过滤和名称转换。
- [ ] **旧 I3 d 首次解锁前。** 需用户另行配合设备重启，在首次解锁前验证 50302。已测合成凭据跨进程保存和服务隔离，故障注入不能替代真机结果。0.3.0 已移除 `SecretStore.list_keys`。
- [x] **旧 I4 测试方案。** 真实版 target 已存在，方案结论随 #7 交付。沿用 M3 和 I2 的分工，无需重复新建 target 或单独提方案。

本轮 I2、I3 临时应用和专用凭据已清理，原真实版与 Fake 安装保留。补验时重新隔离安装，继续只交付脱敏文字。

## 4. mk-app-android

### A1 任务 6 与 B2（待负责人和环境）

- [ ] 确认负责人、Android 开发环境和仓库可见性。按[配置移交计划任务 6](2026-12-15-app-provider-config.md)和 [B2](tasks/B2-android-skeleton.md) 建 Fake 骨架。**Fake 已发布，可独立于 C2 推进。**
- [ ] 精确依赖 `com.mineknowledge:core-fake:0.3.0`。断言 `coreVersion() == "0.3.0"`，用三参数 `openCore` 验证无密钥时可列文档。补齐适配说明，执行 `assembleFakeDebug`、`lintFakeDebug`、`testFakeDebugUnitTest` 及 API 34 模拟器 `connectedFakeDebugAndroidTest`。第一版不增加业务页面。
- [ ] C2 真实 AAR 发布并通过消费验证后，再加 `real` flavor 并接入 TLS 初始化。

## 5. 需要决策和暂缓的事项

| 事项 | 何时需要决定 |
|---|---|
| 排序改动单独发 `0.3.1`，还是随下一版发布 | Core 发版前。发布后由 App 更新精确依赖，再跑 M3 生成新锁 |
| Android 负责人、开发环境、仓库可见性 | A1 建仓前。C2 提案可以先写，获批后再实现，发 RC 另需确认 |
| F2D665 语料使用范围 | M4 纳入素材前。即使整合仓当前为私有，仍保留用户确认要求 |
| iCloud 配额和首次解锁前测试窗口 | 用户安排补验时。当前不操作云盘或手机 |

**性能继续暂缓。** 先完成功能，保留 KV 实验分支。查询 P50、iPhone 持续降速、Mac 短轮 P95、[架构 §11](../architecture.md#11-验证标准) 真机测量与 20 万分块测试均未在本轮验收。
