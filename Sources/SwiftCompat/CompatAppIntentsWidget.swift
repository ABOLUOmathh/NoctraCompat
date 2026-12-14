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
            let entry = await pBox.value.snapshot(for: P.Intent(), in: cBox.value)
            cbBox.value(entry)
        }
    }

    func getTimeline(in context: TimelineProviderContext, completion: @escaping (Timeline<P.Entry>) -> Void) {
        let pBox = _CompatUncheckedSendable(provider)
        let cBox = _CompatUncheckedSendable(context)
        let cbBox = _CompatUncheckedSendable(completion)
        Task {
            let tl = await pBox.value.timeline(for: P.Intent(), in: cBox.value)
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
