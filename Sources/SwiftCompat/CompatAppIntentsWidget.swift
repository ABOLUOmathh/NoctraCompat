import Foundation
import SwiftUI
import AppIntents
import WidgetKit

// ============================================================================
// AppIntents + WidgetKit + _AppIntents_SwiftUI (iOS 17+) 兼容实现
//   - AudioPlaybackIntent / WidgetConfigurationIntent / DisplayRepresentation.Image.DisplayStyle
//   - Never : IntentResult 见证表预热辅助 + AppIntent.isDiscoverable
//   - AppIntentTimelineProvider / AppIntentRecommendation / AppIntentConfiguration -> StaticConfiguration
//   - Button(intent:label:) / WidgetConfiguration._contentMarginsDisabled()
// ============================================================================

extension AppIntent {
    public static var _c_isDiscoverable: Bool { true }
}

public protocol CompatAudioPlaybackIntent: SystemIntent {}

public struct CompatDisplayRepresentationImageDisplayStyle: Hashable, Sendable {
    public static var `default`: CompatDisplayRepresentationImageDisplayStyle {
        CompatDisplayRepresentationImageDisplayStyle()
    }

    public init() {}
}

extension DisplayRepresentation.Image {
    public init(
        _c_named name: String,
        isTemplate: Bool? = nil,
        displayStyle: CompatDisplayRepresentationImageDisplayStyle
    ) {
        self.init(named: name, isTemplate: isTemplate)
    }
}

public protocol CompatWidgetConfigurationIntent: AppIntent {
    associatedtype NeverResult = Never
}

extension CompatWidgetConfigurationIntent {
    public func perform() async throws -> Never {
        fatalError("WidgetConfigurationIntent.perform() cannot be executed directly.")
    }
}

public struct CompatNeverIntentResultBox: IntentResult {
    public typealias Value = Never
    public init() {}
    public var value: Never? { nil }
}

@_cdecl("ios16compat_prewarm_never_intent_result_wt")
public func ios16compat_prewarm_never_intent_result_wt() -> UnsafeRawPointer {
    let box: any IntentResult = CompatNeverIntentResultBox()
    return withUnsafeBytes(of: box) { buf in
        buf.load(fromByteOffset: 4 * MemoryLayout<Int>.size, as: UnsafeRawPointer.self)
    }
}

extension WidgetConfiguration {
    public func _c__contentMarginsDisabled() -> some WidgetConfiguration {
        self
    }
}

public struct CompatAppIntentRecommendation<Intent: CompatWidgetConfigurationIntent> {
    public var intent: Intent
    public var description: Text

    public init(intent: Intent, description: Text) {
        self.intent = intent
        self.description = description
    }
}

public protocol CompatAppIntentTimelineProvider {
    associatedtype Entry: TimelineEntry
    associatedtype Intent: CompatWidgetConfigurationIntent

    func placeholder(in context: TimelineProviderContext) -> Entry
    func snapshot(for configuration: Intent, in context: TimelineProviderContext) async -> Entry
    func timeline(for configuration: Intent, in context: TimelineProviderContext) async -> Timeline<Entry>
    func recommendations() -> [CompatAppIntentRecommendation<Intent>]
}

extension CompatAppIntentTimelineProvider {
    public func recommendations() -> [CompatAppIntentRecommendation<Intent>] {
        []
    }
}

private final class _CompatUncheckedSendable<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) {
        self.value = value
    }
}

// iOS 17 会在添加小组件时用实体查询的 defaultResult() 填好参数，并允许长按编辑。
// iOS 16 的 StaticConfiguration 两者都没有，因此在取画面前把仍为空的实体参数补成默认项；
// 应用没有给出默认项时，取建议列表的第一项。每次都重新查询，应用内改动预设后会跟随更新。
private protocol _CompatDefaultableValue {
    var _compatIsEmpty: Bool { get }
    static func _compatDefault() async -> Self?
}

extension Optional: _CompatDefaultableValue where Wrapped: AppEntity {
    fileprivate var _compatIsEmpty: Bool { if case .none = self { return true } else { return false } }

