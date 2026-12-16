# B2 `mk-app-android`：Android 工程骨架（对着 Fake 版 core）

- 仓库：`mk-app-android`（新建，由用户在 GitHub 创建；建议和 `mk-app-ios` 一样先按用户的决定设置可见性，**无论公开还是私有，都不提交签名密钥库、密码和令牌**）
- 分支：`feat/b2-skeleton`
- 依赖的接口：core **0.2.0-rc.1**（数字状态码版本，Fake 版 AAR `com.mineknowledge:core-fake`）。`docs/api-v0.md` 重点 §1.4（流）、§1.6（`Status`）、§1.8（向前兼容）、§13（适配器，Android 列）、§14（Fake 版）；`docs/status-codes.md`；`docs/v1-scope.md` §6.4；`docs/architecture.md` §3.4、§5.5；`docs/toolchain.md` §2～§4
- 共同约定：MineKnowledge 的 `AGENTS.md`（全部规则都适用，特别是 §1 归属、§2 协作、§3 不写防御性代码、§3.7 状态码）
- **开工条件**：用户已创建 `mk-app-android` 仓库；本机或 CI 能读 GitHub Packages 的 Maven 包（见 §3）
- 后续使用方：以后的 Android App；第一版**不发布 Android App**，也没有 Android 真机，这个仓库只要求工程骨架编译通过、Fake flavor 能在模拟器上启动（architecture.md §3.4）

## 0. 目标

建好 Android 工程骨架，证明两件事：

1. `mk-core` 发布的 Android 产物（`core-fake` AAR）能被一个真实的 Gradle 工程依赖并调用；
2. Android 上每个平台适配器怎么实现、PDF 高亮怎么做，已经写成说明，以后开发 App 时不用重新研究。

**不写页面，不写业务逻辑**：所有业务规则都在 core 里（`AGENTS.md` §1），App 只做界面、平台适配器和显示 core 的结果；第一版 Android 只有骨架。

## 1. 开工前要确认的事

1. **工具链版本**：JDK、Gradle、AGP、Kotlin 沿用 `docs/toolchain.md` §2 里 `mk-core` 的版本（Temurin 17、Gradle 8.14.3、AGP 8.11.1、Kotlin 2.2.20）；`minSdk = 34`，`compileSdk`/`targetSdk` 不低于 34（`mk-core` 的参考消费工程用 35）。核对这套版本能否直接用于 App 工程；不能用时提出要改哪一项，由编排者确认后写进 `toolchain.md`。
2. **仓库可见性**：用户决定（目前 `mk-app-ios` 是公开的）。公开时 `AGENTS.md` 里要有和 `mk-app-ios` 同样的“不提交”清单（见 §2）。
3. **`real` flavor 先不建**：真实版 core（`com.mineknowledge:core`）还没有发布，一个依赖不存在的制品的 flavor 会让构建失败。**只建 `fake` flavor**，等 B3f 发布真实版后由编排者安排再加，现在不建空壳。

## 2. 第一件事：仓库的 `AGENTS.md` 和 `CLAUDE.md`

参照 `mk-app-ios` 的 `AGENTS.md` 和 `CLAUDE.md`（`../mk-app-ios/AGENTS.md`；`CLAUDE.md` 的内容就是一行 `@AGENTS.md`），写本仓库的版本，第一个提交就放进去。保持结构和要求一致，把 Swift 的内容换成 Kotlin 的：

