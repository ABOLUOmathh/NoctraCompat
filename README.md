# NoctraCompat (iOS 16.0+ 通用兼容运行库)

使用 GitHub Actions (`macos-15-intel` + Xcode) 编译的通用 **`arm64-apple-ios16.0` 兼容动态库 `libiOS16Compat.dylib`**（覆盖 **iOS 16.0 / 16.0.2 ~ 16.6** 全系版本），用于为高版本 SDK 编译的 iOS 应用补齐缺失系统符号、运行时特性与框架接口。

## 核心兼容模块（共 12 个源码模块，覆盖 541 个目标符号）

| 层级 / 模块文件 | 核心能力 |
| :--- | :--- |
| **`Sources/CShim/core_shims.S`** | Swift 5.9+ `*2` 运行时变体尾跳转发、Swift 6 寄存器保留版 ARC（`_swift_retain_xN` / `_swift_release_xN`）、`Array` / `ContiguousArray<AnyObject>` 特化跳板、`__swift5_proto` 协议遵循注册、`Job`/`ExecutorJob` 零拷贝转换 |
| **`Sources/CShim/runtime.c`** | 运行时按需注入缺失 UIKit / AVFoundation（`AVSampleBufferDisplayLayer` 渲染器）/ `CAEDRMetadata` ObjC Selector、Witness Table 动态物化、iOS 16.0 缺失 `CoreMedia` 常量安全透传、`Accelerate` `$NEWLAPACK$ILP64` 转发、`libc++ std::to_chars(double)` 与诊断崩溃注释 |
| **`CompatSwiftUICore.swift` / `ScrollGesture.swift` / `Text.swift`** | `Text.foregroundStyle(_:)` / `fontDesign(_:)`、`onChange(of:initial:_:)`、`@frozen StrokeShapeView`、`LazyState`、`KeyframeAnimator` / `KeyframeTrack`、`PhaseAnimator`、`ScrollTransition` / `ScrollTargetBehavior`、`TextRenderer`、`VisualEffect`、`SensoryFeedback` 等 |
| **`CompatUIKit.swift`** | `UITraitOverrides`、`UITraitDefinition`、真实渲染版 `UIContentUnavailableConfiguration`、`UIView.animate(springDuration:...)`（`@noescape` ABI）、`UIAction(selectedImage:)` |
| **`CompatCloudKit.swift`** | 基于 iOS 16 原生 `CKDatabase.databaseChanges` 与 `recordZoneChanges` 实现的真实增量 `CKSyncEngine`（含 `CKServerChangeToken` 持久化与过期重试） |
| **`CompatObservation.swift`** | `@Observable` 宏依赖的 `ObservationRegistrar` 与 `Observable` 协议 |
| **`CompatTipKit.swift` / `CompatSymbols.swift`** | `Tip` / `Tips` / `TipUIPopoverViewController`、`SymbolEffect` 系列动画与配置类型 |
| **`CompatNetwork.swift` / `CompatFoundationConcurrency.swift`** | `ProxyConfiguration`、`URL(string:encodingInvalidCharacters:)`、`AsyncStream`/`AsyncThrowingStream.makeStream`、`SerialExecutor`、`TransferRepresentation.suggestedFileName` |

## 云端编译与自动发布

推送代码至 `main` 分支（`README.md` 与 `.gitignore` 变更除外）或在 GitHub Actions 页面手动触发 `workflow_dispatch` 后，工作流会自动编译（`-enable-library-evolution` + `make_aliases.py` 生成 `-alias_list` 精确导出 Apple 原生符号名），并产出到 Actions Artifact 与 **`latest-build` 预发布页**：
- `libiOS16Compat.dylib`（`@rpath/libiOS16Compat.dylib`，`arm64-apple-ios16.0`）
- `alias_report.txt`（符号真实现覆盖率报告）
- `aliases.txt`（链接器别名映射表）
- `build.log`（完整编译与完整性自检日志）
