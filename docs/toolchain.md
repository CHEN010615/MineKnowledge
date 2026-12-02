# 工具链基线

- 日期：2026-12-01
- 状态：Mac 一侧已验证；Android 构建所需的版本由 A6 的发布流水线验证（2026-12-02）；App 一侧的 AGP 兼容性、compileSdk 和原生库版本未定，见 §3
- 对应 architecture.md §9 第 1 步

各仓库只使用本文列出的版本。升级任何一项，先改本文，再改各仓库的锁定文件（`rust-toolchain.toml` 等），并在端到端测试通过后才更新 `versions.lock`。

## 1. 最低系统版本

| 平台 | 最低版本 | 备注 |
|---|---|---|
| iOS | 27.0 | `IPHONEOS_DEPLOYMENT_TARGET=27.0`；`BGContinuedProcessingTask`（iOS 26 起提供）可用，第一版不使用 |
| Android | 14（API 34） | `minSdk = 34`；32 位 ABI（armeabi-v7a）不再需要，只构建 `arm64-v8a` 和 `x86_64` |

## 2. 已确定的版本

| 项 | 版本 | 锁定位置 | 验证 |
|---|---|---|---|
| Rust | 1.100.1 | `mk-core/rust-toolchain.toml` | Mac 上构建并测试通过 |
| Rust 的 iOS 目标 | `aarch64-apple-ios`、`aarch64-apple-ios-sim` | `mk-core/scripts/build-ios-fake.sh` 里 `rustup target add` | 已构建 XCFramework |
| `x86_64-apple-ios` | 不构建 | — | 开发机是 Apple Silicon，模拟器用 `aarch64-apple-ios-sim` |
| UniFFI | 0.33.0 | `mk-core/Cargo.lock` | 生成 Swift 绑定并编译、链接通过 |
| tokio | 1.54.1 | `mk-core/Cargo.lock` | — |
| Xcode | 27.1（27A9275） | 本文 | 构建 XCFramework、编译 Swift 绑定 |
| Swift | 6.4 | 随 Xcode | — |
| macOS（开发机） | 27.0.1 | 本文 | — |
| Python | 3.9 以上 | 本文 | 仓库里的检查脚本只用标准库；`check-deps.py` 在 3.9.6 上通过 |
| Android NDK | r28c（28.2.13676358） | `mk-core/scripts/build-android-fake.sh` | A6 发布流水线构建 AAR，`v0.1.0-rc.1` 在模拟器上验收通过 |
| `cargo-ndk` | 4.1.2 | 同上（脚本检查版本号） | 同上 |
| Rust 的 Android 目标 | `aarch64-linux-android`、`x86_64-linux-android`，`--platform 34` | 同上 | 同上 |
| JDK | Temurin 17 | `mk-core` 的 `release.yml`、`contract.yml` | A5 的 JVM 契约测试；A6 的 AAR 构建 |
| Gradle | 8.14.3 | 同上 | 同上 |
| Android Gradle Plugin | 8.11.1 | `mk-core/android/build.gradle.kts` | A6 的 AAR 构建 |
| Kotlin | 2.2.20 | `mk-core` 的 Gradle 工程 | A5、A6 |

`Cargo.lock` 提交到仓库，库和产物都按它构建。

## 3. 未定的版本

下面这些由对应任务的负责方确认后补进来，没有验证过的数字不填。

| 项 | 要确认的 | 由谁确认 | 阻塞的任务 |
|---|---|---|---|
| App 工程的 JDK、Gradle、AGP、Kotlin | 沿用 §2 里 `mk-core` 的版本是否可行；不可行时提出要改哪一项 | `mk-app-android` 负责方（B2） | B2 |
| compileSdk / targetSdk | 不低于 34 | 同上 | B2 |
| llama.cpp | release tag | `embed` 负责方（B3b） | B3b |
| pdfium 预编译库 | 来源和版本 | `pdf` 负责方（B3a） | B3a |
| SQLite | `rusqlite` 的 `bundled` 版本，要带 FTS5 和 trigram 分词器 | `index` 负责方（B3c） | B3c |
| rustls-platform-verifier | 版本，以及 Android 上的初始化要求 | `llm` 负责方（B3d） | B3d、B3f |

确认之后，在本节把版本填进“已确定”的表，并写明验证方式；没有验证过的版本不写进去。

## 4. 访问令牌

`mk-core` 是公开仓库：SwiftPM 按 tag 下载 Release 附件不需要令牌，Mac 上不用配置 `~/.netrc`。GitHub Packages 的 Maven 包即使属于公开仓库，读取也要令牌（architecture.md §7.1）。令牌不进仓库、不进日志。

| 机器 | 文件 | 内容 | 用途 |
|---|---|---|---|
| 要构建 Android App 的机器（Windows、WSL2，或 Mac） | `~/.gradle/gradle.properties` | `gpr.user=<用户名>`、`gpr.key=<令牌>` | Gradle 从 GitHub Packages 下载 AAR |
| CI | 无 | 工作流的 `GITHUB_TOKEN`，权限里加 `packages: read` | 同上 |

- 本地令牌用**经典个人令牌**，只勾选 `read:packages`。细粒度令牌不支持 GitHub Packages；`gh auth token` 给出的令牌默认也没有这个权限。
- `gpr.user` 和 `gpr.key` 是这里定的属性名，`mk-app-android` 的 Gradle 配置读取它们。

用 `scripts/check-tokens.sh` 检查本机的配置：它只检查文件是否存在、需要的条目是否齐全，不打印令牌内容，也不联网验证令牌是否有效。

```bash
scripts/check-tokens.sh
```
