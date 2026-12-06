# B3a `pdf`：用 pdfium 实现 `PdfExtractor`

- 仓库：`mk-core`
- 分支：新建，例如 `feat/b3a-pdf`
- 依赖的接口：api-v0 §15 的 `ByteSource`、`PdfExtractor`、`PdfDocument`、`PageText`、`PageGeometry`（以合并后的 `crates/ports` 为准）；坐标规则见 api-v0 §6.3
- 共同约定：[README.md](README.md)，特别是“B3 真实 core 的共同约定”
- **开工条件**：见 README；另外 §1 第 1 项要先得到编排者确认
- 后续使用方：`domain`（B3e）的导入流程；`api` 组合根（B3f）

## 0. 目标

`crates/pdf` 提供一个类型（例如 `PdfiumExtractor`），用 pdfium 实现 `PdfExtractor`，通过 `pdf_suite` 和本 crate 的测试，并能为 iOS 和 Android 构建。

## 1. 开工前要确认的事

> **第 1 项已确认（用户 2026-12-06）**：上游 pdfium-binaries 只发布动态库，改为用固定的 Chromium 源码（`chromium/8193`）和上游打包脚本自建静态库；每个版本只构建一次，归档和 SHA-256 发布在 `mk-core` 的 Release 附件（architecture.md §6）。第 3 项（生成字符的规则）也已确认（用户 2026-12-06）：生成的空格保留，生成的 CRLF 和单独的 CR 统一为一个 LF，照常占偏移，`loose_box` 为全零矩形，合并高亮框时跳过；规则写在 api-v0 §15 和 `ports` 的 `PageText` 注释里。

