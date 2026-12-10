import Foundation
import Combine
import SwiftUI
import UIKit

// ============================================================================
// SwiftUI iOS 16.0 新增 API 的 iOS 15.0+ 兼容层 (针对 Rex 1.2 126 个 SwiftUI 符号)
// ============================================================================

// ----------------------------------------------------------------------------
// 1. NavigationStack / NavigationPath / navigationDestination(for:) -> NavigationView 桥接
// ----------------------------------------------------------------------------
public struct CompatNavigationPath {
    public init() {}
}

public struct CompatNavigationStack<Data, Root: View>: View {
    private let rootView: Root

    public init(
        @ViewBuilder root: () -> Root
    ) where Data == CompatNavigationPath {
        self.rootView = root()
    }

    public init(
        path: Binding<Data>,
        @ViewBuilder root: () -> Root
    ) where Data: MutableCollection, Data: RandomAccessCollection, Data: RangeReplaceableCollection, Data.Element: Hashable {
        self.rootView = root()
    }

    public var body: some View {
        NavigationView {
            rootView
        }
        .navigationViewStyle(.stack)
    }
}

extension View {
    public func _c_navigationDestination<D: Hashable, C: View>(
        for data: D.Type,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        self
    }
}

// ----------------------------------------------------------------------------
// 2. Layout 协议体系 / ProposedViewSize / LayoutSubviews / VStackLayout / HStackLayout / ViewThatFits / AnyLayout
// ----------------------------------------------------------------------------
@frozen
public struct CompatProposedViewSize: Equatable {
    public var width: CGFloat?
    public var height: CGFloat?

    public init(width: CGFloat?, height: CGFloat?) {
        self.width = width
        self.height = height
    }

    public static var zero: CompatProposedViewSize { .init(width: 0, height: 0) }
    public static var unspecified: CompatProposedViewSize { .init(width: nil, height: nil) }
    public static var infinity: CompatProposedViewSize { .init(width: .infinity, height: .infinity) }
}

public struct CompatLayoutProperties {
    public var stackOrientation: Axis?
    public init(stackOrientation: Axis? = nil) {
        self.stackOrientation = stackOrientation
    }
}

public struct CompatViewSpacing {
    public static let zero = CompatViewSpacing()
    public init() {}
    public func distance(to next: CompatViewSpacing, along axis: Axis) -> CGFloat { 8 }
    public mutating func formUnion(_ other: CompatViewSpacing, edges: Edge.Set = .all) {}
}

public struct CompatLayoutSubview: Equatable {
    public var _size: CGSize = .zero
    public var priority: Double = 0
    public init() {}

    public func sizeThatFits(_ proposal: CompatProposedViewSize) -> CGSize {
        CGSize(width: proposal.width ?? _size.width, height: proposal.height ?? _size.height)
    }

    public func place(at position: CGPoint, anchor: UnitPoint = .topLeading, proposal: CompatProposedViewSize) {}
}

public struct CompatLayoutSubviews: Equatable, RandomAccessCollection {
    public typealias Element = CompatLayoutSubview
    public typealias Index = Int
    public typealias SubSequence = ArraySlice<CompatLayoutSubview>

    public var layoutDirection: LayoutDirection = .leftToRight
    private var _items: [CompatLayoutSubview] = []
    public init() {}

    public var startIndex: Int { _items.startIndex }
    public var endIndex: Int { _items.endIndex }
    public subscript(position: Int) -> CompatLayoutSubview { _items[position] }
    public subscript(bounds: Range<Int>) -> ArraySlice<CompatLayoutSubview> { _items[bounds] }
}

public protocol CompatLayout: Animatable {
    associatedtype Cache = Void
    typealias Subviews = CompatLayoutSubviews
    static var layoutProperties: CompatLayoutProperties { get }
    func makeCache(subviews: Self.Subviews) -> Self.Cache
    func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews)
    func spacing(subviews: Self.Subviews, cache: inout Self.Cache) -> CompatViewSpacing
    func sizeThatFits(proposal: CompatProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGSize
    func placeSubviews(in bounds: CGRect, proposal: CompatProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache)
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: CompatProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat?
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: CompatProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat?
    static func _makeLayoutView(
        root: _GraphValue<Self>,
        inputs: _ViewInputs,
        body: (_Graph, _ViewInputs) -> _ViewListOutputs
    ) -> _ViewOutputs
}

