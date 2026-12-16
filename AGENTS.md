# AGENTS.md

本文件是 MineKnowledge 所有仓库里智能体（Codex、Claude Code、Cursor 等）和人共同遵守的开发规范。适用于整合仓库 `MineKnowledge`；`mk-core`、`mk-app-ios`、`mk-app-android` 在各自根目录放一份引用本文的 `AGENTS.md`，只补充本仓库特有的命令和约定，不改写本文的规则。离文件越近的 `AGENTS.md` 优先级越高，用户在对话中的明确要求优先于所有 `AGENTS.md`。

开工前先读：

| 文档 | 内容 |
|---|---|
| [docs/architecture.md](docs/architecture.md) | 仓库划分、crate 黑盒规则、版本与发布、智能体分工（§10） |
| [docs/v1-scope.md](docs/v1-scope.md) | 第一版功能与规则 |
| [docs/api-v0.md](docs/api-v0.md) | 已冻结的对外接口与 `ports` 内部接口 |
| [docs/status-codes.md](docs/status-codes.md) | 错误和各类执行状态的数字状态码表 |

## 1. 归属

| 范围 | 负责方 | 工具链 | 开发机 |
|---|---|---|---|
| `mk-core`（可按 crate 再分，CODEOWNERS 按目录划分） | 一个智能体或一个人；多个智能体时每人负责若干 crate | Rust、NDK、CMake | Windows（WSL2） |
| `mk-app-ios` | 一个智能体或一个人 | Xcode | Mac |
| `mk-app-android` | 一个智能体或一个人；第一版只保持工程骨架编译通过 | Android Studio | Windows |
| `MineKnowledge`（本仓库） | 编排者 | 构建与测试脚本 | Mac |

1. **只改自己负责的范围。** 不修改别人的仓库、crate 或目录；发现别处有问题，写进交接说明或提给编排者，不顺手修。
2. **只看接口，不看实现。** 跨模块只依赖 `api-v0.md` 定义的接口、Fake 和夹具；不依赖其他模块的内部行为，也不为了“配合”对方的实现细节改自己的代码。
3. **`ports` 和 `api` 是共享接口。** 修改需要评审，不能在实现任务里顺带修改。
4. 遵守 architecture.md §4.2 的依赖图：`pdf`、`embed`、`index`、`llm` 互不依赖，也不依赖 `domain`。

## 2. 协作流程

### 2.1 任务

1. 跨仓功能由编排者在本仓库拆分，计划放在 `docs/plans/`，写明每个子任务的负责方、依赖的接口版本、完成标准和发布顺序（新增功能按 `mk-core` → `mk-app-ios` → 本仓库的顺序发布）。
2. 单仓任务由该仓库的负责方直接做，不需要计划文件。
3. 需求不清楚、或者做下去要改接口时，先停下来问，不按猜测实现。

### 2.2 接口变更

1. 需要接口里还没有的信息（新字段、新用例、新状态码）时，在本仓库 `docs/proposals/` 提交提案，写明动机、新旧签名、属于小版本还是大版本（architecture.md §7.2）、对各 App 的影响。
2. 提案评审通过后，按顺序改：夹具和 Fake → 一致性测试 → 真实实现 → 发布 core → App 升级。
3. 评审通过前，任何一方都不在代码里预先实现提案内容，也不写“等接口有了再启用”的分支。

### 2.3 并行开发

1. 每个任务一个分支或一个 git worktree，不直接在 `main` 上开发。
2. 两个智能体不同时修改同一个文件。确实要改同一个文件时，由编排者排定先后顺序。
3. 联调用 CI 发布的 `-rc` 预发布版本，不在机器之间拷贝产物（architecture.md §7.3）。
4. 只在 `versions.lock` 记录的版本组合上做集成验证；`versions.lock` 只由本仓库的流水线在端到端测试通过后更新，不手改。

### 2.4 完成标准

1. 声明完成前，实际运行本仓库的构建、lint、类型检查和相关测试，在报告里贴出命令和结果。没运行的项目明确写“未验证”，不写“应该能通过”。
2. 改了 `ports` 的实现，就要在真实实现上跑通对应 trait 的一致性测试套件；改了 `api`，就要重新生成绑定并确认 `bindings/` 的差异符合版本规则。
3. 测试失败时修代码，不改测试去迁就代码，不跳过、不标记为忽略。确实是测试写错了，单独说明理由。
4. 不用 `--no-verify`、`|| true`、`#[allow(...)]`、`@ts-ignore`、`# type: ignore` 之类的手段让检查通过。

### 2.5 交接说明

任务结束时（无论是否完成）留下交接说明，放在 PR 描述或计划文件里：

- 做了什么、改了哪些文件；
- 实际运行过的验证和结果；
- 没做完的、没验证的、发现但不在范围内的问题；
- 依赖了哪个接口版本，是否需要其他负责方跟进。

### 2.6 提交

- 提交信息用 `类型: 说明` 的格式（`feat`、`fix`、`docs`、`refactor`、`test`、`chore`），一个提交只做一件事。
- 令牌、API Key、`.env`、`~/.netrc`、`gradle.properties` 等不进仓库、不进日志（architecture.md §7.1）。
- 不改与任务无关的代码，不做大范围格式化。