- 归属：只改 `mk-app-android`；不写 core 的业务逻辑；不加第三方依赖（Android 官方库、`kotlinx` 官方库可以用，其他的要用户同意）；缺接口时写进 PR 描述的“接口问题”，不在 App 里绕过。
- **必须严格按 core 的对外接口开发**：接口以 `core-fake` AAR 里自动生成的 Kotlin 绑定（包 `uniffi.mkcore`）为编译期的依据，语义以 `docs/api-v0.md` 和 `docs/status-codes.md` 为准；只调用公开的类型和方法；不依赖 Fake 的实现细节；不直接读写 core 的 `data_dir`（唯一例外是接口返回的 PDF 路径）；不自己解析 PDF；状态是**状态码**（`Status` 记录）不是 Kotlin 的 `when` 可穷举的类型，按 `status.code` 判断；不认识的状态码按 `code / 100`、再按第一位大类回退；是否重试只看 `retryable`；文案只在 App 里（`strings.xml`），core 不传描述文字，App 也不显示、不记录异常的 `message`。
- 不写防御性代码（Kotlin 版）：不用 `runCatching {}` 吞失败、不用 `!!` 和 `?.let {}` 掩盖必有的值，要么 `requireNotNull`/`check`，要么在入口校验；错误只在边界处理一次；新增 `catch`、`runCatching`、`?:`、重试、兜底之前先回答“这是边界吗、有能复现的失败和测试吗、有文档约定吗”。
- 适配器的错误：`throw AdapterException.Failure(code)`，只用 api-v0 §13 列出的 6 个状态码（40400、40301、50303、50302、50001、50000），不带描述文字；core 的错误：捕获 `CoreException.Failure`，读 `status.code` 和 `status.retryable`。
- 命令和完成标准：构建 0 个警告、测试全部通过、不改测试去迁就代码、PR 描述写实际运行的命令和结果、没验证的写“未验证”。
- 协作：每个里程碑一个分支，不直接在 `main` 上开发；**不自己合并**，编排者验收后才合并；提交信息 `类型: 说明`；**提交作者用 GitHub noreply 邮箱**。
- 安全（尤其仓库公开时）：不提交 `*.jks`、`*.keystore`、`keystore.properties`、`local.properties`、`gradle.properties` 里的令牌、`.env`、`.DS_Store`、`build/`、`.gradle/`、`.idea/` 里的个人配置；`~/.gradle/gradle.properties` 里的 `gpr.user` 和 `gpr.key` 永远不进仓库、不进日志。

## 3. 依赖 core 的方式（已验证的做法）

`mk-core` 仓库的 `android/consumer/` 是一个参考消费工程（Gradle 构建 + 一个 Instrumentation 探针），照着它做：

```kotlin
// settings.gradle.kts
dependencyResolutionManagement {
    repositories {
        google(); mavenCentral()
        maven {
            url = uri("https://maven.pkg.github.com/chen010615/mk-core")
            credentials {
                username = providers.gradleProperty("gpr.user").orElse(providers.environmentVariable("GITHUB_ACTOR")).get()
                password = providers.gradleProperty("gpr.key").orElse(providers.environmentVariable("GITHUB_TOKEN")).get()
            }
            content { includeGroup("com.mineknowledge") }
        }
    }
}
// app/build.gradle.kts：flavor fake 依赖 "com.mineknowledge:core-fake:0.2.0-rc.1"，abiFilters 为 arm64-v8a 和 x86_64
```

- GitHub Packages 的 Maven 包即使属于公开仓库，读取也要令牌（architecture.md §7.1）：本机用**经典个人令牌**（只勾选 `read:packages`，细粒度令牌不支持）放进 `~/.gradle/gradle.properties` 的 `gpr.user`、`gpr.key`；CI 用工作流的 `GITHUB_TOKEN`，并在权限里加 `packages: read`。`scripts/check-tokens.sh`（在 MineKnowledge 仓库里）可以检查本机配置。令牌不进仓库、不进日志。
- AAR 的传递依赖（例如 JNA）由 AAR 的 POM 带入，不用自己再声明。
- Kotlin 绑定的包是 `uniffi.mkcore`（`coreVersion()`、`openCore(...)` 是 `suspend` 函数，`CoreConfig`、`DeviceProfile`、`FakeOptions` 等）。
- Fake 版 core 只带 `arm64-v8a` 和 `x86_64` 两个 ABI，所以工程的 `abiFilters` 只写这两个。

## 4. 要做的事

### 4.1 Gradle 工程

- 单模块 `app`（以后要拆再拆），`namespace` 和包名 `com.mineknowledge.android`，`minSdk = 34`，Java/Kotlin 17，`flavorDimensions` 一个，flavor `fake`（应用 ID 后缀 `.fake`）。
- 依赖版本集中管理（`gradle/libs.versions.toml`）；Gradle wrapper 提交进仓库（版本 8.14.3）。
- 资源和文字：界面文字、状态码文案放 `strings.xml`（中文），代码里不写死。

### 4.2 组合根

