# A6 发布流水线

- 仓库：`mk-core`（公开仓库 `CHEN010615/mk-core`）
- 分支：新建，例如 `feat/a6-release`
- 依赖的接口：api-v0 §14.1；规则见 architecture.md §5.5、§7.1、§7.2、§11（产物体积）；整合仓库的 `docs/toolchain.md`
- 共同约定：[README.md](README.md)
- **开工条件**：§3.1 的验证可以先做；生成并提交 `bindings/`、构建 AAR，要等 [A8](A8-adapter-rename-and-jobstream-cancel.md) 合并之后。A8 之前，UniFFI 生成的 Kotlin 绑定编译不过。
- 后续使用方：iOS App（B1）按 tag 依赖 `MKCoreFake`；Android 骨架（B2）依赖 `core-fake` AAR；A5 用 Kotlin 绑定在 JVM 上跑契约测试

## 0. 目标

有一条可以重复执行的流水线，把 `mk-core` 发布成：
- iOS 用的 XCFramework，通过 SwiftPM 引用；
- Android 用的 AAR，通过 Maven 引用。

同时保证：
- 生成的绑定提交在仓库里，接口变化在 CI 里能看见；
- 产物体积有记录，超过阈值时报警。

第一个正式版本是只含 Fake 实现的 `0.1.0`。

## 1. 开工前要确认的事

前两项问编排者，编排者再问用户：

1. **GitHub Packages 的发布权限**。CI 用 `GITHUB_TOKEN` 发布到本仓库的 Packages 应该就够了，先按这个方案做，不够时再提出来。
2. **macOS runner 的额度**。iOS 产物只能在 macOS runner 上构建，它的分钟数按倍率计费。流水线只在发布时跑 macOS，日常 CI 不跑。
3. **仓库已改为公开**（architecture.md 写的是私有）：
   - SwiftPM 从公开仓库的 Release 下载附件不需要令牌。
   - GitHub Packages 的 Maven 包即使是公开的，下载也需要令牌。
   - 把实际情况记在交接说明里，由编排者更新 architecture.md §7.1 和 `docs/toolchain.md` §4。

## 2. 范围

| 可改 | 不可改 |
|---|---|
| `scripts/`、`.github/workflows/`（新增 `release.yml`；`ci.yml` 只能增加步骤）、根目录 `Package.swift`、`bindings/`（新建，只放生成的文件）、`android/`（新建，用于打包和发布 AAR 的 Gradle 工程） | `crates/` 的源码。构建时发现源码问题，记下来交给编排者，不顺手修 |

## 3. 要做的事

### 3.1 先验证一个已知风险：两个 product 能不能用同一个模块名

api-v0 §14.1 要求：
- `Package.swift` 提供 `MKCore` 和 `MKCoreFake` 两个 product，**模块名相同**；
- App 用两个 target 分别依赖它们，页面代码只写一种 `import`。

问题在于，SwiftPM 要求同一个包里的 target 名不能重复，而 Swift 的模块名通常就是 target 名。按目前的写法，这个要求可能做不到。

**已验证（2026-12-02）：能做到。** 做法和复现脚本见 api-v0 §14.1；A6 的智能体在 `/tmp/a6-swiftpm-module.*/` 里留有记录，编排者已在干净目录里重新运行通过：同一句 `import MKCore` 和 `coreVersion()`，两个 iOS 模拟器 App target 在一次 `xcodebuild` 里构建成功，分别链接到真实和 Fake 的实现。要点：
- 两个 product 共用同一个 Swift target `MKCore`；
- 真实版和 Fake 版的原生实现各是一个**不带头文件**的静态 XCFramework，各是一个二进制 target；
- 头文件和 modulemap 放在公共的 `systemLibrary` target 里。

要在**真实产物**上再验证一遍：
1. 用 UniFFI 生成的 `mkcore.swift`、`mkcoreFFI.h` 和 `mkcoreFFI.modulemap`（A8 合并后）代替探针里的 C 桩，保持上面的结构；
2. 同样用一个 Xcode 工程、两个 iOS target，确认能构建，并且两个 target 链接到不同的实现（例如检查产物里的标记字符串，或者两个产物的体积）；
3. 如果真实产物暴露出探针没有发现的问题，停下来报告，不要自行改变这个结构；
4. 0.1.0 只有 `MKCoreFake`，`MKCore`（真实版）的 product 等 B3f 完成后再加。验证用的真实版可以用同一个 Fake 库改名后代替，只用来检验包的结构。

### 3.2 iOS

1. 以 `scripts/build-ios-fake.sh` 为基础，构建 `MKCoreFake.xcframework`，包含 `aarch64-apple-ios` 和 `aarch64-apple-ios-sim` 两个切片，部署目标 iOS 27.0。打成 zip，计算 SwiftPM 需要的校验和（`swift package compute-checksum`）。
2. 生成的 `mkcore.swift` 放进 Swift target，和二进制 target 一起组成 product。
3. `Package.swift` 用 `binaryTarget(url:checksum:)` 指向 Release 附件。0.1.0 只有 `MKCoreFake`；`MKCore` 等真实实现完成后再加，现在不要放占位。

