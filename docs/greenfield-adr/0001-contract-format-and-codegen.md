# ADR-0001：契约格式与代码生成

- 日期：2026-11-24
- 状态：提议
- 关联：[模块划分与代码仓库方案](../2026-11-24-greenfield-module-and-repository-plan.md) §4、§5、§12

## 背景

契约（`contract`）是 UI 与 core 之间唯一的通信约定。方案对它有以下要求：

1. 能生成 Kotlin 和 Swift 两端的代码。
2. 能在 CI 里自动检测破坏性变更（方案 §5 第 2 项）。
3. 能单独成仓、独立治理，**不能从 core 的源码里导出**。否则契约的变更权实际上就在 core 团队手里。
4. 能表达流式事件、取消和类型化错误（方案 §4.1）。
5. 能提供 Fake 实现和契约测试套件，让 UI 和 core 各自独立验证。

## 候选方案

| 方案 | 双端生成 | 破坏性检测 | 与 core 语言解耦 | 主要问题 |
|---|---|---|---|---|
| A. Protobuf + 窄 FFI 消息桥 | ✅ swift-protobuf、Wire / protobuf-kotlin | ✅ `buf breaking` 成熟 | ✅ | 多一层序列化；服务层的类型化客户端需要自己生成或手写 |
| B. Kotlin 接口（KMP 模块） | iOS 经互操作导出 | ✅ binary-compatibility-validator | ❌ 绑死 core 必须是 KMP | Swift 端的流、挂起函数、取消体验依赖第三方工具 |
| C. UniFFI（Rust） | ✅ | 需自建 | ❌ 契约从 core 代码导出 | 契约无法独立成仓、独立治理 |
| D. JSON Schema + 手写客户端 | 需自建 | 弱 | ✅ | 类型弱，兼容性检查工具不成熟 |
| E. FlatBuffers / Thrift / Smithy | 部分 | 部分 | ✅ | 移动端生态和兼容性检查工具不如 Protobuf |

## 决定

采用 **方案 A：Protobuf（proto3）定义契约，core 对外只暴露一个窄的 FFI 消息桥**。

### 1. 契约内容

- `.proto` 文件定义所有用例的请求、事件、错误码和数据结构，按服务分文件（`library.proto`、`ask.proto`、`settings.proto`、`job.proto`、`error.proto`）。
- 每个方法标明调用模式：一次性返回（unary），或事件流（stream）。
- 错误码使用 enum；`sanitizedDetail` 只放脱敏信息。

### 2. FFI 消息桥

core 对两端只导出以下 C 函数，这组函数长期不变：

```c
// 发起调用；事件经 callback 逐个回传，最后一个事件带 terminal 标记
uint64_t mk_call(uint32_t method_id,
                 const uint8_t* request, size_t request_len,
                 mk_event_callback callback, void* context);
void     mk_cancel(uint64_t call_id);
int32_t  mk_init(const uint8_t* config, size_t config_len);   // 由组合根调用，注入平台适配器
void     mk_shutdown(void);
```

- `method_id` 由契约代码生成，不手写。
- iOS 直接调用 C 函数；Android 通过一层很薄的 JNI 封装（约 4 个函数）调用。
- 平台适配器（文件、密钥、后台任务）也走同一机制的反向通道：core 通过 `mk_init` 注入的回调表调用宿主。适配器的消息同样定义在 `.proto` 里。

### 3. 生成与产出

| 产出 | 工具 | 消费方 |
|---|---|---|
| Swift 消息类型 + 类型化客户端（`async` / `AsyncThrowingStream`，取消映射到 `mk_cancel`） | swift-protobuf + 自研 buf 插件 | app-ios |
| Kotlin 消息类型 + 类型化客户端（`suspend` / `Flow`，取消映射到 `mk_cancel`） | Wire + 自研 buf 插件 | app-android |
| core 侧的消息类型与分发骨架 | 按 core 语言选对应的生成器（见 ADR-0002） | core |
| `method_id` 表 | 自研 buf 插件 | 所有端 |

类型化客户端由插件从 `service` 定义生成，UI 代码看到的是普通的 Swift / Kotlin API，看不到字节和 `method_id`。

### 4. 破坏性变更检测

- CI 运行 `buf lint` 和 `buf breaking`（以上一个发布 tag 为基线），对应方案 §5 第 2 项。
- 破坏性变更必须提升契约大版本，并走方案 §7 规定的提案流程。
- 字段只增不删；废弃字段用 `reserved` 保留编号。

### 5. Fake 与契约测试

- **场景夹具**：契约仓库维护一组 textproto 夹具，每个场景是“请求 → 期望的事件序列”，覆盖正常、错误、取消、未知事件类型等情况。
- **Fake**：每端各有一个很小的 `FakeTransport`，按夹具回放事件。夹具只有一份，两端共用，两端的 Fake 行为一致。
- **契约测试**：core 仓库的测试读取同一批夹具，通过消息桥调用真实 core，校验事件序列满足夹具里的断言。

## 后果

好处：

- 契约与 core 的语言完全解耦，core 换语言或重写不影响 UI。
- 破坏性检测使用成熟工具，不需要自己维护 API 快照。
- FFI 面只有 4 个函数，跨语言边界几乎不随功能增长。
- 向前兼容（方案 §4.1“忽略未知字段和事件”）是 Protobuf 的默认行为。

代价：

- 每次调用多一次序列化。本应用跨边界的数据只有 token、引用、文档摘要等小对象，向量只在 core 进程内的原生内存里流转，开销可以忽略。
- 需要自研一个 buf 插件，生成类型化客户端和 `method_id` 表。这是一次性投入，约几百行。
- 调试时看到的是字节流，需要在开发构建中提供消息日志（脱敏后）的开关。

## 验证

- 原型阶段：用一个 unary 方法和一个 stream 方法跑通双端，测量单次调用开销和流式 token 的延迟。
- 判定标准：单次调用的额外开销 < 1 ms；取消从 UI 发出到 core 停止 < 50 ms。