extension CompatLayout {
    public static var layoutProperties: CompatLayoutProperties { CompatLayoutProperties() }
    public func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews) {}
    public func spacing(subviews: Self.Subviews, cache: inout Self.Cache) -> CompatViewSpacing { CompatViewSpacing() }
    public func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: CompatProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat? { nil }
    public func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: CompatProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGFloat? { nil }
    public static func _makeLayoutView(
        root: _GraphValue<Self>,
        inputs: _ViewInputs,
        body: (_Graph, _ViewInputs) -> _ViewListOutputs
    ) -> _ViewOutputs {
        Compat_LayoutRoot._makeView(root: unsafeBitCast(root, to: _GraphValue<Compat_LayoutRoot<Self>>.self), inputs: inputs, body: body)
    }
}

extension CompatLayout where Cache == Void {
    public func makeCache(subviews: Self.Subviews) -> Self.Cache { () }
}

@frozen
public struct CompatHStackLayout: CompatLayout {
    public typealias AnimatableData = EmptyAnimatableData
    public var alignment: VerticalAlignment
    public var spacing: CGFloat?

    public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: CompatProposedViewSize, subviews: CompatLayoutSubviews, cache: inout Void) -> CGSize { .zero }
    public func placeSubviews(in bounds: CGRect, proposal: CompatProposedViewSize, subviews: CompatLayoutSubviews, cache: inout Void) {}
}

@frozen
public struct CompatVStackLayout: CompatLayout {
    public typealias AnimatableData = EmptyAnimatableData
    public var alignment: HorizontalAlignment
    public var spacing: CGFloat?

    public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: CompatProposedViewSize, subviews: CompatLayoutSubviews, cache: inout Void) -> CGSize { .zero }
    public func placeSubviews(in bounds: CGRect, proposal: CompatProposedViewSize, subviews: CompatLayoutSubviews, cache: inout Void) {}
}

public final class CompatAnyLayoutBox {}

@frozen
public struct CompatAnyLayout: CompatLayout {
    public typealias AnimatableData = EmptyAnimatableData
    public struct Cache { public init() {} }
    internal var storage: CompatAnyLayoutBox

    public init<L: CompatLayout>(_ layout: L) {
        self.storage = CompatAnyLayoutBox()
    }

    public func makeCache(subviews: CompatLayoutSubviews) -> Cache { Cache() }
    public func sizeThatFits(proposal: CompatProposedViewSize, subviews: CompatLayoutSubviews, cache: inout Cache) -> CGSize { .zero }
    public func placeSubviews(in bounds: CGRect, proposal: CompatProposedViewSize, subviews: CompatLayoutSubviews, cache: inout Cache) {}
}

@frozen
public struct Compat_LayoutRoot<L: CompatLayout>: _VariadicView.UnaryViewRoot {
    public var layout: L
    public init(_ layout: L) { self.layout = layout }

    @ViewBuilder
    public func body(children: _VariadicView.Children) -> some View {
        if let hs = layout as? CompatHStackLayout {
            HStack(alignment: hs.alignment, spacing: hs.spacing) {
                children
            }
        } else if let vs = layout as? CompatVStackLayout {
            VStack(alignment: vs.alignment, spacing: vs.spacing) {
                children
            }
        } else {
            VStack(spacing: 0) {
                children
            }
        }
    }
}

@frozen
public struct Compat_SizeFittingRoot: _VariadicView.UnaryViewRoot {
    public var axes: Axis.Set
    public init(axes: Axis.Set) { self.axes = axes }

    @ViewBuilder
    public func body(children: _VariadicView.Children) -> some View {
        if let first = children.first {
            first
        }
    }
}

@frozen
public struct CompatViewThatFits<Content: View>: View {
    public var _tree: _VariadicView.Tree<Compat_SizeFittingRoot, Content>

    public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) {
        self._tree = _VariadicView.Tree(Compat_SizeFittingRoot(axes: axes), content: content)
    }

    public var body: some View {
        _tree
    }
}

extension Shape {
    public func _c_sizeThatFits(_ proposal: CompatProposedViewSize) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }
}

extension UIViewRepresentable {
    public func _c_sizeThatFits(
        _ proposal: CompatProposedViewSize,
        uiView: Self.UIViewType,
        context: Self.Context
    ) -> CGSize? {
        nil
    }
}

