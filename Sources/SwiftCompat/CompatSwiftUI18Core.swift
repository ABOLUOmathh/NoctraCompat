import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// ============================================================================
// SwiftUI iOS 17/18 接口（场景、环境、资源、无障碍、弹窗、工具栏等）-> iOS 16.0+
// 返回具体系统类型的接口直接以系统符号名导出；返回 some 的接口由别名脚本按名称匹配。
// ============================================================================

// MARK: 场景

extension WindowGroup {
    @_silgen_name("$s7SwiftUI11WindowGroupV2id5title11lazyContentACyxGSSSg_AA4TextVSgxyctcfC")
    public static func _compatInit(id: String?, title: Text?, lazyContent: @escaping () -> Content) -> WindowGroup<Content> {
        switch (id, title) {
        case let (id?, title?): return WindowGroup(title, id: id, content: lazyContent)
        case let (id?, nil): return WindowGroup(id: id, content: lazyContent)
        case let (nil, title?): return WindowGroup(title, content: lazyContent)
        default: return WindowGroup(content: lazyContent)
        }
    }
}

// MARK: 环境中的 @Observable 对象

struct CompatObjectID<T: AnyObject>: Hashable {}

private struct CompatObjectKey<T: AnyObject>: EnvironmentKey {
    static var defaultValue: T? { nil }
}

extension EnvironmentValues {
    subscript<T: AnyObject>(compatObject id: CompatObjectID<T>) -> T? {
        get { self[CompatObjectKey<T>.self] }
        set { self[CompatObjectKey<T>.self] = newValue }
    }

    subscript<T: AnyObject>(compatRequired id: CompatObjectID<T>) -> T {
        guard let value = self[CompatObjectKey<T>.self] else {
            fatalError("No Observable object of type \(T.self) found. A View.environment(_:) for \(T.self) may be missing as an ancestor of this view.")
        }
        return value
    }
}

extension Environment {
    @_silgen_name("$s7SwiftUI11EnvironmentVyACyxGxmcRlzC11Observation10ObservableRzlufC")
    public static func _compatRequired(_ type: Value.Type) -> Environment<Value> where Value: AnyObject, Value: CompatObservable {
        Environment(\EnvironmentValues.[compatRequired: CompatObjectID<Value>()])
    }

    @_silgen_name("$s7SwiftUI11EnvironmentVyACyqd__SgGqd__mcADRszRld__C11Observation10ObservableRd__lufC")
    public static func _compatOptional<T: AnyObject>(_ type: T.Type) -> Environment<T?> where Value == T?, T: CompatObservable {
        Environment<T?>(\EnvironmentValues.[compatObject: CompatObjectID<T>()])
    }
}

extension View {
    public func _c_environment<T: AnyObject>(_ object: T?) -> some View where T: CompatObservable {
        self.environment(\EnvironmentValues.[compatObject: CompatObjectID<T>()], object)
    }
}

extension CompatBindable where Value: AnyObject, Value: CompatObservable {
    @_silgen_name("$s7SwiftUI8BindableVAARlzC11Observation10ObservableRzlEyACyxGxcfC")
    public static func _compatInit(_ value: Value) -> CompatBindable<Value> { CompatBindable(wrappedValue: value) }
}

// MARK: 其他环境值

private struct CompatAppearsActiveKey: EnvironmentKey { static var defaultValue: Bool { true } }
private struct CompatNavIndicatorKey: EnvironmentKey { static var defaultValue: Visibility { .automatic } }
private struct CompatDynamicRangeKey: EnvironmentKey { static var defaultValue: CompatImageDynamicRange? { nil } }
private struct CompatProminenceKey: EnvironmentKey { static var defaultValue: CompatBackgroundProminence { .standard } }

public struct CompatImageDynamicRange: Hashable, Sendable {
    let raw: Int
    public static var standard: CompatImageDynamicRange { .init(raw: 0) }
    public static var constrainedHigh: CompatImageDynamicRange { .init(raw: 1) }
    public static var high: CompatImageDynamicRange { .init(raw: 2) }
}

public struct CompatBackgroundProminence: Hashable, Sendable {
    let raw: Int
    public static var standard: CompatBackgroundProminence { .init(raw: 0) }
    public static var increased: CompatBackgroundProminence { .init(raw: 1) }
}

extension EnvironmentValues {
    public var _c_appearsActive: Bool {
        get { self[CompatAppearsActiveKey.self] }
        set { self[CompatAppearsActiveKey.self] = newValue }
    }
    public var _c_navigationIndicatorVisibility: Visibility {
        get { self[CompatNavIndicatorKey.self] }
        set { self[CompatNavIndicatorKey.self] = newValue }
    }
    public var _c_allowedDynamicRange: CompatImageDynamicRange? {
        get { self[CompatDynamicRangeKey.self] }
        set { self[CompatDynamicRangeKey.self] = newValue }
    }
    public var _c_backgroundProminence: CompatBackgroundProminence {
        get { self[CompatProminenceKey.self] }
        set { self[CompatProminenceKey.self] = newValue }
    }
    public subscript<K: CompatUITraitBridgedEnvironmentKey>(_ key: K.Type) -> K.Value {
        get { _compatGet(K.self) }
        set { _compatSet(K.self, newValue) }
    }

    private func _compatGet<K: EnvironmentKey>(_ key: K.Type) -> K.Value { self[key] }
    private mutating func _compatSet<K: EnvironmentKey>(_ key: K.Type, _ value: K.Value) { self[key] = value }
}

