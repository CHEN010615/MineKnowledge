# iOS Fake 升级验收

用 Xcode 27.1 和 Python 3 在 macOS 上执行。iOS Git 仓库须包含以下固定提交，Xcode 须能取得两版公开的 MKCoreFake SwiftPM 依赖。

| 阶段 | iOS 提交 | Core 制品 |
| --- | --- | --- |
| 旧版 | c6dd18e9b0ca4db8286d0955a1a08ec12f8a5092 | 0.2.0-rc.2 |
| 新版 | 4cecd1423e8bb536526a85fe08281a4c8eae58ec | 0.3.0 |

```bash
bash e2e/upgrade/run.sh --build-only "/path/to/mk-app-ios" "/path/to/scratch"
bash e2e/upgrade/run.sh "/path/to/mk-app-ios" "$DEDICATED_SIMULATOR_UDID" "/path/to/scratch"
```

第一条只编译。第二条使用已启动的专用 iOS 模拟器，逐次启动独立的 XCTest 进程。脚本从固定提交导出临时源码，编译无 App 宿主的测试包。两版测试共享本轮新建的目录。每轮日志和 xcresult 都在 M3_UPGRADE_EVIDENCE 指向的目录内，所有测试成功后输出 M3_FAKE_UPGRADE_OK。

旧版通过公开接口生成并持久化合成文档、模型配置、检索和带引用的问答。新版核对升级后的文档和历史，模拟配置提交失败、恢复和清理中断，再验证后续编辑在重开时保留。单独的全新安装用例验证无交接文件时的行为。密钥检查使用隔离的合成存储。脚本只读取公开接口返回的数据、合成 PDF 和约定的 provider-export-v1.json。
