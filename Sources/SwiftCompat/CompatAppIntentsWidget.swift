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
// 多槽位（打包时 --widget-slots N）：小组件扩展被复制成 N 份，Info.plist 写入 CompatWidgetSlot=0…N-1。
// 第 k 份里每个 AppIntentConfiguration 固定取建议列表第 k 项，没有第 k 项的尺寸从添加列表隐藏，
// 名称后加预设名。这样 iOS 16 虽然不能长按编辑，也能在添加时挑选不同预设。
enum CompatWidgetSlot {
    static let index: Int? = {
        let v = Bundle.main.object(forInfoDictionaryKey: "CompatWidgetSlot")
        if let n = v as? Int { return n }
        if let s = v as? String { return Int(s) }
        return nil
    }()

    struct Info { var available: Bool; var title: String? }
    // 同一 Widget.body 里先构造 AppIntentConfiguration，再依次套修饰，因此记录最近一次的结果即可
    static var last: Info?
    private static var cache: [ObjectIdentifier: Info] = [:]
    private static let lock = NSLock()

    static func info<I: AppIntent>(for type: I.Type, slot: Int) -> Info {
        let key = ObjectIdentifier(type)
        lock.lock(); if let c = cache[key] { lock.unlock(); return c }; lock.unlock()
        let box = _CompatUncheckedSendable(_CompatInfoBox())
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let intent = I()
            for child in Mirror(reflecting: intent).children {
                if let p = child.value as? any _CompatDefaultableParameter,
                   let r = await p._compatSlotProbe(slot) {
                    box.value.info = r
                    break
                }
            }
            sem.signal()
        }
        // 查询若被主线程卡住则超时，按“可用、无名称”处理，不影响小组件本身
        let result: Info
        if sem.wait(timeout: .now() + 2) == .timedOut {
            result = Info(available: true, title: nil)
        } else {
            result = box.value.info ?? Info(available: true, title: nil)
            lock.lock(); cache[key] = result; lock.unlock()
        }
        return result
    }
}

private final class _CompatInfoBox { var info: CompatWidgetSlot.Info? }

private protocol _CompatDefaultableValue {
    var _compatIsEmpty: Bool { get }
    static func _compatDefault() async -> Self?
    static func _compatSlotProbe(_ slot: Int) async -> CompatWidgetSlot.Info?
}

extension Optional: _CompatDefaultableValue where Wrapped: AppEntity {
    fileprivate var _compatIsEmpty: Bool { if case .none = self { return true } else { return false } }

    private static func _compatSuggested() async -> [Wrapped]? {
        guard let result = try? await Wrapped.defaultQuery.suggestedEntities() else { return nil }
        return (result as Any) as? [Wrapped]
    }

    fileprivate static func _compatDefault() async -> Wrapped?? {
        if let slot = CompatWidgetSlot.index, let list = await _compatSuggested(), slot < list.count {
            return .some(.some(list[slot]))
        }
        let query = Wrapped.defaultQuery
        if let value = await query.defaultResult(), let entity = (value as Any) as? Wrapped {
            return .some(.some(entity))
        }
        if let entity = await _compatSuggested()?.first {
            return .some(.some(entity))
        }
        return nil
    }

    fileprivate static func _compatSlotProbe(_ slot: Int) async -> CompatWidgetSlot.Info? {
        guard let list = await _compatSuggested() else { return nil }
        guard slot < list.count else { return CompatWidgetSlot.Info(available: false, title: nil) }
        let title = String(localized: list[slot].displayRepresentation.title)
        return CompatWidgetSlot.Info(available: true, title: title.isEmpty ? nil : title)
    }
}

private protocol _CompatDefaultableParameter {
    func _compatFillDefault() async
    func _compatSlotProbe(_ slot: Int) async -> CompatWidgetSlot.Info?
}

extension IntentParameter: _CompatDefaultableParameter where Value: _CompatDefaultableValue {
    fileprivate func _compatFillDefault() async {
        guard wrappedValue._compatIsEmpty, let value = await Value._compatDefault() else { return }
        wrappedValue = value
    }

    fileprivate func _compatSlotProbe(_ slot: Int) async -> CompatWidgetSlot.Info? {
        await Value._compatSlotProbe(slot)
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
        if let slot = CompatWidgetSlot.index {
            CompatWidgetSlot.last = CompatWidgetSlot.info(for: Intent.self, slot: slot)
        }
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

// 打包工具把原生 supportedFamilies / configurationDisplayName 原地改名指向这两个实现（仅 Rex 打包时启用）。
// 非多槽位时行为与原生相同。
extension WidgetConfiguration {
    public func _ws(_ families: [WidgetFamily]) -> some WidgetConfiguration {
        let hide = CompatWidgetSlot.index != nil && CompatWidgetSlot.last?.available == false
        return self.supportedFamilies(hide ? [] : families)
    }

    // WidgetKit 要把名称存成固定字符串，拼接的 Text 会触发断言（WS6 实测 6 次闪退），
    // 因此仍走原生的 LocalizedStringKey 版本：取出原键的译文，拼上预设名后作为新键传入（表里查不到即原样显示）。
    public func _wd(_ key: LocalizedStringKey) -> some WidgetConfiguration {
        guard CompatWidgetSlot.index != nil, let t = CompatWidgetSlot.last?.title else {
            return self.configurationDisplayName(key)
        }
        var base = ""
        if let raw = Mirror(reflecting: key).children.first(where: { $0.label == "key" })?.value as? String {
            base = Bundle.main.localizedString(forKey: raw, value: raw, table: nil)
        }
        return self.configurationDisplayName(LocalizedStringKey(base.isEmpty ? t : base + " · " + t))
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
