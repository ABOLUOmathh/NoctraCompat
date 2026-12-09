# NoctraCompat (iOS 16.0+ Compatibility Layer)

使用 GitHub Actions (`macos-15` + Xcode) 编译原生 `arm64-apple-ios16.0` Swift / SwiftUI / Observation 兼容动态库 `libiOS16Compat.dylib`，供本地修补脚本注入至需要降级适配 iOS 16.0+ 的应用包中。

## 云端编译流程

推送至 `main` 分支（或在 Actions 页面手动点击 `Run workflow`）后，工作流会自动编译并输出：
- `libiOS16Compat.dylib`（`arm64-apple-ios16.0`）
- `alias_report.txt`（符号真实现覆盖率报告）
- `build.log`（完整编译日志）