// ----------------------------------------------------------------------------
// 3. UIHostingConfiguration (真实用 UIHostingController 承载 SwiftUI Cell 内容)
// ----------------------------------------------------------------------------
public struct CompatUIHostingConfiguration<Content: View, Background: View>: UIContentConfiguration {
    public let content: Content
    public var background: Background
    public var edges: Edge.Set = .all
    public var marginLength: CGFloat?

    public init(content: Content, background: Background) {
        self.content = content
        self.background = background
    }

    public func margins(_ edges: Edge.Set = .all, _ length: CGFloat) -> CompatUIHostingConfiguration<Content, Background> {
        var copy = self
        copy.edges = edges
        copy.marginLength = length
        return copy
    }

    public func makeContentView() -> any UIView & UIContentView {
        let wrapped: AnyView
        if let len = marginLength {
            wrapped = AnyView(content.padding(edges, len).background(background))
        } else {
            wrapped = AnyView(content.background(background))
        }
        return CompatHostingContentUIView(configuration: self, rootView: wrapped)
    }

    public func updated(for state: any UIConfigurationState) -> CompatUIHostingConfiguration<Content, Background> {
        self
    }
}

extension CompatUIHostingConfiguration where Background == EmptyView {
    public init(@ViewBuilder _c_content content: () -> Content) {
        self.init(content: content(), background: EmptyView())
    }
}

private final class CompatHostingContentUIView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet {
            if let cfg = configuration as? AnyHashable { _ = cfg }
        }
    }
    private let hostVC: UIHostingController<AnyView>

    init(configuration: any UIContentConfiguration, rootView: AnyView) {
        self.configuration = configuration
        self.hostVC = UIHostingController(rootView: rootView)
        super.init(frame: .zero)
        backgroundColor = .clear
        hostVC.view.backgroundColor = .clear
        hostVC.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostVC.view)
        NSLayoutConstraint.activate([
            hostVC.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostVC.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostVC.view.topAnchor.constraint(equalTo: topAnchor),
            hostVC.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

// ----------------------------------------------------------------------------
// 4. ImageRenderer (使用 UIHostingController + UIGraphicsImageRenderer 离屏渲染)
// ----------------------------------------------------------------------------
public final class CompatImageRenderer<Content: View>: ObservableObject {
    public var content: Content
    public var scale: CGFloat = UIScreen.main.scale

    public init(_c_content content: Content) {
        self.content = content
    }

    @MainActor
    public var uiImage: UIImage? {
        let vc = UIHostingController(rootView: content)
        let targetSize = vc.sizeThatFits(in: CGSize(width: 1024, height: 1024))
        let renderSize = CGSize(width: max(1, targetSize.width), height: max(1, targetSize.height))
        vc.view.bounds = CGRect(origin: .zero, size: renderSize)
        vc.view.backgroundColor = .clear
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = scale
        let renderer = UIGraphicsImageRenderer(size: renderSize, format: fmt)
        return renderer.image { _ in
            vc.view.drawHierarchy(in: vc.view.bounds, afterScreenUpdates: true)
        }
    }

    @MainActor
    public var cgImage: CGImage? {
        uiImage?.cgImage
    }
}

// ----------------------------------------------------------------------------
// 5. LabeledContent / PasteButton / ButtonMenuStyle / FormStyle / FocusedObject
// ----------------------------------------------------------------------------
public struct CompatLabeledContent<Label, Content> {
    internal let _label: AnyView?
    internal let _content: AnyView?

    internal init(label: AnyView?, content: AnyView?) {
        self._label = label
        self._content = content
    }
}

extension CompatLabeledContent: View where Label: View, Content: View {
    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self._label = AnyView(label())
        self._content = AnyView(content())
    }

    public var body: some View {
        HStack {
            _label ?? AnyView(EmptyView())
            Spacer()
            (_content ?? AnyView(EmptyView())).foregroundColor(.secondary)
        }
    }
}

extension CompatLabeledContent where Label == Text, Content == Text {
    public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2) {
        self._label = AnyView(Text(title))
        self._content = AnyView(Text(value))
    }

    public init<S: StringProtocol, F: FormatStyle>(_ title: S, value: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
        self._label = AnyView(Text(title))
        self._content = AnyView(Text(format.format(value)))
    }
}

public struct CompatPasteButton: View {
    private let action: ([String]) -> Void