### 3.3 Android

1. 用 `cargo-ndk` 构建 `arm64-v8a` 和 `x86_64` 两个 ABI 的 `.so`，`minSdk 34`。NDK 和 `cargo-ndk` 的版本由你在 CI 上选定并锁定，写进交接说明，由编排者回填到 `docs/toolchain.md` §3。
2. 用 UniFFI 生成 Kotlin 绑定（依赖 JNA）。**直接使用原始生成的代码，不要引入任何修补脚本。** A8 合并后，原始绑定能直接编译；如果还是编译不过，停下来报告。`android/` 下的 Gradle 工程把 `.so` 和绑定打包成 AAR，发布为 `com.mineknowledge:core-fake:<版本>`。

### 3.4 `bindings/` 和接口变化检测（architecture.md §5.5 第 2 条）

1. 生成的 Swift 和 Kotlin 绑定提交在 `bindings/swift/` 和 `bindings/kotlin/`。写一个脚本来重新生成这些文件。
2. `ci.yml` 增加一步：重新生成绑定，和提交的版本比较，不一致就失败，提示运行脚本更新。
3. 发布时把这次的绑定和上一个 Release tag 的绑定做比较。出现删除或修改已有行的变化、但版本号没有按规则升级时，发布失败。
   - 版本规则：0.x 阶段，破坏性变化升小版本号；1.0 以后升大版本号（architecture.md §7.2）。
   - 这个检查只是启发式的，在脚本注释和交接说明里写清楚它能发现什么、不能发现什么。

### 3.5 发布流程（architecture.md §7.1）

1. 用 `workflow_dispatch` 触发，输入版本号，不要用推送 tag 触发。原因是 `Package.swift` 里的校验和必须在打 tag 之前写进去。
2. 顺序：
   1. 构建全部产物；
   2. 计算校验和；
   3. 提交 `Package.swift`；
   4. 打 tag `v<版本>`；
   5. 创建 GitHub Release，上传 zip 和每个 zip 的 SHA-256 文件；
   6. 发布 AAR。

   任何一步失败，后面的都不做。
3. 已经发布的版本不能覆盖：版本号对应的 tag 已经存在时，直接失败。
4. 调试符号（dSYM、未裁剪的 `.so`）作为同一个 Release 的附件上传。

### 3.6 产物体积

每次发布都记录下面这些数值，写进 Release 说明，超过阈值时流水线失败：
- 每个 zip 的大小；
- 每个 ABI 的 `.so` 大小；
- 把 XCFramework 链接进一个最小 Swift 程序后增加的体积，做法参考整合仓库的记录：约 3.5 MB。

阈值：
- Fake 版：每个切片或每个 ABI 链接后不超过 8 MB；
- 真实版：每个 ABI 不超过 20 MB（architecture.md §11）。真实版现在还没有，只在脚本里留好这个参数。

## 4. 先试发预发布版本

**正式发布 `0.1.0` 之前，必须先发一个预发布版本 `0.1.0-rc.1`**，并完成下面两项消费验证：

1. 新建一个空的 SwiftPM 工程，按 tag 依赖 `MKCoreFake`，在 iOS 模拟器上编译，调用 `coreVersion()`，返回 `"0.1.0"`。
2. 新建一个空的 Gradle 工程，依赖 `core-fake`，编译，并在 JVM 上通过 Kotlin 绑定调用 `coreVersion()`。如果 JVM 上加载不了 Android 的 `.so`，就改在 Android 模拟器上验证，并在交接说明里写明用的是哪种方式。

两项都通过后，把结果交给编排者。**正式的 `0.1.0` 由编排者确认后才能发布**，因为已发布的版本不能撤回。

## 5. 完成标准

| 检查 | 方法 |
|---|---|
| 预发布版本 | `0.1.0-rc.1` 的 Release 和 Maven 包都存在，§4 的两项消费验证都通过，附上运行记录 |
| 绑定检测 | 用一个改了导出签名的临时分支证明 CI 会失败，然后删掉这个分支 |
| 版本号检测 | 用一个不升版本号的破坏性改动，证明发布流程会失败（可以只跑到检查这一步） |
| 已有版本保护 | 用已经存在的版本号再触发一次发布，证明会失败 |
| 体积 | Release 说明里有体积表 |
| CI | `ci.yml` 原有的步骤仍然全部通过 |

## 6. 交接

除了 README 要求的内容，PR 描述里还要写：
- §3.1 的验证结论和最终做法；
- 选定的 NDK、`cargo-ndk`、JDK 和 Gradle 版本；
- 消费方需要的令牌配置，根据实际验证结果写，供更新 `docs/toolchain.md` §4；
- macOS runner 一次发布用了多少分钟。
