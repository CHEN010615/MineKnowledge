# 接口变更提案 · 联网问答的厂商配置由 App 管理

**2026-12-15 · 已批准**　用户确认第 6 节三项决策。接口冻结为 `0.3.0`，先实施 Core，验证与 App 升级另行安排。[冻结接口](../api-v0.md) · [实施计划](../plans/2026-12-15-app-provider-config.md)

**采用 `mk-core 0.3.0`。** 移除服务、适配器和枚举值，改变问答参数，按 [架构 §7.2](../architecture.md) 属于**大版本变更**。沿用 [0.2.0 的先例](2026-12-07-numeric-status-codes.md) 和 `scripts/check-release-version.sh` 对 1.0 前版本的规则，[直接发布正式版 `v0.3.0`](../plans/2026-12-15-app-provider-config.md#core-030-正式发布与-ios-升级)，不覆盖 `v0.2.0-rc.2`。

## 1. 谁决定用哪个模型

用户在 App 选择模型。新建对话时，App 把选择固定为 `ModelRef`。每次提问或重新生成时，App 根据这个引用取出当次配置和密钥。Core 核对对话选择，检索、裁剪历史并发送请求。**更新兼容现有协议的厂商、地址或模型目录只需更新 App。增加协议仍由 Core 处理。**

| 归属 | 保存和执行的内容 |
| --- | --- |
| App 非 UI 模块 | 内置目录、自定义厂商、手动模型、用户覆盖值、默认模型、密钥关联及配置变更通知。Key 只存系统安全存储 |
| Core | 会话当前的 `ModelRef`、每轮实际使用的 `ModelRef`、联网确认状态、问答及引用。执行输入校验、预算估算、测试连接、检索、出站判定、协议适配、流式解析和取消 |
| 维持原状 | 本地向量化模型目录、下载和切换，索引与 PDF，`ports::ChatClient`、`Endpoint`、`ChatRequest` 及两种传输协议 |

**主线现状**　`mk-core/main` 的 `d1e5ef3` 已通过 #38 合入 M3。真实问答和厂商管理已在 `domain` 中实现，`api` 仍只装配 Fake，对外绑定与 iOS 使用的 `v0.2.0-rc.2` 相同。两处都要移除厂商管理，B3f 装配真实版时直接采用新接口。

内置和自定义厂商共用模型、默认值和密钥管理。只移出内置名单会留下两套选择路径。统一移交后，App 要承担多平台配置规则一致性的成本，见第 4 节。

## 2. 对外签名

以下用 [api-v0 §1](../api-v0.md) 的伪代码，只列出变化及与选择有关的保留项。新接口中，提问、重新生成和测试连接都将 Key 作为**本次调用必填的独立参数**，避免进入可打印的 Swift 或 Kotlin 配置记录。传参仍会经过 UniFFI 的内存复制，禁止记录调用参数。

### 2.1 旧接口（0.2.0）

```text
async fn open_core(config: CoreConfig, secret_store: SecretStore,
                   background_scheduler: BackgroundScheduler, source_resolver: SourceResolver) -> Result<Core>
Core
  fn providers() -> ProviderService

ChatService
  async fn create_chat(library_id: LibraryId, model: Option<ModelRef>) -> Result<ChatSummary>
  async fn switch_model(id: ChatId, model: ModelRef) -> Result<ChatSummary>
  async fn ask(id: ChatId, question: String) -> Result<AnswerStream>
  async fn retry_last(id: ChatId) -> Result<AnswerStream>

record ConnectionTest {
  api_format: ApiFormat, base_url: String, api_key: Option<String>,
  provider_id: Option<ProviderId>, model_name: String
}
ProviderService
  async fn list_providers() -> Result<Vec<Provider>>
  async fn create_custom_provider(input: CustomProviderInput) -> Result<Provider>
  async fn update_custom_provider(id: ProviderId, input: CustomProviderInput) -> Result<Provider>
  async fn delete_custom_provider(id: ProviderId) -> Result<()>
  async fn set_api_key(id: ProviderId, key: String) -> Result<()>
  async fn clear_api_key(id: ProviderId) -> Result<()>
  async fn add_model(id: ProviderId, input: ChatModelInput) -> Result<ChatModel>
  async fn update_model(id: ProviderId, model_id: ChatModelId, input: ChatModelInput) -> Result<ChatModel>
  async fn remove_model(id: ProviderId, model_id: ChatModelId) -> Result<()>
  async fn test_connection(test: ConnectionTest) -> Result<ConnectionTestResult>
  async fn default_model() -> Result<Option<ModelRef>>
  async fn set_default_model(model: ModelRef) -> Result<()>
  async fn privacy_notice_acknowledged() -> Result<bool>
  async fn acknowledge_privacy_notice() -> Result<()>
```

原服务共 14 个方法。下表的 11 个操作改由 App 在本地完成，测试连接和两个联网确认方法移到 `ChatService`。

| 从 `ProviderService` 移除 | App 接手的行为 |
| --- | --- |
| `list_providers`、`create_custom_provider`、`update_custom_provider`、`delete_custom_provider` | 合并内置目录和用户配置、排序、编辑及删除 |
| `add_model`、`update_model`、`remove_model` | 模型编辑、预置项限制和手填默认值 |
| `set_api_key`、`clear_api_key` | 密钥写入、解除关联、删除与清理 |
| `default_model`、`set_default_model` | 新建对话时解析默认值，删除选中项时清空 |

### 2.2 建议接口（0.3.0）

```text
async fn open_core(config: CoreConfig, background_scheduler: BackgroundScheduler,
                   source_resolver: SourceResolver) -> Result<Core>

enum ApiFormat { OpenAi, Anthropic }
record ModelRef { provider_id: ProviderId, model_id: ChatModelId }
record ChatTarget { base_url: String, api_format: ApiFormat, model_name: String }
record ChatConfig {
  model_ref: ModelRef,
  target: ChatTarget,
  context_window: i32,
  max_output: i32
}
record ConnectionTestResult { status: Status, latency_ms: Option<i32> }

ChatService
  async fn create_chat(library_id: LibraryId, model: ModelRef) -> Result<ChatSummary>
  async fn switch_model(id: ChatId, model: ModelRef) -> Result<ChatSummary>
  async fn ask(id: ChatId, question: String, config: ChatConfig, api_key: String) -> Result<AnswerStream>
  async fn retry_last(id: ChatId, config: ChatConfig, api_key: String) -> Result<AnswerStream>
  async fn test_connection(target: ChatTarget, api_key: String) -> Result<ConnectionTestResult>
  async fn privacy_notice_acknowledged() -> Result<bool>
  async fn acknowledge_privacy_notice() -> Result<()>
  fn fits_rag(context_window: i32, max_output: i32) -> Result<bool>
```

- `ChatTarget` 只描述请求目的地、协议和线上模型名。测试连接可以直接使用未保存的草稿。问答另带稳定引用和预算。厂商显示名、图标、排序、内置标记、是否设过 Key 均留在 App。
- 移除 `Core.providers()`、`ProviderService`、`Provider`、`ProviderKind`、`ChatModel`、`CustomProviderInput`、`ChatModelInput`、`ConnectionTest`、`DataChange::Providers`。两个联网确认方法和测试连接归入 `ChatService`。`fits_rag` 取代旧 `ChatModel.fits_rag`，仅做内存计算，列入 §1.2 同步方法。
- 移除 UniFFI `SecretStore`（`get`、`set`、`delete`、`list_keys`）和 `open_core` 对它的依赖，取消启动时的密钥枚举和删除。其余适配器签名不动。Keychain 暂不可用时仍可打开 Core、浏览历史和离线检索。
- `ChatSummary.model`、`Turn.model`、`get_chat`、`watch_active_turn`、`stop`、`AnswerEvent` 和 `DataChange::History` 保持现有形状。切换模型影响下一轮。设置页和模型选择器订阅 App 的本地变更，确认联网后由调用方更新提示状态。

## 3. 一轮问答的契约

以对话选中 A、此后全局默认改为 B 为例。继续问和重新生成仍按 A 取配置。用户显式切换到 B 后，下一次问答才按 B 发送。A 被删除时，旧记录可读，App 引导重新选择，不能将历史自动发给 B。

| 时机 | App | Core |
| --- | --- | --- |
| 新建或换模型 | 用明确选择或新建时的默认值，在当前目录确认引用存在。缺少默认值且未指定模型，或引用已失效时，报 40402。此时不读 Key | 校验引用的两个 ID 非空，保留库存在性和只读检查。只存引用，不查厂商目录 |
| 提问或重新生成前 | 查询联网确认状态。仅未确认时提示会发送问题、保留的历史和检索片段。取消保留草稿，确认后调 `acknowledge_privacy_notice` 并重新取配置 | 独立执行授权检查。未确认返回 40302，不创建轮次、不发请求。确认按当前数据目录持久化 |
| 准备发送 | 按对话当前引用一次取齐配置与关联密钥。读取期间若切换本对话模型、改动或删除目标配置，丢弃过期结果，保留草稿或原轮次 | 在同一事务中核对 `config.model_ref == chat.model` 并登记轮次。引用不符返回 40000，刷新对话后由用户决定。只读 40303、忙 40902、对话不存在 40400 |
| 生成中 | 离开再回来使用 `watch_active_turn`，不重新取 Key 或重发 | 每轮固定目标、密钥和预算。生成中换模型不改在途请求和该轮引用。停止、断流、重开与引用清除遵循 §7 |
| 用户重新生成 | 每次重新读取当前选择与凭据，允许修正 Key 后重试 | 仅最后一轮为 49900 或 4xxxx/5xxxx 时允许，否则 40300。前置检查通过后才用原问题和新 TurnId 原子替换旧轮。任何前置失败都保留旧轮 |

**切换模型以轮次登记为界。** 现有 M3 在读取 Key 前就固定模型，即便读取期间从 A 切到 B，仍会向 A 发送。此时取消待发送操作，A 和 B 都收不到这次请求。若 A 的轮次已登记，则该轮继续用 A，下一轮才用 B。只修改全局默认值不影响当前对话。

调用 Core 前，用户取消或后台执行期限已到时，App 作废这次操作，即使稍后取到 Key 也不得补发。调用已开始后，沿用 `stop`、`cancel` 和 `suspend_streams`，不依赖 Swift Task 或 Kotlin 协程的隐式取消。

### 参数、安全和结果

1. `api` 在跨语言入口校验一次。两个 ID、问题和模型名各自去除首尾空白后均须非空，窗口和最大输出须为正数。参数错误报 40000。Key 为空或全空白时，问答方法抛 40101，测试连接按下文返回结果。其余含控制字符的 Key 报 40000。App 找不到配置时在本地报 40402，读取凭据时区分暂不可用（50302）和未设置（40101），不以空串代替。
2. `base_url` 必须含主机，拒绝用户信息、查询串、片段、空白、控制字符和反斜杠。通常只允许 HTTPS，调试 HTTP 沿用 §11 的 localhost、127.0.0.1 和私网限制。App 只传基础地址。`llm` 对 OpenAi 追加 `/chat/completions`，对 Anthropic 追加 `/v1/messages`，发送前执行 `OutboundPolicy.decide`，拒绝即终止，不跟随重定向、不换厂商。
3. 普通问答的连接和空闲上限各 60 秒。预算由 Core 统一计算。沿用 M3 的估算规则，预留 `R = min(2048, max_output)`，同时将 R 作为请求输出上限。`fits_rag` 判断 `context_window >= 4193 + R`。例如最大输出 2048 时，6240 返回 false，6241 返回 true。提示不禁止保存。实际发送前按本轮证据、问题和历史重算，最少内容仍放不下时不联网，以 `Finished(40002)` 结束。
4. `test_connection` 仅由用户主动触发，发固定短问题 `Reply OK.`，最多输出 8 token，连接和空闲上限各 15 秒。不带本地材料，不读写对话，不代替联网确认。参数错误抛 40000。缺 Key 返回结果状态 40101。网络或厂商失败放在 `ConnectionTestResult.status`，只有 20000 携带 `latency_ms`。
5. 不新增状态码。方法失败与流结束沿用 [状态码表](../status-codes.md)。`retryable` 表示原样重试是否可能成功，用户修正配置后主动重新生成按上表判断。App 本地错误在非 UI 边界映射到同一套数字语义。Core 不接收厂商返回的展示文案作为错误详情，不持久化整份 `ChatConfig`、请求头或密钥。Rust 含凭据的类型不派生 `Debug`，各端日志、事件、错误、崩溃附加信息均不得包含 Key。

## 4. App 的配置与密钥

### 4.1 目录、覆盖值和身份

两端共用同一份字段约定和验收样例。内置目录是随 App 发布的只读 JSON 资源。下例是格式样本，域名和型号只供测试。

```json
{
  "version": 1,
  "providers": [{
    "id": "demo",
    "name": "示例厂商",
    "base_url": "https://example.invalid/v1",
    "api_format": "OpenAi",
    "models": [{
      "id": "sample", "name": "sample-chat",
      "context_window": 8192, "max_output": 2048
    }]
  }]
}
```

- 按资源顺序显示全部内置厂商，再按创建顺序显示自定义厂商。App 只持久化用户添加的厂商及模型、预置模型的上下文覆盖值、默认引用和安全存储项的关联。预置厂商和模型不可删除，预置模型只允许改上下文。新安装的真实版初始没有默认模型。手动模型未填写的窗口和最大输出由 App 在保存前分别确定为 8192、2048。显式非法值不得用默认值替代。
- `provider_id` 在 App 安装范围内唯一，`model_id` 在对应厂商内唯一。内置 ID 来自资源，用户项由 App 生成。Core 按不透明字符串保存和比较，不拼装、解析或推断线上模型名。展示名、排序和预算调整保留 ID，删除后不得将 ID 分给其他对象。
- **更换地址或协议视为更换目标。** 保存时分配新的厂商 ID，解除旧密钥关联，清空指向旧目标的默认值。旧对话继续持有原引用，用户显式重选后才能把历史发往新目标。目录更新也遵循该规则。同一地址新增模型可共用该厂商的密钥。
- 删除厂商或模型时清空受影响的默认值，历史不级联删除。引用失效时显示“模型已移除”，绝不按同名、新默认或列表首项自动匹配。更换默认模型只影响之后新建的对话。

### 4.2 密钥与平台

App 在表单保存时按第 3 节校验输入。非 UI 模块从同一份配置中取地址、协议、模型及密钥关联。密钥关联记录保存写入时的 `base_url` 和 `api_format`。二者均与当前值相同才可使用已存 Key，目录更新也需核对。编辑中的草稿若改了地址或协议，测试连接必须重新输入 Key。测试不写回配置。列表只显示设置状态，不能把已存 Key 回填给页面。

| 平台 | 保存和读取 | 当前交付范围 |
| --- | --- | --- |
| iOS | 配置放在独立于 Core 的 App 私有目录，排除备份。沿用 Keychain 的 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，不同步 iCloud，首次解锁前报 50302 | 组合根注入配置与问答调用能力。设置、默认值、换模型和重新生成全部接入 |
| Android | Keystore 管理 AES-GCM 密钥，密文放私有存储，排除备份及设备迁移 | 第一版只升级骨架、调用样例和适配说明，按 [B2](../plans/tasks/B2-android-skeleton.md) 验证编译与启动 |

保存新凭据时先写入独立安全存储项，再提交关联。关联写入失败要清理新项并保留原关联。删除或换址时先提交解绑，再删旧凭据。删除失败必须报告，重开不能重新关联。仅 App 可清理自己已确认失效的键。配置读取或解码失败不能当作空配置覆盖。Fake、UI 测试与真实版的配置目录和密钥服务隔离。

## 5. 既有数据和升级

按本文核对的版本，**已发布的 Fake 使用快照 v2，M3 的 SQLite v7 仍属开发版本**。两者不共用目录，不把模拟数据、测试凭据或模拟联网确认带入真实版。

### 5.1 已安装的 Fake

在 §14 约定一个仅供升级使用的交接文件，限 `persist = true` 的旧 Fake。文件只在设备上的 App 私有目录流转，排除备份。仅允许 App 读取和删除这一个文件。App 不解析 `fake-state.json`，不读写 Core 数据库，不新增长期 UniFFI 接口。

1. Core 校验 v2 后，先原子写出 `data_dir/provider-export-v1.json`，成功后才原子提交 v3 快照。导出内容为 `{version: 1, providers: [...], default_model: ModelRef | null}`。厂商沿用第 4 节的字段，另含 `kind`（例如 `{"Builtin":{"vendor":"openai"}}` 或 `"Custom"`），模型另含 `is_builtin`。按原顺序保留 ID、线上名和实际预算。禁止导出密钥、密钥状态、问答、文档、联网确认和派生的 `fits_rag`。旧地址不符合第 3 节的规则时（如含用户信息、查询串或片段），交接文件中只写 `base_url: null`。App 保留其余配置并在重填前禁止发送。
2. v3 保留对话、轮次、引用、联网确认和其他业务数据，移除厂商列表与默认值。写出失败时保留 v2，返回稳定存储错误。v3 提交前中断可从已校验的 v2 重新生成。损坏或未知版本报 50003，原件不动。
3. App 仅在 Fake 的 `open_core` 成功后、初始化新配置前读取并校验该文件。以旧 Fake 目录为基准提取用户改动，保留自定义项、覆盖值和默认引用。原子写入带版本的本地配置及导入完成标记后才删除交接文件。写入失败保留交接文件。写入后中断则依据完成标记只补做清理，绝不覆盖后续编辑。首次全新安装不走导入。
4. 旧安全存储的键名 `mk.provider.<provider_id>` 只标识厂商，无法证明历史地址与 Key 的绑定关系。保留旧条目，用户重新输入后再绑定到新目标，不自动复用或批量清理。在 Fake 里模拟已配置的示例项只能用隔离的测试数据，不代表已找到用户密钥。

### 5.2 真实版

主线 SQLite v7 的 `chats`、`turns` 已各自保存 `provider` 和 `model` 两列，没有指向厂商表的外键。v8 保留这两列，停止创建 `providers`、`chat_models` 和 `provider_settings` 三张表，单独保存联网确认状态。按 [B3e §2](../plans/tasks/B3e-domain.md) 的首次发布范围使用新建库，遇到旧开发库显式报 50003 并保留原文件。若实施前已有真实版交付用户，先补齐保留数据的逐版本迁移并评审，不得直接沿用首次发布假设。

## 6. 已批准的决策

| 决策 | 结论 |
| --- | --- |
| 接口和版本 | 采用第 2 节签名及 `0.3.0`，不留旧服务的兼容包装 |
| 已有对话的发送目标 | 登记前切换模型则取消待发送操作，登记后切换只影响下一轮。换地址或协议后断开旧引用，要求重选并重新输入 Key |
| 旧 Fake 升级 | 接受第 5 节限定的本机交接文件及 App 访问范围，保留原有对话和配置，不自动绑定旧密钥 |

同步 [api-v0](../api-v0.md) §1、§2、§7、§11、§13、§14，[架构](../architecture.md) §3–§6、§10 和 [首版范围](../v1-scope.md) §3.4、§3.6、§6、§8。按 [实施计划](../plans/2026-12-15-app-provider-config.md) 依次交付 Fake、契约、真实实现、Core 正式版、App 与整合验收。