public protocol CompatUITraitBridgedEnvironmentKey: EnvironmentKey {
    static func read(from traitCollection: UITraitCollection) -> Value
    static func write(to mutableTraits: inout any CompatUIMutableTraits, value: Value)
}

// MARK: Transaction

public protocol CompatTransactionKey {
    associatedtype Value
    static var defaultValue: Value { get }
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool
}

extension CompatTransactionKey {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { false }
}

extension CompatTransactionKey where Value: Equatable {
    public static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

extension Transaction {
    /// iOS 16 的 Transaction 不能携带自定义值，读取时返回默认值
    public subscript<K: CompatTransactionKey>(_ key: K.Type) -> K.Value {
        get { K.defaultValue }
        set {}
    }

    public mutating func _c_addAnimationCompletion(
        criteria: CompatAnimationCompletionCriteria = .logicallyComplete, _ completion: @escaping () -> Void
    ) {
        let delay: TimeInterval = animation == nil || disablesAnimations ? 0 : 0.35
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: completion)
    }
}

public struct Compat_ValueTransactionModifier<Value: Equatable>: ViewModifier {
    public var value: Value
    public var transform: (inout Transaction) -> Void
    public init(value: Value, transform: @escaping (inout Transaction) -> Void) {
        self.value = value
        self.transform = transform
    }
    @ViewBuilder
    public func body(content: Content) -> some View {
        if CompatABSwitch.valueTransaction { content } else { content.transaction(transform) }
    }
}

extension View {
    public func _c_transaction<V: View>(
        _ transform: @escaping (inout Transaction) -> Void,
        @ViewBuilder body: (CompatPlaceholderContentView<Self>) -> V
    ) -> some View {
        body(CompatPlaceholderContentView(self)).transaction(transform)
    }
}

// MARK: 资源

public struct CompatColorResource: Hashable, @unchecked Sendable {
    let name: String
    let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}

public struct CompatImageResource: Hashable, @unchecked Sendable {
    let name: String
    let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}

extension Color {
    @_silgen_name("$s7SwiftUI5ColorVyAC21DeveloperToolsSupport0C8ResourceVcfC")
    public static func _compatInit(_ resource: CompatColorResource) -> Color { Color(resource.name, bundle: resource.bundle) }

    @_silgen_name("$s7SwiftUI5ColorVyA2C8ResolvedVcfC")
    public static func _compatInit(_ resolved: CompatColorResolved) -> Color {
        Color(.sRGBLinear, red: Double(resolved.linearRed), green: Double(resolved.linearGreen),
              blue: Double(resolved.linearBlue), opacity: Double(resolved.opacity))
    }

    /// 动态颜色：随深浅色变化重新混合
    static func _compatMix(_ a: Color, _ b: Color, _ fraction: Double) -> Color {
        let t = CGFloat(Swift.max(0, Swift.min(1, fraction)))
        let ua = UIColor(a), ub = UIColor(b)
        return Color(uiColor: UIColor { traits in
            var x = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0)), y = x
            ua.resolvedColor(with: traits).getRed(&x.0, green: &x.1, blue: &x.2, alpha: &x.3)
            ub.resolvedColor(with: traits).getRed(&y.0, green: &y.1, blue: &y.2, alpha: &y.3)
            return UIColor(red: x.0 + (y.0 - x.0) * t, green: x.1 + (y.1 - x.1) * t,
                           blue: x.2 + (y.2 - x.2) * t, alpha: x.3 + (y.3 - x.3) * t)
        })
    }
}

@available(iOS 17.0, *)
extension Color {
    @_silgen_name("$s7SwiftUI5ColorV3mix4with2by2inA2C_SdAA8GradientV0C5SpaceVtF")
    public func _compatMix(with other: Color, by fraction: Double, in space: Gradient.ColorSpace) -> Color {
        Color._compatMix(self, other, fraction)
    }
}

extension Image {
    @_silgen_name("$s7SwiftUI5ImageVyAC21DeveloperToolsSupport0C8ResourceVcfC")
    public static func _compatInit(_ resource: CompatImageResource) -> Image { Image(resource.name, bundle: resource.bundle) }
}

extension UIColor {
    @_silgen_name("$sSo7UIColorC5UIKitE8resourceAB21DeveloperToolsSupport13ColorResourceV_tcfC")
    public static func _compatInit(resource: CompatColorResource) -> UIColor {
        UIColor(named: resource.name, in: resource.bundle, compatibleWith: nil) ?? .clear
    }
}

extension UIImage {
    @_silgen_name("$sSo7UIImageC5UIKitE8resourceAB21DeveloperToolsSupport13ImageResourceV_tcfC")
    public static func _compatInit(resource: CompatImageResource) -> UIImage {
        let image = UIImage(named: resource.name, in: resource.bundle, compatibleWith: nil) ?? UIImage()
        // 符号图按模板处理（UIKit 对符号的默认做法）。iOS 16 的 SwiftUI 用 Image(uiImage:) 包“自动”模式的符号时按原色绘制，
        // 符号原色是黑色：ChatGPT 定时任务/资料空间/自定义/探索等页导航栏的菜单图标在深色背景上看不见。
        // 应用需要原色时会自己再调 withRenderingMode(.alwaysOriginal)，不受影响。
        if image.isSymbolImage && image.renderingMode == .automatic && !CompatSwitch.off("symboltpl") {
            return image.withRenderingMode(.alwaysTemplate)
        }
        return image
    }
}