- 一个 `Application` 子类里创建适配器实例并调用 `openCore(...)`，持有 `Core`，是**唯一**调用 `openCore` 和创建适配器具体类型的地方（和 iOS 一样，页面以后只依赖 core 的接口类型）。
- `data_dir` 用 `Context.filesDir` 下的 `MineKnowledge` 目录，`cache_dir` 用 `cacheDir` 下的 `MineKnowledge`；**`data_dir` 排除在 Auto Backup 和设备迁移之外**（`dataExtractionRules`、`fullBackupContent`），原因见 api-v0 §13.3 的 `SecretStore` 一行：Keystore 的密钥不会随备份恢复，密文和 `data_dir` 都要排除。
- Fake 场景用 `default`，`persist = false`。
- 启动后调用一次 `jobs().enterForeground()`；Activity/进程前后台变化用 `ProcessLifecycleOwner` 通知 core（`enterBackground()`、`enterForeground()`；api-v0 §10.3）。本任务只要接线，不要求验证后台行为。

### 4.3 五个适配器的占位实现

实现 api-v0 §13.1 的接口（`FileSource`、`FolderSource`、`SourceResolver`、`SecretStore`、`BackgroundScheduler`），**占位的意思是：骨架能编译、Fake flavor 能启动，每一个没做完的地方都明确地失败，而不是假装成功**：

| 适配器 | 骨架里的做法 |
|---|---|
| `SecretStore` | 内存实现（`ConcurrentHashMap`，键名限制 `mk.` 开头，`list_keys` 只列这些），代码注释写明“占位：进程退出后丢失，正式实现见 `docs/android-adapters.md`”。不要假装持久化 |
| `BackgroundScheduler` | 空实现，直接返回（v1-scope §3.7 规定第一版就是空实现） |
| `SourceResolver` | `resolve_file`/`resolve_folder` 抛出 `AdapterException.Failure(40400)`，`release` 空实现（骨架里没有可恢复的来源，和 iOS 的启动适配器一致） |
| `FileSource`、`FolderSource` | 骨架里不会被创建（没有文件选择页面），只定义接口实现类的签名和 `TODO` 指向实现说明，不要写出看起来能用但没测过的代码 |

### 4.4 实现说明文档（本任务的主要交付之一）

在仓库里写两份文档，**以后开发 Android App 的人只读这两份就能动手**：

1. `docs/android-adapters.md`：每个适配器在 Android 上怎么实现，依据 api-v0 §13.3 的 Android 列，写到可以照着写代码的程度：
   - `FileSource`：`ACTION_OPEN_DOCUMENT` 返回的 content URI；第一次 `read` 时用 `ContentResolver.openInputStream` 打开，**只顺序读**（有的 provider 返回管道，不能定位）；`size()` 取 `OpenableColumns.SIZE`，可能为空；`finish()` 关闭流；每个来源恰好 `finish()` 一次（api-v0 §13.2）；系统异常到 6 个状态码的映射表（例如 `FileNotFoundException` → 40400，`SecurityException` → 40301，云端文件下载失败 → 50303，`IOException` → 50001）；
   - `FolderSource`：`ACTION_OPEN_DOCUMENT_TREE` 的树 URI，用 `DocumentsContract.buildChildDocumentsUriUsingTree` 递归查询，按扩展名或 MIME `application/pdf` 筛选；
   - 持久令牌：调用 `takePersistableUriPermission` 后返回 URI 字符串；`release` 时 `releasePersistableUriPermission`，避免占满系统对持久授权数量的上限；选文件夹时只持久化树 URI；失效时返回 40301；
   - `SecretStore`：Android Keystore 生成的 AES-GCM 密钥加密后存入 App 私有存储；密文文件和 `data_dir` 都在备份规则里排除；解密失败当作没有这个键；设备锁定时的行为（50302）；键名 `mk.` 前缀；
   - `BackgroundScheduler`：第一版空实现；以后用 WorkManager：`Worker.doWork` 里调用 `run_in_background`，`onStopped` 里调用 `stop_background_run`。