    public init<T: CompatTransferable>(_c_payloadType payloadType: T.Type, onPaste: @escaping ([T]) -> Void) {
        self.action = { items in
            if let strs = items as? [T] {
                onPaste(strs)
            }
        }
    }

    public var body: some View {
        Button("Paste") {
            if let s = UIPasteboard.general.string {
                action([s])
            }
        }
    }
}

public struct CompatButtonMenuStyle: MenuStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Menu(configuration)
    }
}

public protocol CompatFormStyle {}
public struct CompatGroupedFormStyle: CompatFormStyle {
    public init() {}
}
extension CompatFormStyle where Self == CompatGroupedFormStyle {
    public static var grouped: CompatGroupedFormStyle { CompatGroupedFormStyle() }
}

@frozen
@propertyWrapper
public struct CompatFocusedObject<ObjectType: ObservableObject>: DynamicProperty {
    @usableFromInline internal var _store: ObjectType?
    @usableFromInline internal var _seed: Int = 0

    @dynamicMemberLookup
    @frozen
    public struct Wrapper {
        internal let root: ObjectType
        public subscript<T>(dynamicMember keyPath: ReferenceWritableKeyPath<ObjectType, T>) -> Binding<T> {
            Binding(get: { root[keyPath: keyPath] }, set: { root[keyPath: keyPath] = $0 })
        }
    }

    public init() {
        self._store = nil
        self._seed = 0
    }

    public var wrappedValue: ObjectType? { _store }
    public var projectedValue: Wrapper? {
        guard let s = _store else { return nil }
        return Wrapper(root: s)
    }
}

private let _compatFocusedLock = NSLock()
private var _compatFocusedStorage: [ObjectIdentifier: AnyObject] = [:]

private struct _CompatFocusedKeyToken<T>: Hashable {
    static func == (lhs: Self, rhs: Self) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}

extension FocusedValues {
    fileprivate subscript<T: AnyObject>(_ token: _CompatFocusedKeyToken<T>) -> T? {
        get {
            _compatFocusedLock.lock()
            defer { _compatFocusedLock.unlock() }
            return _compatFocusedStorage[ObjectIdentifier(T.self)] as? T
        }
        set {
            _compatFocusedLock.lock()
            defer { _compatFocusedLock.unlock() }
            _compatFocusedStorage[ObjectIdentifier(T.self)] = newValue
        }
    }
}

extension ObservableObject {
    public static var _c_focusedValueKey: WritableKeyPath<FocusedValues, Self?> {
        \FocusedValues[_CompatFocusedKeyToken<Self>()]
    }
}

// ----------------------------------------------------------------------------
// 6. ToolbarPlacement / ToolbarContent / Scroll / EnvironmentValues / Font / View 修饰符
// ----------------------------------------------------------------------------
public struct CompatToolbarPlacement: Hashable {
    public let raw: Int
    public static var automatic: CompatToolbarPlacement { .init(raw: 0) }
    public static var navigationBar: CompatToolbarPlacement { .init(raw: 1) }
    public static var tabBar: CompatToolbarPlacement { .init(raw: 2) }
}

public struct CompatScrollIndicatorVisibility {
    public let raw: Int
    public static var hidden: CompatScrollIndicatorVisibility { .init(raw: 2) }
}

public struct CompatScrollDismissesKeyboardMode {
    public let raw: Int
    public static var immediately: CompatScrollDismissesKeyboardMode { .init(raw: 2) }
}

public struct CompatDefaultFocusEvaluationPriority {
    public static var automatic: CompatDefaultFocusEvaluationPriority { .init() }
}

public struct CompatAnyShapeStyle {
    public init() {}
}

@frozen
public struct Compat_OverlayPreferenceModifier<Key: PreferenceKey, Overlay: View>: ViewModifier {
    public var transform: (Key.Value) -> Overlay
    public var alignment: Alignment

    public init(alignment: Alignment, @ViewBuilder transform: @escaping (Key.Value) -> Overlay) {
        self.transform = transform
        self.alignment = alignment
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        if alignment == .center {
            content.overlayPreferenceValue(Key.self) { val in
                transform(val)
            }
        } else {
            content.overlayPreferenceValue(Key.self) { val in
                ZStack(alignment: alignment) {
                    Color.clear.allowsHitTesting(false)
                    transform(val)
                }
            }
        }
    }
}