// MARK: 无障碍（isEnabled 版本）

extension View {
    public func _c_accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    public func _c_accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    public func _c_accessibilityValue(_ value: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    public func _c_accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(value) : accessibilityAddTraits([])
    }
    public func _c_accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    public func _c_accessibilityIdentifier(_ id: String, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityIdentifier(id) : accessibilityAddTraits([])
    }
    public func _c_accessibilityHidden(_ hidden: Bool, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHidden(hidden) : accessibilityAddTraits([])
    }
    public func _c_accessibilityLabel<V: View>(@ViewBuilder content: (CompatPlaceholderContentView<Self>) -> V) -> some View {
        self
    }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func _c_accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityLabel(label) : self
    }
    public func _c_accessibilityValue(_ value: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(value) : self
    }
    public func _c_accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(value) : self
    }
    public func _c_accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHint(hint) : self
    }
}

// MARK: 弹窗

public struct CompatPresentationAdaptation: Sendable {
    let raw: Int
    public static var automatic: Self { .init(raw: 0) }
    public static var none: Self { .init(raw: 1) }
    public static var popover: Self { .init(raw: 2) }
    public static var sheet: Self { .init(raw: 3) }
    public static var fullScreenCover: Self { .init(raw: 4) }
}

public struct CompatPresentationBackgroundInteraction: Sendable {
    let raw: Int
    public static var automatic: Self { .init(raw: 0) }
    public static var enabled: Self { .init(raw: 1) }
    public static func enabled(upThrough detent: PresentationDetent) -> Self { .init(raw: 1) }
    public static var disabled: Self { .init(raw: 2) }
}

public struct CompatPresentationContentInteraction: Equatable, Sendable {
    let raw: Int
    public static var automatic: Self { .init(raw: 0) }
    public static var resizes: Self { .init(raw: 1) }
    public static var scrolls: Self { .init(raw: 2) }
}

public struct CompatPresentationSizingRoot {}
public struct CompatPresentationSizingContext {}

public protocol CompatPresentationSizing {
    func proposedSize(for root: CompatPresentationSizingRoot, context: CompatPresentationSizingContext) -> ProposedViewSize
}

public struct CompatFormPresentationSizing: CompatPresentationSizing {
    public init() {}
    public func proposedSize(for root: CompatPresentationSizingRoot, context: CompatPresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct CompatPagePresentationSizing: CompatPresentationSizing {
    public init() {}
    public func proposedSize(for root: CompatPresentationSizingRoot, context: CompatPresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct CompatFittedPresentationSizing: CompatPresentationSizing {
    public init() {}
    public func proposedSize(for root: CompatPresentationSizingRoot, context: CompatPresentationSizingContext) -> ProposedViewSize { .unspecified }
}

extension CompatPresentationSizing {
    public func fitted(horizontal: Bool, vertical: Bool) -> some CompatPresentationSizing { self }
}
extension CompatPresentationSizing where Self == CompatFormPresentationSizing { public static var form: Self { .init() } }
extension CompatPresentationSizing where Self == CompatPagePresentationSizing { public static var page: Self { .init() } }
extension CompatPresentationSizing where Self == CompatFittedPresentationSizing { public static var fitted: Self { .init() } }

extension View {
    public func _c_presentationBackgroundInteraction(_ interaction: CompatPresentationBackgroundInteraction) -> some View { self }
    public func _c_presentationCompactAdaptation(_ adaptation: CompatPresentationAdaptation) -> some View { self }
    public func _c_presentationCompactAdaptation(
        horizontal: CompatPresentationAdaptation, vertical: CompatPresentationAdaptation
    ) -> some View { self }
    public func _c_presentationContentInteraction(_ behavior: CompatPresentationContentInteraction) -> some View { self }
    public func _c_presentationSizing<S: CompatPresentationSizing>(_ sizing: S) -> some View { self }

    public func _c_popover<C: View>(
        isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor, @ViewBuilder content: @escaping () -> C
    ) -> some View {
        // 排查：popoverconst = 保留弹出框但永不显示（返回类型必须保持不变，App 依赖它）
        let binding = CompatSwitch.off("popoverconst") ? .constant(false) : isPresented
        return self.popover(isPresented: binding, attachmentAnchor: attachmentAnchor, arrowEdge: .top, content: content)
    }
    public func _c_popover<Item: Identifiable, C: View>(
        item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor, @ViewBuilder content: @escaping (Item) -> C
    ) -> some View {
        self.popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: .top, content: content)
    }

    public func _c_fileExporter<D: FileDocument>(
        isPresented: Binding<Bool>, document: D?, contentTypes: [UTType], defaultFilename: String?,
        onCompletion: @escaping (Result<URL, any Error>) -> Void, onCancellation: @escaping () -> Void
    ) -> some View {
        self.fileExporter(isPresented: isPresented, document: document, contentType: contentTypes.first ?? .data,
                          defaultFilename: defaultFilename, onCompletion: onCompletion)
    }
}

// MARK: 工具栏与导航

public struct CompatToolbarTitleDisplayMode: Sendable {
    let raw: Int
    public static var automatic: Self { .init(raw: 0) }
    public static var large: Self { .init(raw: 1) }
    public static var inlineLarge: Self { .init(raw: 2) }
    public static var inline: Self { .init(raw: 3) }
}

public struct CompatToolbarDefaultItemKind: Sendable {
    let raw: Int
    public static var sidebarToggle: Self { .init(raw: 0) }
    public static var title: Self { .init(raw: 1) }
}

public protocol CompatNavigationTransition {}
public struct CompatZoomNavigationTransition: CompatNavigationTransition {}
extension CompatNavigationTransition where Self == CompatZoomNavigationTransition {
    public static func zoom<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID) -> CompatZoomNavigationTransition { .init() }
}

public protocol CompatMatchedTransitionSourceConfiguration {}
public struct CompatEmptyMatchedTransitionSourceConfiguration: CompatMatchedTransitionSourceConfiguration {}
extension CompatMatchedTransitionSourceConfiguration {
    public func clipShape(_ shape: RoundedRectangle) -> some CompatMatchedTransitionSourceConfiguration { self }
}

extension View {
    public func _c_toolbarTitleDisplayMode(_ mode: CompatToolbarTitleDisplayMode) -> some View {
        // 排查开关（只换参数，不改返回类型）：titleauto = 一律 automatic，titlelarge = 一律 large
        let mapped: NavigationBarItem.TitleDisplayMode = mode.raw == 0 ? .automatic : (mode.raw == 1 ? .large : .inline)
        let chosen: NavigationBarItem.TitleDisplayMode = CompatSwitch.off("titleauto") ? .automatic : (CompatSwitch.off("titlelarge") ? .large : mapped)
        CompatSwitch.noteOnce("titlemode raw=\(mode.raw)")
        return self.navigationBarTitleDisplayMode(chosen)
    }
    public func _c_toolbar(removing kind: CompatToolbarDefaultItemKind?) -> some View { self }
    public func _c_toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        let first = bars.first ?? .automatic
        return self.toolbar(visibility, for: first)
            .toolbar(visibility, for: bars.count > 1 ? bars[1] : first)
            .toolbar(visibility, for: bars.count > 2 ? bars[2] : first)
    }
    public func _c_toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        let first = bars.first ?? .automatic
        return self.toolbarBackground(visibility, for: first)
            .toolbarBackground(visibility, for: bars.count > 1 ? bars[1] : first)
    }
    public func _c_navigationTransition<T: CompatNavigationTransition>(_ style: T) -> some View { self }
    public func _c_matchedTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View { self }
    public func _c_matchedTransitionSource<ID: Hashable, C: CompatMatchedTransitionSourceConfiguration>(
        id: ID, in namespace: Namespace.ID, configuration: (CompatEmptyMatchedTransitionSourceConfiguration) -> C
    ) -> some View { self }
    public func _c_searchable(
        text: Binding<String>, isPresented: Binding<Bool>, placement: SearchFieldPlacement, prompt: Text?
    ) -> some View {
        self.searchable(text: text, placement: placement, prompt: prompt)
    }
}