    fileprivate static func _compatDefault() async -> Wrapped?? {
        let query = Wrapped.defaultQuery
        if let value = await query.defaultResult(), let entity = (value as Any) as? Wrapped {
            return .some(.some(entity))
        }
        if let result = try? await query.suggestedEntities(),
           let entity = ((result as Any) as? [Wrapped])?.first {
            return .some(.some(entity))
        }
        return nil
    }
}

private protocol _CompatDefaultableParameter {
    func _compatFillDefault() async
}

extension IntentParameter: _CompatDefaultableParameter where Value: _CompatDefaultableValue {
    fileprivate func _compatFillDefault() async {
        guard wrappedValue._compatIsEmpty, let value = await Value._compatDefault() else { return }
        wrappedValue = value
    }
}

private func _compatMakeConfiguredIntent<I: AppIntent>(_ type: I.Type) async -> I {
    let intent = I()
    // IntentParameter 是引用类型，补值会直接作用于 intent
    for child in Mirror(reflecting: intent).children {
        if let parameter = child.value as? any _CompatDefaultableParameter {
            await parameter._compatFillDefault()
        }
    }
    return intent
}

private struct _CompatStaticBridgeProvider<P: CompatAppIntentTimelineProvider>: TimelineProvider {
    typealias Entry = P.Entry
    let provider: P

    func placeholder(in context: TimelineProviderContext) -> P.Entry {
        provider.placeholder(in: context)
    }

    func getSnapshot(in context: TimelineProviderContext, completion: @escaping (P.Entry) -> Void) {
        let pBox = _CompatUncheckedSendable(provider)
        let cBox = _CompatUncheckedSendable(context)
        let cbBox = _CompatUncheckedSendable(completion)
        Task {
            let intent = await _compatMakeConfiguredIntent(P.Intent.self)
            let entry = await pBox.value.snapshot(for: intent, in: cBox.value)
            cbBox.value(entry)
        }
    }

    func getTimeline(in context: TimelineProviderContext, completion: @escaping (Timeline<P.Entry>) -> Void) {
        let pBox = _CompatUncheckedSendable(provider)
        let cBox = _CompatUncheckedSendable(context)
        let cbBox = _CompatUncheckedSendable(completion)
        Task {
            let intent = await _compatMakeConfiguredIntent(P.Intent.self)
            let tl = await pBox.value.timeline(for: intent, in: cBox.value)
            cbBox.value(tl)
        }
    }
}

public struct CompatAppIntentConfiguration<Intent: CompatWidgetConfigurationIntent, Content: View>: WidgetConfiguration {
    private let _inner: StaticConfiguration<Content>

    public init<Provider: CompatAppIntentTimelineProvider>(
        kind: String,
        intent: Intent.Type,
        provider: Provider,
        @ViewBuilder content: @escaping (Provider.Entry) -> Content
    ) where Provider.Intent == Intent {
        self._inner = StaticConfiguration(
            kind: kind,
            provider: _CompatStaticBridgeProvider(provider: provider),
            content: content
        )
    }

    public var body: some WidgetConfiguration {
        _inner
    }
}

extension Button {
    public init<I: AppIntent>(_c_intent intent: I, @ViewBuilder label: () -> Label) {
        self.init(action: {
            Task {
                _ = try? await intent.perform()
            }
        }, label: label)
    }
}

// Surge 控制中心 / 小组件开关：Toggle(isOn:intent:)（iOS 17）——点按时执行意图
extension Toggle {
    public init<I: AppIntent>(_c_isOn isOn: Bool, intent: I, label: () -> Label) {
        self.init(isOn: Binding(get: { isOn }, set: { _ in
            Task { _ = try? await intent.perform() }
        }), label: label)
    }
}

extension Toggle where Label == Text {
    public init<S: StringProtocol, I: AppIntent>(_ title: S, _c_isOn isOn: Bool, intent: I) {
        self.init(title, isOn: Binding(get: { isOn }, set: { _ in
            Task { _ = try? await intent.perform() }
        }))
    }
}
