# ADR-0004：产物托管

- 日期：2026-11-24
- 状态：提议
- 关联：[模块划分与代码仓库方案](../2026-11-24-greenfield-module-and-repository-plan.md) §3、§7、§8、§11；[ADR-0001](0001-contract-format-and-codegen.md)；[ADR-0002](0002-core-language.md)；[ADR-0003](0003-engine-language-and-runtime.md)

## 背景

方案 §3、§7 规定：8 个仓库之间依赖版本化的二进制产物，不用 git submodule 拼源码。整合仓库（`MineKnowledge`）负责锁定版本。需要托管的产物：

| 产物 | 来源 | 消费方 |
|---|---|---|
| 叶子库的静态库 + C 头文件 + Fake 库（Android 各 ABI、iOS XCFramework） | `mk-pdf`、`mk-embed`、`mk-index` | core |
| core 的 AAR（含 `.so` 和 JNI 封装） | core | app-android |
| core 的 XCFramework | core | app-ios |
| 契约的 Kotlin 包（消息类型、类型化客户端、FakeTransport） | contract | app-android |
| 契约的 Swift 包（同上） | contract | app-ios |
| 契约的 `.proto` 与测试夹具 | contract | core |
| 调试符号（dSYM、未裁剪的 `.so`） | 叶子库、core | 崩溃符号化 |
| Embedding 模型文件（GGUF） | 模型发布方 | App 运行时下载 |

约束：

1. 个人或小团队项目，托管和维护成本要低。
2. 仓库是私有的，读取产物需要鉴权。CI 和本地开发都要能拿到。
3. 产物一旦发布不可覆盖，版本号和内容一一对应（带校验和）。
4. 仓库之间没有源码级依赖，只通过发布的产物互相依赖；本地联调时临时用源码覆盖是唯一例外（见“本地联调”）。
5. iOS 产物只能在 macOS 上构建。正式产物由 CI 构建和发布，不从开发机发布；iOS 版本由 CI 的 macOS 环境（GitHub 托管，或注册成自托管 runner 的那台 Mac）构建。Windows 开发机只负责 Android 版本和桌面测试。

## 决定

**用 GitHub 自带的设施：Maven 产物放 GitHub Packages，二进制包放 GitHub Releases。** 等鉴权成本或存储费用成为问题时，再迁移到对象存储（见“重新评估的条件”）。

| 产物 | 托管位置 | 消费方式 |
|---|---|---|
| core AAR | GitHub Packages（Maven） | Gradle 依赖坐标 `com.mineknowledge:core:<版本>` |
| 契约 Kotlin 包 | GitHub Packages（Maven） | Gradle 依赖坐标 `com.mineknowledge:contract:<版本>` |
| core XCFramework | core 仓库的 GitHub Release 附件（zip） | core 仓库根目录的 `Package.swift` 用 `binaryTarget(url:checksum:)` 引用，app-ios 按 git tag 依赖 |
| 契约 Swift 包 | contract 仓库本身就是 SPM 源码包 | app-ios 按 git tag 依赖 |
| 叶子库静态库 + 头文件 + Fake 库 | 各叶子库仓库的 GitHub Release 附件（按平台分 zip） | core 的构建脚本按 `versions.lock` 下载并校验 SHA-256 |
| `.proto` 与夹具 | contract 仓库的 git tag | core 构建时按 tag 拉取 |
| 调试符号 | 与对应产物同一个 Release 的附件 | 崩溃符号化脚本按版本下载 |
| Embedding 模型 | 模型发布方的原始地址，或项目自己的 Release 镜像 | App 下载后校验 SHA-256（ADR-0003） |

### 版本与不可变性

- 产物版本与仓库的 git tag 一致，遵循语义版本。
- 已发布的版本禁止覆盖：GitHub Packages 不允许同版本重新发布；Release 附件由发布流水线一次性上传，tag 受保护。
- 每个 zip 附件同时发布 SHA-256，`Package.swift` 和 core 的构建脚本都要校验。

### 鉴权

| 场景 | 方式 |
|---|---|
| CI | GitHub Actions 的 `GITHUB_TOKEN`，或者一个只读 `packages:read` + `contents:read` 的细粒度令牌 |
| 本地 Gradle | 令牌放在 `~/.gradle/gradle.properties`，不进仓库 |
| 本地 SPM | 令牌放在 `~/.netrc`（`machine github.com` 与 `api.github.com`），供 `binaryTarget` 下载私有 Release 附件 |
| 智能体 | 与本地相同，令牌由人提供，只读权限 |

令牌一律不进仓库、不进日志。

### 整合仓库的版本清单

整合仓库 `MineKnowledge` 的 `versions.lock` 记录一组经过端到端测试的版本组合：

```toml
[mk-contract]
version = "1.4.0"

[mk-pdf]
version = "0.3.1"
sha256 = { android = "…", ios = "…" }

[mk-embed]
version = "0.5.0"
sha256 = { android = "…", ios = "…" }

[mk-index]
version = "0.4.2"
sha256 = { android = "…", ios = "…" }

[mk-core]
version = "0.12.0"
contract = "1.4.0"
pdf = "0.3.1"
embed = "0.5.0"
index = "0.4.2"

[mk-app-android]
core = "0.12.0"

[mk-app-ios]
core = "0.12.0"
```

- 任何子仓库发版后，整合仓库的流水线生成候选清单，跑端到端测试，通过后才更新 `versions.lock`。
- 两个 App 可以锁定不同的 core 版本（方案 §7），但最多落后一个小版本（方案 §12）。

### 本地联调

方案 §11 的源码覆盖不经过托管：Gradle 用 `includeBuild` 指向本地的 core 和 contract 检出；SPM 用本地路径覆盖依赖；core 的构建脚本用环境变量指向本地的叶子库构建目录。联调结束后改回版本依赖。两台机器上的仓库互不可见，跨机器联调要先由 CI 发布一个预发布版本（带 `-rc` 后缀），不直接拷贝文件。

## 后果

好处：

- 不需要额外的服务和账号，和代码在同一个权限体系里。
- 有私有仓库的免费额度，个人项目基本够用。
- 产物、符号、源码 tag 一一对应，崩溃可以追溯到源码。

代价：

- GitHub Packages 的 Maven 即使是公开包也要求鉴权读取，每个开发环境都要配置令牌。
- SPM 读取私有 Release 附件依赖 `~/.netrc`，新环境首次配置容易出错，要在整合仓库提供一个检查脚本。
- 每次联调都要经过 CI 发布，反馈周期比本地构建长；macOS 构建分钟数按 10 倍计费，需要关注额度。
- 平台锁定在 GitHub，迁移时要改所有依赖地址。

## 重新评估的条件

出现以下任一情况时，评估迁移到对象存储（如 S3 或 R2）加 CDN，或自建 Maven 仓库：

- 存储或流量超出免费额度，费用高于对象存储方案。
- 鉴权问题频繁阻塞 CI 或新环境搭建。
- 需要对外公开分发 SDK。

## 验证

第一个叶子库（建议 `mk-pdf`）首次发布时完成：

1. 在一台干净的机器上（Mac 和 Windows 各验证一次），按文档配置令牌后，core 能下载该叶子库的产物（含 Fake 库）并通过构建，全程不超过 15 分钟。
2. 尝试重复发布同一版本，流水线报错拒绝。
3. 用某个已发布版本的崩溃日志，能通过 Release 中的调试符号符号化到源码行。