extension CompatContainerBackgroundPlacement {
    public static var navigation: CompatContainerBackgroundPlacement { CompatContainerBackgroundPlacement() }
}

// MARK: 文字与输入

public protocol CompatTextEditorStyle {}
public struct CompatPlainTextEditorStyle: CompatTextEditorStyle { public init() {} }

public struct CompatTypesettingLanguage: Sendable {
    let language: Locale.Language?
    public static var automatic: Self { .init(language: nil) }
    public static func explicit(_ language: Locale.Language) -> Self { .init(language: language) }
}

public struct CompatTextSelection: Equatable {
    public enum Indices: Equatable {
        case selection(Range<String.Index>)
        case multiSelection(CompatRangeSet<String.Index>)
        public static func == (l: Indices, r: Indices) -> Bool {
            switch (l, r) {
            case let (.selection(a), .selection(b)): return a == b
            case let (.multiSelection(a), .multiSelection(b)): return a._c__ranges.elementsEqual(b._c__ranges)
            default: return false
            }
        }
    }
    public var indices: Indices
    public init(range: Range<String.Index>) { indices = .selection(range) }
    public init(insertionPoint: String.Index) { indices = .selection(insertionPoint..<insertionPoint) }
    public var isInsertion: Bool {
        if case .selection(let r) = indices { return r.isEmpty }
        return false
    }
}

extension TextField where Label == Text {
    @_silgen_name("$s7SwiftUI9TextFieldVA2A0C0VRszrlE_4text9selection6prompt4axisACyAEGqd___AA7BindingVySSGALyAA0C9SelectionVSgGAESgAA4AxisOSgtcSyRd__lufC")
    public static func _compatInit<S: StringProtocol>(
        _ title: S, text: Binding<String>, selection: Binding<CompatTextSelection?>, prompt: Text?, axis: Axis?
    ) -> TextField<Text> {
        if let axis { return TextField(title, text: text, prompt: prompt, axis: axis) }
        return TextField(title, text: text, prompt: prompt)
    }
}

extension Text {
    public func _c_typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> Text { self }
}

public struct CompatKeyPress {
    public struct Phases: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static var down: Phases { Phases(rawValue: 1) }
        public static var `repeat`: Phases { Phases(rawValue: 2) }
        public static var up: Phases { Phases(rawValue: 4) }
        public static var all: Phases { Phases(rawValue: 7) }
    }
    public enum Result: Sendable {
        case handled
        case ignored
    }
    public var phase: Phases
    public var key: KeyEquivalent
    public var characters: String
    public var modifiers: EventModifiers
}

