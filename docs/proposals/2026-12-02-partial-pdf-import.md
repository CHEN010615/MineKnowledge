# 提案：PDF 部分页面损坏时的导入结果

- 状态 **推迟到以后的版本**：用户 2026-12-06 决定第一版有页面提取失败时整份文件不导入（architecture.md §6、v1-scope.md §3.1.1 第 6 条）。以后以小版本加入，届时再评审本提案
- 涉及 [B3a PDF 提取](../plans/tasks/B3a-pdf.md) 、[B3e M1 导入](../plans/tasks/B3e-domain.md) 和 [B3f API 组合根](../plans/tasks/B3f-api-root.md)

## 动机

架构 §6 要求单页失败不影响其他页。api-v0 §10 以整个文件为单位报告 `ImportOutcome`。当其余页成功写入索引时，App 需要看到文档 ID 和被跳过的页，才能显示导入结果并引导用户检查原文件。

## 建议接口

保留现有 `Imported { doc_id: DocId }`，在 `ImportOutcome` 增加一个变体。

```text
record ImportPageWarning {
  page: i32
  error: ErrorInfo
}

ImportOutcome
  ImportedWithWarnings { doc_id: DocId, warnings: Vec<ImportPageWarning> }
```

- `page` 按原 PDF 从零计数。在 App 展示时加一。每个跳过的页产生一条警告，按页号排序。只有至少一页具有可索引文本且导入提交完成时，才返回此变体。
- 只跳过已确认属于页面内容的 `PdfCorrupted`。底层读取 I/O、取消和整份 PDF 打开失败保持原来的文件级结果。若未得到任何可索引文字并且有页面提取失败，返回该失败。所有页面提取都成功且无文字时返回 `PdfNoText`。
- 保留原 PDF 及其真实页数。可检索段落保留其物理页号。被确认可跳过的页在用于分块 ID 的提取流中占零个标量。实现前用锁定的 PDFium 配置核对同一夹具的跨平台输出。如果不同平台可能对同一页得出不同结果，须先明确该页错误的分类或重建策略。
- 既有 `ImportItemDone` 和 `JobResult::Import` 携带相同的结果。App 在导入汇总中把它计为已导入并显示警告。日志与 `ErrorInfo.detail` 避免记录路径和 PDF 正文。

## 备选

对任何页面失败返回文件级 `Failed`，可以沿用 v0 结果类型，并保持完整提取流的分块 ID 语义。采用此方案需要同步调整架构 §6 的单页失败规则。

## 版本和实施顺序

新增结果变体属于 architecture §7.2 的小版本变更。老 App 按 api-v0 §1.8 处理未知值，升级绑定后才能展示页级警告。

评审时先确认页级错误的确定性、部分导入语义及 App 展示。通过后先更新 Fake、夹具和一致性测试，再实现 B3e、B3f 和 App 接线。