1. **pdfium 预编译库的来源和版本**，提给编排者，由编排者转给用户确认：
   - 建议用 [bblanchon/pdfium-binaries](https://github.com/bblanchon/pdfium-binaries) 的某个固定 release（`chromium/<编号>`），所有平台同一个编号。
   - 需要的切片：iOS 真机 arm64、iOS 模拟器 arm64、Android arm64-v8a 和 x86_64、Linux x86_64（测试用）。
   - iOS 必须是**静态库**，能链接进 core 的静态 XCFramework；Android 也优先静态库，最终只有一个 `libmkcore.so`。确认这个来源确实提供需要的静态版本，不提供时报告，不要自己改用动态库。
   - 写明许可证（pdfium 是 BSD-3，附带第三方组件的许可证），发布时要随产物附上。
2. **Rust 绑定的方式**：用 `pdfium-render` 的静态链接特性，还是自己用 `bindgen` 只绑定用到的几十个函数。两种都可以，在交接说明里写理由。要求：能用 `FPDF_LoadCustomDocument` 从 `ByteSource` 读取，能调用 `FPDFText_GetLooseCharBox`。
3. **pdfium 自动生成的字符**：pdfium 会在文本里插入没有对应字形的字符（行尾的 `\r\n`、词间的空格，`FPDFText_IsGenerated` 为真）。`PageText` 的注释要求“每个 Unicode 标量一条字符记录”。开工前提出处理规则交给编排者确认，包括：
   - 这些字符保留、替换（例如 `\r\n` 统一为 `\n`）还是删除；
   - 它们的 `loose_box` 取什么值，`domain` 合并行矩形时怎么识别并跳过它们。

   规则确认后，编排者负责写进 `ports` 的注释。这条规则决定分块的字符偏移，一旦发布就只能通过提升 `extractor_version` 修改（architecture.md §6.1）。

## 2. 要做的事

### 2.1 获取 pdfium

1. 在 `crates/pdf/` 下写一个脚本，按平台下载固定版本的 pdfium 压缩包，校验 SHA-256，解压到缓存目录。地址和哈希写在脚本里。
2. `build.rs` 只从环境变量（例如 `MK_PDFIUM_DIR`）指定的目录链接，不在构建过程中联网。变量缺失时直接报错，提示运行脚本。
3. 新增 `.github/workflows/pdf.yml`：下载 Linux 版 pdfium，跑测试和 clippy；用 `cargo ndk` 交叉编译两个 Android ABI。

### 2.2 实现

1. **全局锁**：pdfium 不是线程安全的。`FPDF_InitLibrary` 只调用一次；所有 pdfium 调用都在同一把全局锁里进行。多个 `PdfDocument` 可以同时存在，但调用串行执行。
2. **读取**：用 `FPDF_LoadCustomDocument`，回调里调用 `ByteSource::read_at`。回调里发生的 I/O 错误要记下来，调用结束后返回 `PortError::Io`，不能让它变成 pdfium 的“文件损坏”。文档对象持有 `Arc<dyn ByteSource>`，生命周期覆盖所有页面读取。
3. **错误映射**：

   | 情况 | 返回 |
   |---|---|
   | `FPDF_GetLastError` 为 `FPDF_ERR_PASSWORD`（需要用户密码） | `PdfEncrypted` |
   | 只有所有者密码（限制打印、复制等）的 PDF | 正常打开、正常提取 |
   | 回调里的读取错误 | `Io` |
   | 其他打不开的情况 | `PdfCorrupted` |
   | 单页加载失败 | 这一页的 `extract_page` / `page_geometry` 返回 `PdfCorrupted`，其他页照常 |

   **不检查 `%PDF-` 文件头**：那是 `domain` 的职责（ports 缺口提案第 8 条）。
4. **页面几何**：页码从 0 开始。`media_box`、`crop_box` 用 PDF 用户空间；没有 CropBox 时按 PDF 规范等于 MediaBox；`rotation` 取 `/Rotate` 并归一化为 0、90、180、270。
5. **文本**：`FPDFText_GetText` 返回 UTF-16，转换成 `String`；`CharBox.offset` 按 Unicode 标量计数，正确处理代理对。字符框用 `FPDFText_GetLooseCharBox`（api-v0 §6.3），不用 `FPDFText_GetCharBox`。生成字符按 §1 第 3 项确认的规则处理。
6. **取消**：加载页面前检查一次，提取字符时每处理一批（例如 256 个字符）检查一次。`pdf_suite` 要求一页内至少有三个检查点。
7. **没有文字层的页面**返回空文本，不是错误。整份文档有没有文字层由 `domain` 判断。
8. `extractor_version()` 返回 1。

### 2.3 测试

1. `pdf_suite`：为 `Text`、`Encrypted`、`Corrupted`、`Textless` 四种情况准备夹具 PDF。夹具用脚本生成并提交，脚本也提交，在交接说明里写明怎么重新生成。
2. `byte_source_suite` 不属于本 crate（`ByteSource` 由 `domain` 或 `api` 实现），不用跑。
3. 本 crate 自己的测试：
   - 回调里的 I/O 错误返回 `Io`；
   - 只有所有者密码的 PDF 能正常提取；
   - 含代理对字符（例如 emoji、CJK 扩展 B 区汉字）的页面，`offset` 和 `text` 对得上；
   - 旋转 90 度、CropBox 原点不为 0 的页面，几何值正确；
   - 多个线程同时提取不同文档，结果正确，不崩溃。
4. **跨平台一致性的基准**：选几份有代表性的 PDF（中文、英文、多栏、旋转页），把提取结果（文本和字符框）保存成基准文件，测试比较提取结果和基准文件。以后在 Android 和 iOS 上跑同一组比较（architecture.md §11“跨平台一致性”）。

## 3. 容易踩的坑

- pdfium 的坐标是 PDF 用户空间，y 向上；不要转换成左上角原点，`domain` 和 App 都按用户空间处理（api-v0 §6.1）。
- `FPDFText_GetText` 的缓冲区长度按 UTF-16 码元计算，末尾有一个 `\0`。
- `FPDF_LoadCustomDocument` 的回调可能在之后加载页面时再次被调用，不只在打开时调用。
- 全局锁要覆盖 `FPDF_ClosePage`、`FPDF_CloseDocument` 这类释放函数，`Drop` 里也一样。
- Linux 测试用的 pdfium 和移动端的必须是同一个 release 编号，否则跨平台基准比较没有意义。

## 4. 完成标准

| 检查 | 方法 |
|---|---|
| 一致性测试 | `cargo test -p mk-pdf`，`pdf_suite` 通过 |
| 本 crate 测试 | §2.3 第 3、4 项全部通过 |
| lint | `cargo clippy -p mk-pdf --all-targets -- -D warnings` |
| 依赖图 | `python3 scripts/check-deps.py` |
| Android | `cargo ndk -t arm64-v8a -t x86_64 build -p mk-pdf --release` |
| iOS | 交接说明写清构建步骤，编排者在 Mac 上验证 |
| CI | `pdf.yml` 在 PR 上通过 |

## 5. 交接

除了 README 要求的内容，PR 描述里还要写：

- pdfium 的来源、release 编号、每个压缩包的 SHA-256、许可证文件的位置；
- 选择的绑定方式和理由；
- 生成字符的处理规则（§1 第 3 项的确认结果）；
- pdfium 让 Android 每个 ABI 的 `.so` 增加的字节数。