/// 与系统 KeyEquivalent 布局相同（仅一个 Character），为其提供 iOS 17 才有的 Hashable 实现
@frozen
public struct CompatKeyEquivalentBox: Hashable {
    var character: Character
}

extension View {
    public func _c_onKeyPress(_ key: KeyEquivalent, action: @escaping () -> CompatKeyPress.Result) -> some View { self }
    public func _c_onKeyPress(
        phases: CompatKeyPress.Phases, action: @escaping (CompatKeyPress) -> CompatKeyPress.Result
    ) -> some View { self }
    public func _c_textEditorStyle<S: CompatTextEditorStyle>(_ style: S) -> some View {
        self.scrollContentBackground(style is CompatPlainTextEditorStyle ? .hidden : .automatic)
    }
    public func _c_typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> some View { self }
    public func _c_typesettingLanguage(_ language: CompatTypesettingLanguage, isEnabled: Bool = true) -> some View { self }
}

@available(iOS 17.0, *)
extension View {
    public func _c_onKeyPress(
        keys: Set<KeyEquivalent>, phases: CompatKeyPress.Phases, action: @escaping (CompatKeyPress) -> CompatKeyPress.Result
    ) -> some View { self }
}

// MARK: 其他外观修饰

public struct CompatMenuActionDismissBehavior: Equatable, Sendable {
    let raw: Int
    public static var automatic: Self { .init(raw: 0) }
    public static var enabled: Self { .init(raw: 1) }
    public static var disabled: Self { .init(raw: 2) }
}

public protocol CompatCustomHoverEffect {}
public struct CompatAutomaticHoverEffect: CompatCustomHoverEffect { public init() {} }
extension CompatCustomHoverEffect where Self == CompatAutomaticHoverEffect {
    public static var automatic: CompatAutomaticHoverEffect { .init() }
}

public enum CompatLayoutDirectionBehavior: Hashable, Sendable {
    case fixed
    case mirrors(in: LayoutDirection)
    public static var mirrors: CompatLayoutDirectionBehavior { .mirrors(in: .rightToLeft) }
}

public struct Compat_LayoutDirectionBehaviorEffect: ViewModifier {
    public var behavior: CompatLayoutDirectionBehavior
    public init(behavior: CompatLayoutDirectionBehavior) { self.behavior = behavior }
    public func body(content: Content) -> some View { content }
}

public struct CompatSafeAreaPaddingModifier: ViewModifier {
    public var edges: Edge.Set
    public var insets: EdgeInsets?
    public init(edges: Edge.Set = .all, insets: EdgeInsets?) {
        self.edges = edges
        self.insets = insets
    }
    @ViewBuilder
    public func body(content: Content) -> some View {
        if CompatABSwitch.contentMargins {
            content
        } else {
            padded(content)
        }
    }
    private func padded(_ content: Content) -> some View {
        let i = insets ?? EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        return content
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: edges.contains(.top) ? i.top : 0) }
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: edges.contains(.bottom) ? i.bottom : 0) }
            .safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: edges.contains(.leading) ? i.leading : 0) }
            .safeAreaInset(edge: .trailing, spacing: 0) { Color.clear.frame(width: edges.contains(.trailing) ? i.trailing : 0) }
    }
}

extension View {
    public func _c_menuActionDismissBehavior(_ behavior: CompatMenuActionDismissBehavior) -> some View { self }
    public func _c_hoverEffect<E: CompatCustomHoverEffect>(_ effect: E, isEnabled: Bool = true) -> some View { self }
    public func _c_focusEffectDisabled(_ disabled: Bool = true) -> some View { self }
    @ViewBuilder
    public func _c_labelsVisibility(_ visibility: Visibility) -> some View {
        if visibility == .hidden { self.labelsHidden() } else { self }
    }
    public func _c_sensoryFeedback<T: Equatable>(
        trigger: T, _ feedback: @escaping (_ oldValue: T, _ newValue: T) -> CompatSensoryFeedback?
    ) -> some View {
        self.modifier(CompatOnChange2Modifier(value: trigger, initial: false) { old, new in
            feedback(old, new)?.triggerFeedback()
        })
    }
}

extension CompatSensoryFeedback {
    public struct Flexibility: Equatable, Sendable {
        let raw: Int
        public static var rigid: Flexibility { .init(raw: 0) }
        public static var solid: Flexibility { .init(raw: 1) }
        public static var soft: Flexibility { .init(raw: 2) }
    }
    public static var selection: CompatSensoryFeedback { .impact(weight: .light, intensity: 0.6) }
    public static func impact(flexibility: Flexibility, intensity: Double = 1.0) -> CompatSensoryFeedback {
        .impact(weight: flexibility.raw == 2 ? .light : .medium, intensity: intensity)
    }
}

extension ButtonBorderShape {
    public static var _c_circle: ButtonBorderShape { .capsule }
}

/// iOS 17 起 ButtonBorderShape 本身就是 Shape（如 .clipShape(.buttonBorder)），iOS 16 没有这项一致性。
/// 这里用只有一个 ButtonBorderShape 字段（内存布局与它相同）的类型实现 Shape，
/// 别名脚本把系统的“ButtonBorderShape : Shape”一致性描述符指向它（见 make_aliases.py 的 EXPLICIT_PAIRS）。
public struct CompatButtonBorderShapeAsShape: Shape {
    let raw: ButtonBorderShape