## 3. 不写防御性代码

智能体常见的毛病是：怕出错，就在每一层都加 `try/catch`、空值判断、默认值、重试和兼容分支。结果是错误被吞掉、问题在离源头很远的地方才暴露，或者根本不暴露，界面上显示的是“空列表”或“成功”。本项目的原则是**快速失败**：错误在边界处理一次，内部代码信任类型，违反约定就直接报错。

### 3.1 只在边界捕获错误

“边界”指数据从程序外部进入、或者调用会因为外部原因失败的地方。只有这些地方可以捕获错误，并且要把错误映射成 [状态码](docs/status-codes.md)，不能吞掉：

| 边界 | 本项目里的位置 |
|---|---|
| 读写文件 | `FileSource` / `FolderSource` 读取、`data_dir` 里的副本、模型文件 |
| 网络 | `llm` 调用厂商 API、模型下载 |
| 用户输入 | App 页面的表单（API Key、地址、名称等）、用户选择的文件和文件夹 |
| 跨语言调用 | `api` crate 接收 App 传入的参数；App 的非 UI 模块接收 core 的错误和事件 |
| 外部库和外部数据 | pdfium 解析的 PDF、llama.cpp 推理、从 SQLite 读出的持久化数据、系统安全存储（`SecretStore`） |

边界以内都是内部代码：

1. **调用方传入缺失或非法的数据，直接报错。** 不补默认值、不跳过、不返回空结果。Rust 里内部约定被破坏是程序错误，用 `expect("具体原因")` 或返回 `Internal` 错误；Swift 用 `precondition`；Kotlin 用 `requireNotNull` / `check`；Python 直接 `raise`；TypeScript 直接 `throw`。
2. **不在中间层捕获再重新包装。** 让错误原样传到边界，由边界统一映射。
3. **不捕获之后只打日志。** 打完日志继续执行，等于吞掉错误。
4. **不把失败变成“看起来成功”的结果**：空数组、`None`、`{}`、`false`、默认用户、默认模型、伪造的记录。

### 3.2 入口集中校验

在入口处用 schema 一次性完成所有数据校验，校验通过后得到一个类型明确的值，后续代码只接收这个类型，**不再重复检查类型和取值范围**。

| 语言 | 入口校验工具 | 校验之后 |
|---|---|---|
| Python | Pydantic（`model_validate`，`extra="forbid"`） | 函数只接收 Pydantic 模型，不再写 `isinstance`、`is None`、`.get(key, default)` |
| TypeScript | zod（`schema.parse`，`.strict()`） | 类型用 `z.infer` 导出，不再写 `typeof`、`?.`、`?? 默认值` |
| Rust | serde 反序列化，加 `TryFrom` 转换成领域类型（newtype） | 领域代码只接收领域类型，不再检查范围，不用 `unwrap_or_default()` 兜底 |
| Swift / Kotlin | `Codable` / kotlinx.serialization，加构造时校验 | 页面代码只用校验后的类型，不对必有字段用 `?.`、`try?`、`!!` |

Python：

```python
from pydantic import BaseModel, ConfigDict, Field

class PageRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)
    cursor: str | None = None
    limit: int = Field(ge=1, le=200)

def handle(raw: dict) -> Page:
    req = PageRequest.model_validate(raw)   # 唯一的校验点，不合法直接抛 ValidationError
    return list_documents(req)

def list_documents(req: PageRequest) -> Page:
    # 不写：if req is None、isinstance(req.limit, int)、req.limit or 50
    ...
```

TypeScript：

```ts
import { z } from "zod";

const PageRequest = z
  .object({ cursor: z.string().optional(), limit: z.number().int().min(1).max(200) })
  .strict();
type PageRequest = z.infer<typeof PageRequest>;

export function handle(body: unknown): Page {
  return listDocuments(PageRequest.parse(body)); // 唯一的校验点
}

function listDocuments(req: PageRequest): Page {
  // 不写：req?.limit ?? 50、typeof req.limit === "number"
}
```

Rust（`api` crate 是 core 的入口）：

```rust
pub struct PageLimit(i32);

impl TryFrom<i32> for PageLimit {
    type Error = CoreError;
    fn try_from(v: i32) -> Result<Self, CoreError> {
        if (1..=200).contains(&v) { Ok(Self(v)) } else { Err(CoreError::invalid_argument("limit")) }
    }
}

// api 层：PageRequest.limit 在这里转换一次
// domain 层：fn list_documents(limit: PageLimit, ...) 不再检查范围
```

### 3.3 不做没有要求的兼容

1. 没有明确要求兼容旧版本，就不写兼容代码：不保留旧字段、旧函数、旧数据格式的读取分支，不写 `if 旧版本 { ... } else { ... }`。
2. 改名或删除时直接改掉所有调用处，不留转发用的别名和 `@deprecated` 壳子。
3. 不为“以后可能”加开关、配置项、扩展点和抽象层。

