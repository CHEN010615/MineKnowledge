# ADR-0002：core 的实现语言

- 日期：2026-11-24
- 状态：提议
- 关联：[模块划分与代码仓库方案](../2026-11-24-greenfield-module-and-repository-plan.md) §3、§6；[ADR-0001](0001-contract-format-and-codegen.md)；[ADR-0003](0003-engine-language-and-runtime.md)

## 背景

core（`mk-core` 仓库）负责导入流程编排（调用 `mk-pdf` 提取文本、分块）、混合检索融合、RAG 组装、云端模型的流式调用、隐私判定、会话管理和元数据存储。PDF 解析、向量转换、索引存储分别由叶子库 `mk-pdf`、`mk-embed`、`mk-index` 负责，core 把它们当黑盒调用。core 要：

1. 在 Android 和 iOS 上**行为完全一致**。分块等规则带版本号，会影响已存数据，两端的实现不能有偏差。
2. 直接调用三个叶子库的 C ABI（ADR-0003），并把它们**静态链接**进自己的产物，两个 App 只看到 core 一个产物。
3. 对两端暴露 ADR-0001 定义的消息桥（4 个 C 函数）。
4. 支持取消一路传到底：网络流、并行检索、叶子库的推理和扫描。

ADR-0001 已经让契约与 core 的语言解耦，所以本 ADR 只比较 core 自身的实现成本和风险。

## 候选方案

| 维度 | Kotlin Multiplatform | Rust |
|---|---|---|
| 产物形态 | Android 上是 JVM 代码，iOS 上是 Kotlin/Native 框架，两种形态 | 两端都是同一份原生库 |
| 对接叶子库的 C ABI | Android 要写 JNI 胶水，iOS 用 cinterop，**两套胶水** | 直接链接，一套 FFI |
| 对接 ADR-0001 消息桥 | Android 侧是 JVM 代码，天然不经过 C 桥，**两端传输方式不同** | 两端走同一个 C 桥 |
| 两端行为一致性 | 公共代码一致，但平台源码集、两套运行时有偏差风险 | 同一份二进制逻辑 |
| 异步与取消 | 协程，结构化取消成熟 | tokio + `CancellationToken`，需要显式传递 |
| 网络流式请求 | Ktor（OkHttp / Darwin 引擎），自动使用系统网络栈 | reqwest + rustls + rustls-platform-verifier（使用系统信任库） |
| 调用 PDF 提取库 | 两端各接平台 API，或者再接一次 `mk-pdf` | 直接调用 `mk-pdf` 的 C ABI，两端同一实现 |
| 团队熟悉度 | 移动端开发者通常熟悉 Kotlin | 需要会 Rust |
| 包体积 | Kotlin/Native 运行时 + 协程 | tokio、reqwest、rusqlite 等，裁剪后可控 |

## 决定

core 采用 **Rust**。

主要理由：

1. **一份二进制，一套胶水。** 对叶子库只有一层 FFI，对两端只有一个消息桥。KMP 在对接叶子库和对接消息桥两处都要维护两套胶水。
2. **版本化规则只有一份实现。** 分块、Prompt 组装在两端是同一份机器码，不会因为平台源码集或运行时差异出现数据分叉。
3. **PDF 文本提取不在 core 里实现，由 `mk-pdf` 提供。** core 只调用它的 C ABI，两端的提取结果一致，分块版本才有意义；PDF 解析的技术栈（C++ 与 pdfium）也不进入 core 仓库。

具体约定：

| 方面 | 约定 |
|---|---|
| 异步运行时 | tokio，多线程运行时，线程数上限 4 |
| 取消 | 每个 `mk_call` 对应一个 `CancellationToken`。`mk_cancel` 触发它，并传给网络请求、并行检索和叶子库的取消接口 |
| 网络 | reqwest + rustls + rustls-platform-verifier。所有请求发出前先经过隐私判定 |
| 叶子库 | 通过 `bindgen` 从 `mk-pdf`、`mk-embed`、`mk-index` 发布的头文件生成绑定，静态链接预编译库。开发和测试时可以换成它们的 Fake 库 |
| 元数据存储 | SQLite（rusqlite），与 `mk-index` 的索引文件分开存放 |
| 消息类型 | prost 生成（与 ADR-0001 的 `.proto` 对应） |
| 平台能力 | 文件读取、密钥存取、后台任务只通过 `mk_init` 注入的适配器回调使用，core 不调用平台 SDK |
| 日志 | 结构化日志，带请求关联 ID；不记录 API Key、请求头、文档正文、用户问题和工具原始结果 |

## 后果

好处：

- core 对两端完全一致，问题只需要在一处修复。
- 跨语言边界只有两处（叶子库的 C ABI、对外的消息桥），都是窄接口。
- core 仓库只有 Rust 一种技术栈，Windows 的 WSL2 上就能开发和测试（叶子库用 Fake）。
- core 可以在桌面上用 `cargo test` 跑全部业务测试，不需要模拟器。

代价：

- 团队或负责的智能体需要掌握 Rust。
- 没有自动使用系统代理配置；如果以后需要，再通过平台适配器提供代理信息。
- 两端的崩溃栈要能符号化到 Rust 源码：产物要附带调试符号（见 ADR-0004）。
- 三个叶子库的静态库（含 pdfium）会增加每个 ABI 的包体积。
- iOS 版本的 core 只能在 macOS 上构建，由 CI 的 macOS 环境或那台 Mac 负责。

## 不选 KMP 的情况

出现以下情况时重新评估：

- 维护 core 的团队没有 Rust 能力，并且短期内无法补上。
- 原型阶段发现 rustls-platform-verifier 在某个平台上有无法绕开的问题。

## 验证

原型阶段完成以下检查：

1. 两端用同一份 core 导入同一批 PDF，分块结果逐字节一致。
2. 流式回答中途取消，网络连接在 50 ms 内关闭。
3. core 产物裁剪后，每个 ABI 不超过 15 MB（含三个叶子库）。