    public func path(in rect: CGRect) -> Path {
        if raw == .capsule {
            return Capsule(style: .continuous).path(in: rect)
        }
        var radius: CGFloat? = nil
        if raw != .roundedRectangle && raw != .automatic {
            radius = compatFirstCGFloat(raw, depth: 0)
        }
        let r = radius ?? min(8, min(rect.width, rect.height) / 2)
        return RoundedRectangle(cornerRadius: r, style: .continuous).path(in: rect)
    }
}

private func compatFirstCGFloat(_ v: Any, depth: Int) -> CGFloat? {
    if let f = v as? CGFloat { return f }
    if let d = v as? Double { return CGFloat(d) }
    guard depth < 4 else { return nil }
    for c in Mirror(reflecting: v).children {
        if let f = compatFirstCGFloat(c.value, depth: depth + 1) { return f }
    }
    return nil
}

extension Shape where Self == ButtonBorderShape {
    public static var _c_buttonBorder: ButtonBorderShape { .automatic }
}

/// iOS 18 的 .tabViewStyle(.tabBarOnly)。iOS 16 iPhone 上的默认样式本来就是底部标签栏，
/// 这里把建视图的工作转给 DefaultTabViewStyle：两种样式都是空结构体，_TabViewValue 的内存布局相同。
/// 应用直接引用它的 TabViewStyle 见证表（WP），由 runtime.c 在加载时用下面导出的真实见证表填好。
public struct CompatTabBarOnlyTabViewStyle: TabViewStyle {
    public init() {}

    public static func _makeView<S: Hashable>(value: _GraphValue<_TabViewValue<CompatTabBarOnlyTabViewStyle, S>>, inputs: _ViewInputs) -> _ViewOutputs {
        DefaultTabViewStyle._makeView(value: unsafeBitCast(value, to: _GraphValue<_TabViewValue<DefaultTabViewStyle, S>>.self), inputs: inputs)
    }

    public static func _makeViewList<S: Hashable>(value: _GraphValue<_TabViewValue<CompatTabBarOnlyTabViewStyle, S>>, inputs: _ViewListInputs) -> _ViewListOutputs {
        DefaultTabViewStyle._makeViewList(value: unsafeBitCast(value, to: _GraphValue<_TabViewValue<DefaultTabViewStyle, S>>.self), inputs: inputs)
    }
}

// iOS 17 的 .fill 填充样式与 .secondary/.tertiary/.quaternary 层级修饰、Shape.subtracting(_:)。
// 应用里这些值由内联代码直接按字段构造（@frozen），所以字段顺序与系统声明保持一致；
// 类型名里引用到它们时，没有这些类型会在 iOS 16 上解析失败闪退（与 TabBarOnly 同一机制）。

/// iOS 17 的 FillShapeStyle：系统填充色（systemFill 一族）。
@frozen
public struct CompatFillShapeStyle: ShapeStyle {
    public init() {}
    public func _apply(to shape: inout _ShapeStyle_Shape) {
        Color(uiColor: .systemFill)._apply(to: &shape)
    }
}

/// iOS 17 的 HierarchicalShapeStyleModifier：base 的第 level 层（1 次要、2 第三、3 第四）。
@frozen
public struct CompatHierarchicalShapeStyleModifier<Base: ShapeStyle>: ShapeStyle {
    @usableFromInline var base: Base
    @usableFromInline var level: Int

    public func _apply(to shape: inout _ShapeStyle_Shape) {
        if Base.self == CompatFillShapeStyle.self {
            let fills: [UIColor] = [.systemFill, .secondarySystemFill, .tertiarySystemFill, .quaternarySystemFill]
            Color(uiColor: fills[max(0, min(level, 3))])._apply(to: &shape)
            return
        }
        let alpha: [Double] = [1.0, 0.6, 0.3, 0.18]
        base.opacity(alpha[max(0, min(level, 3))])._apply(to: &shape)
    }
}

/// iOS 17 的 _ShapeSubtraction（lhs.subtracting(rhs)）：用 iOS 16 起就有的 CGPath.subtracting 求差集。
@frozen
public struct Compat_ShapeSubtraction<T: Shape, U: Shape>: Shape {
    @usableFromInline var lhs: T
    @usableFromInline var rhs: U
    @usableFromInline var eoFill: Bool

    public func path(in r: CGRect) -> Path {
        let a = lhs.path(in: r).cgPath
        let b = rhs.path(in: r).cgPath
        return Path(a.subtracting(b, using: eoFill ? .evenOdd : .winding))
    }

    public typealias AnimatableData = AnimatablePair<T.AnimatableData, U.AnimatableData>
    public var animatableData: AnimatableData {
        get { AnimatablePair(lhs.animatableData, rhs.animatableData) }
        set {
            lhs.animatableData = newValue.first
            rhs.animatableData = newValue.second
        }
    }
}

@_cdecl("ios16compat_tabbaronly_witness_table")
public func ios16compat_tabbaronly_witness_table() -> UnsafeRawPointer {
    let ex: any TabViewStyle = CompatTabBarOnlyTabViewStyle()
    return withUnsafeBytes(of: ex) { buf in
        buf.load(fromByteOffset: 4 * MemoryLayout<Int>.size, as: UnsafeRawPointer.self)
    }
}

extension ContentShapeKinds {
    public static var _c_accessibility: ContentShapeKinds { .interaction }
}