public struct Compat_GeometryActionModifier<T>: ViewModifier {
    public let value: (GeometryProxy) -> T
    public let action: (T) -> Void

    public init(value: @escaping (GeometryProxy) -> T, action: @escaping (T) -> Void) {
        self.value = value
        self.action = action
    }

    public func body(content: Content) -> some View {
        content.background(
            GeometryReader { geo in
                Color.clear.onAppear { action(value(geo)) }
            }
        )
    }
}

private struct CompatContentTransitionEnvKey: EnvironmentKey {
    static let defaultValue = CompatContentTransition.identity
}

private struct CompatTintEnvKey: EnvironmentKey {
    static let defaultValue: CompatAnyShapeStyle? = nil
}

extension EnvironmentValues {
    public var _c_contentTransition: CompatContentTransition {
        get { self[CompatContentTransitionEnvKey.self] }
        set { self[CompatContentTransitionEnvKey.self] = newValue }
    }

    public var _c_tint: CompatAnyShapeStyle? {
        get { self[CompatTintEnvKey.self] }
        set { self[CompatTintEnvKey.self] = newValue }
    }
}

extension Font {
    public static func _c_system(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font {
        Font.system(size: size, weight: weight ?? .regular, design: design ?? .default)
    }

    public static func _c_system(_ style: Font.TextStyle, design: Font.Design? = nil, weight: Font.Weight? = nil) -> Font {
        var f = Font.system(style, design: design ?? .default)
        if let w = weight {
            f = f.weight(w)
        }
        return f
    }
}

extension ToolbarContentBuilder {
    public static func _c_buildIf<C: ToolbarContent>(_ content: C?) -> C? {
        content
    }
}

extension ToolbarContent {
    public static func _c__makeToolbarContent(
        content: _GraphValue<Self>,
        inputs: _ViewInputs
    ) -> _ViewOutputs {
        fatalError("iOS 15 ToolbarContent legacy path used")
    }
}

extension View {
    public func _c_fontWeight(_ weight: Font.Weight?) -> some View {
        self
    }

    public func _c_defaultFocus<V: Hashable>(
        _ binding: FocusState<V>.Binding,
        _ value: V,
        priority: CompatDefaultFocusEvaluationPriority = .automatic
    ) -> some View {
        self
    }

    public func _c_scrollDisabled(_ disabled: Bool) -> some View {
        self
    }

    public func _c_scrollIndicators(_ visibility: CompatScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View {
        self
    }

    public func _c_toolbarBackground(_ visibility: Visibility, for bars: CompatToolbarPlacement...) -> some View {
        self
    }

    public func _c_toolbarColorScheme(_ colorScheme: ColorScheme?, for bars: CompatToolbarPlacement...) -> some View {
        self
    }

    public func _c_toolbar(_ visibility: Visibility, for bars: CompatToolbarPlacement...) -> some View {
        self
    }

    public func _c_overlayPreferenceValue<K: PreferenceKey, V: View>(
        _ key: K.Type,
        alignment: Alignment = .center,
        @ViewBuilder _ transform: @escaping (K.Value) -> V
    ) -> some View {
        self.modifier(Compat_OverlayPreferenceModifier<K, V>(alignment: alignment, transform: transform))
    }

    public func _c_scrollDismissesKeyboard(_ mode: CompatScrollDismissesKeyboardMode) -> some View {
        self
    }

    public func _c_persistentSystemOverlays(_ visibility: Visibility) -> some View {
        self
    }

    public func _c_tracking(_ tracking: CGFloat) -> some View {
        self
    }

    public func _c_formStyle<S: CompatFormStyle>(_ style: S) -> some View {
        self
    }

    public func _c_underline(_ isActive: Bool = true, pattern: Text.LineStyle.Pattern = .solid, color: Color? = nil) -> some View {
        self
    }
}

public struct CompatOptionalToolbarContent<Wrapped> {}
extension CompatOptionalToolbarContent: ToolbarContent where Wrapped: ToolbarContent {
    public var body: some ToolbarContent {
        ToolbarItemGroup(placement: .automatic) { EmptyView() }
    }
}

public struct CompatConditionalToolbarContent<First, Second> {}
extension CompatConditionalToolbarContent: ToolbarContent where First: ToolbarContent, Second: ToolbarContent {
    public var body: some ToolbarContent {
        ToolbarItemGroup(placement: .automatic) { EmptyView() }
    }
}