2. `docs/pdf-highlight.md`：PdfRenderer 高亮方案，依据 api-v0 §6.3：
   - 用 `PdfRenderer` 渲染页面；用 core 返回的页码和 `rects` 在页面上叠加高亮，**不用 Android 自己提取的文字去匹配**（不同提取器的字符位置对不上）；
   - 坐标系：`rects` 是 PDF 用户空间坐标（原点在页面左下角，单位 pt），要换算成渲染位图的像素坐标：考虑页面旋转（0/90/180/270）、裁剪框（`crop_box`，原点不一定是 0）和渲染缩放；`display_rects` 已经是按裁剪框和旋转换算后的归一化坐标（api-v0 §6.1），Android 可以直接乘以位图宽高；给出换算公式和一个旋转 90 度、裁剪框原点不为 0 的算例；
   - `PdfRenderer` 的限制：一次只能打开一页、需要在后台线程渲染、位图内存；
   - 验收方法：高亮范围内取到的文字（去掉空白）应等于片段原文。

### 4.5 状态码文案

- `strings.xml` 放状态码的中文文案，取 `docs/status-codes.md` 第 2 节的“App 文案（建议）”，集中映射，不认识的码按回退规则处理。骨架里只要有映射函数和测试，不需要页面。

### 4.6 CI

GitHub Actions（`ubuntu-24.04`，`permissions: contents: read` 和 `packages: read`，`GITHUB_TOKEN` 读取 Maven 包）：

- `./gradlew assembleFakeDebug lintFakeDebug testFakeDebugUnitTest` 通过；
- 在模拟器上跑一个 Instrumentation 测试：启动 Fake flavor，调用一次 `openCore`、一次 `documents().listDocuments(...)`，断言第一页有文档、`coreVersion()` 是 `0.2.0`；参照 `mk-core` 的 `android/verify-release.sh` 和已有的模拟器验收任务（`reactivecircus/android-emulator-runner` 或同类，API 34，x86_64 镜像）；
- 缓存 Gradle 依赖。

## 5. 范围

| 可改 | 不可改 |
|---|---|
| `mk-app-android` 仓库 | `mk-core`、`MineKnowledge` 和任何其他仓库；core 的任何代码。缺接口时写进 PR 描述的“接口问题”，由编排者在整合仓库提案 |

## 6. 容易踩的坑

- GitHub Packages 读取要令牌，本机配置和 CI 都要有，缺了会报 401。
- `abiFilters` 只有 `arm64-v8a` 和 `x86_64`；AAR 里的原生库已经按 16 KiB 页对齐，不要在 App 里再做处理。
- UniFFI 的 `suspend` 函数不可取消（api-v0 §1.2）：取消协程不会停止 core 里的工作，要停止只能显式调用 `stop()`、`cancel_job()` 或流对象的 `cancel()`；包装流时，终止只释放流对象，不调用 `cancel()`（api-v0 §1.4）。
- 适配器的回调可能在任意线程被 core 调用，实现要线程安全。
- `FileSource` 只能顺序读；不要假设能 `seek`。
- 状态记录不是 Kotlin 的 `sealed class`，按 `status.code` 判断，`else` 分支走回退文案。

## 7. 完成标准

| 检查 | 方法 |
|---|---|
| 构建 | `./gradlew assembleFakeDebug` 通过，0 个警告 |
| lint 和单元测试 | `lintFakeDebug`、`testFakeDebugUnitTest` 通过；单元测试覆盖：占位 `SecretStore` 的增删查和 `mk.` 前缀限制、状态码文案映射（`status-codes.md` 第 2 节每个码都有文案，不认识的码按回退规则得到通用文案） |
| 启动 | CI 的模拟器 Instrumentation 测试通过：`openCore`、`listDocuments` 各调用一次 |
| 文档 | `docs/android-adapters.md`、`docs/pdf-highlight.md` 齐全，覆盖 §4.4 的全部内容 |
| 规范 | `AGENTS.md`、`CLAUDE.md` 已提交；仓库里没有令牌、密钥库、`.DS_Store`、构建目录 |
| CI | GitHub Actions 在 PR 上通过 |
| 防御写法 | 按 `AGENTS.md` 的关键词自查（`runCatching`、`!!`、`?:`、`catch`、`message`），PR 描述列出保留的每一处和理由 |

## 8. 交接

PR 描述写：做了什么、实际运行的命令和结果（没运行的写“未验证”，例如没有 Android 真机就写明）、依赖的 core 版本（`0.2.0-rc.1`）、§1 的确认结果、接口问题（缺字段、行为不清楚的地方）。合并前由编排者验收。