// MARK: 形状

public struct CompatSizedShape<S: Shape>: Shape {
    var shape: S
    var size: CGSize
    var anchor: UnitPoint
    public func path(in rect: CGRect) -> Path {
        let origin = CGPoint(x: rect.minX + (rect.width - size.width) * anchor.x,
                             y: rect.minY + (rect.height - size.height) * anchor.y)
        return shape.path(in: CGRect(origin: origin, size: size))
    }
}

extension Shape {
    public func _c_size(_ size: CGSize, anchor: UnitPoint) -> some Shape {
        CompatSizedShape(shape: self, size: size, anchor: anchor)
    }
    public func _c_size(width: CGFloat, height: CGFloat, anchor: UnitPoint) -> some Shape {
        CompatSizedShape(shape: self, size: CGSize(width: width, height: height), anchor: anchor)
    }
}

extension Path {
    public func _c_union(_ other: Path, eoFill: Bool = false) -> Path {
        Path(cgPath.union(other.cgPath, using: eoFill ? .evenOdd : .winding))
    }
    public func _c_intersection(_ other: Path, eoFill: Bool = false) -> Path {
        Path(cgPath.intersection(other.cgPath, using: eoFill ? .evenOdd : .winding))
    }
}

// MARK: UIKit 手势嵌入

public struct CompatUIGestureRecognizerRepresentableCoordinateSpaceConverter {
    /// 识别器和视图放在共享的引用对象里：应用在 makeCoordinator(converter:) 时会存下换算器的拷贝，
    /// 而识别器是在那之后才创建的。若直接存在结构体里，应用那份拷贝的识别器永远为空，location(in:) 恒为 (0,0)
    /// （ChatGPT 语音模式的“结束语音通话”等按压跟踪按钮因此点不动）。
    final class Storage {
        weak var recognizer: UIGestureRecognizer?
        weak var view: UIView?
    }
    let storage = Storage()
    var recognizer: UIGestureRecognizer? {
        get { storage.recognizer }
        nonmutating set { storage.recognizer = newValue }
    }
    var view: UIView? {
        get { storage.view }
        nonmutating set { storage.view = newValue }
    }

    public func location<T: CompatCoordinateSpaceProtocol>(in space: T) -> CGPoint {
        guard let recognizer else { return .zero }
        return recognizer.location(in: space.coordinateSpaceIsLocal ? view : nil)
    }
    public func convert<T: CompatCoordinateSpaceProtocol>(globalPoint: CGPoint, to space: T) -> CGPoint {
        guard space.coordinateSpaceIsLocal, let view else { return globalPoint }
        return view.convert(globalPoint, from: nil)
    }
}

extension CompatCoordinateSpaceProtocol {
    fileprivate var coordinateSpaceIsLocal: Bool { _c_coordinateSpace.isLocal }
}

public struct CompatUIGestureRecognizerRepresentableContext<R: CompatUIGestureRecognizerRepresentable> {
    public let coordinator: R.Coordinator
    public let converter: CompatUIGestureRecognizerRepresentableCoordinateSpaceConverter
}

public protocol CompatUIGestureRecognizerRepresentable {
    associatedtype UIGestureRecognizerType: UIGestureRecognizer
    associatedtype Coordinator = Void
    typealias Context = CompatUIGestureRecognizerRepresentableContext<Self>
    func makeUIGestureRecognizer(context: Context) -> UIGestureRecognizerType
    func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizerType, context: Context)
    func updateUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, context: Context)
    func makeCoordinator(converter: CompatUIGestureRecognizerRepresentableCoordinateSpaceConverter) -> Coordinator
}

extension CompatUIGestureRecognizerRepresentable {
    public func handleUIGestureRecognizerAction(_ recognizer: UIGestureRecognizerType, context: Context) {}
    public func updateUIGestureRecognizer(_ recognizer: UIGestureRecognizerType, context: Context) {}
}

extension CompatUIGestureRecognizerRepresentable where Coordinator == Void {
    public func makeCoordinator(converter: CompatUIGestureRecognizerRepresentableCoordinateSpaceConverter) {}
}

/// 手势识别器挂在承载视图的上级；没有自带代理时，只接受落在目标区域内的触摸
private final class CompatGestureAnchor: UIView, UIGestureRecognizerDelegate {
    var recognizer: UIGestureRecognizer?
    var onAction: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let recognizer else { return }
        recognizer.view?.removeGestureRecognizer(recognizer)
        guard window != nil else { return }
        var host: UIView? = superview
        while let h = host, let up = h.superview, !(h.next is UIViewController), !(h is UIScrollView) { host = up }
        host?.addGestureRecognizer(recognizer)
        if recognizer.delegate == nil { recognizer.delegate = self }
    }
    @objc func fire() { onAction?() }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        bounds.contains(touch.location(in: self))
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

private struct CompatGestureHost<R: CompatUIGestureRecognizerRepresentable>: UIViewRepresentable {
    let gesture: R

    final class Box {
        var gesture: R
        var context: R.Context?
        init(_ gesture: R) { self.gesture = gesture }
    }

    func makeCoordinator() -> Box { Box(gesture) }