**例外只认文档里写明的约定**，例如：

| 约定 | 出处 |
|---|---|
| App 处理事件时必须有默认分支，遇到不认识的事件忽略；遇到不认识的状态码按 `code / 100`、再按第一位大类显示通用文案 | api-v0.md §1.8、status-codes.md 第 1 节 |
| 同步时相邻两个 core 版本之间的数据能直接使用或走兜底重建 | architecture.md §11（开启同步前） |
| 模型按模型描述里的多个下载地址顺序尝试，下载后校验 SHA-256 | architecture.md §7.1 |
| 按 `Status.retryable` 决定是否重试 | api-v0.md §1.6、status-codes.md |

这些例外按文档写的范围实现，不扩大。

### 3.4 禁止的写法

| 写法 | 问题 | 改成 |
|---|---|---|
| 大范围 `try/catch`、`except Exception`、`catch (e: Exception)` 包住整个函数 | 吞掉所有错误，包括程序错误 | 只在边界捕获具体的错误类型 |
| `catch` 之后只打日志、返回 `null` / `[]` / `{}` | 失败被伪装成“没有数据” | 抛出或返回错误 |
| 对必有字段用 `x ?? 默认值`、`x \|\| []`、`x or 默认值`、`.get(k, 默认值)`、`unwrap_or_default()` | 掩盖上游的缺陷 | 字段在 schema 里定义为必填，缺失时在入口报错 |
| 对类型已经保证非空的值再判空，对校验过的数据再 `isinstance` / `typeof` | 冗余，让人以为这里真的可能为空 | 删掉，信任类型 |
| Swift 的 `try?`、Kotlin 的 `runCatching {}` 吞掉失败；对必有值用 `?.let {}` 跳过 | 错误变成静默的 `nil` 或什么都不做 | `try` 交给边界处理；`requireNotNull` |
| `as any`、`as unknown as T`、强制类型转换 | 绕过类型检查 | 在入口用 schema 得到正确的类型 |
| 对不可重试的错误重试，或者无上限重试 | 浪费时间，延迟暴露问题 | 只对 `retryable` 为真的错误做有上限的重试 |
| `Promise.allSettled` 之后忽略失败项、循环里遇到错误就 `continue` | 部分失败被当成全部成功 | 失败项要么报错，要么按文档规则单独记录（例如导入时记为“失败”） |
| 猜测缺失的字段、编造工具调用结果或测试结果 | 结果不可信 | 报告缺失，停下来问 |

### 3.5 仍然需要的保护

下面这些不属于多余的防御，照常要做：

- 边界处的输入校验（§3.2）。
- 文件路径、文件类型和内容的检查（例如确认是 PDF、未加密）。
- 网络请求设置明确的超时；对可重试错误做有上限的重试。
- 数据库事务和约束。
- 释放资源（文件句柄、流对象、临时文件），出错时也要释放。
- 显式取消一路传到底（architecture.md §5.2）。
- 敏感信息不进日志（日志只记录状态码和不敏感的标识，见 §3.7）。

### 3.6 新增防御分支前先自查

新增 `try/catch`、空值判断、默认值、重试、兜底分支、兼容分支之前，必须能回答“是”其中一条，否则不加：

1. 这里是 §3.1 列出的边界吗？
2. 有能复现的失败，并且有针对它的测试吗？
3. 有文档写明的接口约定或安全要求吗？

评审时按这几个关键词检查改动：`catch`、`except`、`try?`、`runCatching`、`??`、`|| []`、`|| {}`、`unwrap_or`、`.get(`、`fallback`、`legacy`、`retry`、`continue`、`allSettled`。每一处都要能说出它处理的是哪一种真实失败。

### 3.7 错误和状态只用数字状态码，代码里不写错误描述

执行结果和状态统一用 [docs/status-codes.md](docs/status-codes.md) 的 5 位数字状态码传递（用户 2026-12-07 确认，[提案](docs/proposals/2026-12-07-numeric-status-codes.md)）。

1. **对外传递的错误和状态**（core 的 `Status`、`CoreError`、事件，App 适配器的 `AdapterError`）只有状态码和 `retryable`，没有描述文字字段。
2. **内部错误类型**可以用枚举，但每个变体对应一个状态码；`Display` 只输出状态码（例如 `E50201`）。不写 `#[error("描述")]`，构造错误时不传描述字符串，不把第三方库的错误信息转成字符串保存或传递。
3. **日志**只记录状态码和不敏感的标识（任务 ID、文档 ID），不记录描述文字。
4. **文案只在 App 里**，按状态码集中管理。
5. **不在范围内**：测试代码和一致性套件的断言信息；构建脚本（`build.rs`、`scripts/`）的报错；程序错误的断言（§3.1 第 1 条的 `expect("具体原因")`、`precondition`、`check`），这些只在测试失败或程序崩溃时出现，用来定位问题。
6. 评审时按这几个关键词检查改动：`#[error(`、`detail`、`message`、`description`、`to_string()`、`format!(`、`.error("`。出现在错误或状态的构造里时，改成状态码。
