import WidgetKit

// WidgetCenter.currentConfigurations()（iOS 17 的 async 版本）
// Muse 用原包名启动时会查询自己的小组件配置；原来只有占位符号，调用即终止进程。
// iOS 16 用 iOS 14 起就有的 getCurrentConfigurations(_:) 回调版本实现。
// 名字取类方法的分发 thunk（…FTj），编译器会同时生成 async 函数指针（…FTjTu），与应用的引用对上。
extension WidgetCenter {
    @_silgen_name("$s9WidgetKit0A6CenterC21currentConfigurationsSayAA0A4InfoVGyYaKFTj")
    public func _compatCurrentConfigurations() async throws -> [WidgetInfo] {
        try await withCheckedThrowingContinuation { continuation in
            getCurrentConfigurations { continuation.resume(with: $0) }
        }
    }
}