    func makeUIView(context: Context) -> CompatGestureAnchor {
        let view = CompatGestureAnchor()
        view.backgroundColor = .clear
        let box = context.coordinator
        let converter = CompatUIGestureRecognizerRepresentableCoordinateSpaceConverter()
        converter.view = view
        let coordinator = gesture.makeCoordinator(converter: converter)
        let recognizer = gesture.makeUIGestureRecognizer(context: R.Context(coordinator: coordinator, converter: converter))
        converter.recognizer = recognizer
        box.context = R.Context(coordinator: coordinator, converter: converter)
        recognizer.addTarget(view, action: #selector(CompatGestureAnchor.fire))
        view.recognizer = recognizer
        view.onAction = { [weak box, weak recognizer] in
            guard let box, let context = box.context, let r = recognizer as? R.UIGestureRecognizerType else { return }
            box.gesture.handleUIGestureRecognizerAction(r, context: context)
        }
        return view
    }

    func updateUIView(_ view: CompatGestureAnchor, context: Context) {
        let box = context.coordinator
        box.gesture = gesture
        if let c = box.context, let r = view.recognizer as? R.UIGestureRecognizerType {
            gesture.updateUIGestureRecognizer(r, context: c)
        }
    }

    static func dismantleUIView(_ view: CompatGestureAnchor, coordinator: Box) {
        if let r = view.recognizer { r.view?.removeGestureRecognizer(r) }
    }
}

extension View {
    /// 锚点视图只负责把识别器挂到上级视图，本身不参与 SwiftUI 命中判定：
    /// 否则这块铺满页面的 UIKit 背景会作为平台视图响应者参与点击竞争（图像页标签栏点击被它接走）。
    /// 文稿目录有 compat_off_gestanchorhit.flag 时恢复旧行为（A/B 用）。
    @ViewBuilder
    public func _c_gesture<R: CompatUIGestureRecognizerRepresentable>(_ representable: R) -> some View {
        if CompatSwitch.off("gestanchorhit") {
            self.background(CompatGestureHost(gesture: representable))
        } else {
            self.background(CompatGestureHost(gesture: representable).allowsHitTesting(false))
        }
    }
}

extension UIViewRepresentableContext {
    public func _c_animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        _compatAnimate(transaction.disablesAnimations ? nil : transaction.animation, changes, completion)
    }
}

extension UIViewControllerRepresentableContext {
    public func _c_animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        _compatAnimate(transaction.disablesAnimations ? nil : transaction.animation, changes, completion)
    }
}

private func _compatAnimate(_ animation: Animation?, _ changes: () -> Void, _ completion: (() -> Void)?) {
    guard animation != nil else {
        changes()
        completion?()
        return
    }
    withoutActuallyEscaping(changes) { changes in
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState],
                       animations: changes, completion: { _ in completion?() })
    }
}

extension UIView {
    @_silgen_name("$sSo6UIViewC7SwiftUIE7animate_7changes10completionyAC9AnimationV_yyXEyycSgtFZ")
    public static func _compatAnimateSwiftUI(_ animation: Animation, changes: () -> Void, completion: (() -> Void)?) {
        _compatAnimate(animation, changes, completion)
    }
}

// MARK: iOS 17 列表 trait 键
// SwiftUI 的 .listSectionSpacing(_:) / .selectionDisabled(_:) 是内联函数，App 自己构造
// _TraitWritingModifier<键>，键类型在 iOS 16 不存在，渲染时求关联类型找不到就 fatalError 闪退。
// 这里提供同名键（别名为 SwiftUI.ListSectionSpacingTraitKey / IsSelectionEnabledTraitKey），
// 值类型与系统一致；iOS 16 的列表不读取这些 trait，相当于忽略该设置。

@available(iOS 17.0, *)
public struct CompatListSectionSpacingTraitKey: _ViewTraitKey {
    public static var defaultValue: ListSectionSpacing? { nil }
}

public struct CompatIsSelectionEnabledTraitKey: _ViewTraitKey {
    public static var defaultValue: Bool { true }
}

// iOS 16 的 SwiftUI 已有 ListSectionSpacing 及 .default / .compact，唯独缺 .custom(_:)。
// iOS 16 的列表不读取该设置，返回 .default 即可（间距按系统默认）。
@available(iOS 17.0, *)
extension ListSectionSpacing {
    public static func _c_custom(_ spacing: CGFloat) -> ListSectionSpacing {
        .default
    }
}

@available(iOS 17.0, *)
private struct CompatListSectionSpacingEnvKey: EnvironmentKey {
    static var defaultValue: ListSectionSpacing? { nil }
}

// View.listSectionSpacing(_:)：iOS 16 的 SwiftUI 里有同名函数（未正式启用），它写出的
// ModifiedContent<Self, _EnvironmentKeyWritingModifier<ListSectionSpacing?>> 不完整，复制视图时读到
// 栈上残留值 → swift_retain(0x3/0xb) 闪退（ChatGPT 侧边栏点“Codex”）。打包时强制改绑到这里，
// 函数与不透明返回类型描述符都由兼容库提供；iOS 16 的列表不读该设置，只记入兼容环境键。
@available(iOS 17.0, *)
extension View {
    public func _c_listSectionSpacing(_ spacing: ListSectionSpacing) -> some View {
        environment(\._c_listSectionSpacing, spacing)
    }
}

@available(iOS 17.0, *)
extension EnvironmentValues {
    public var _c_listSectionSpacing: ListSectionSpacing? {
        get { self[CompatListSectionSpacingEnvKey.self] }
        set { if !CompatSwitch.off("sectionspacing") { self[CompatListSectionSpacingEnvKey.self] = newValue } }
    }
}
