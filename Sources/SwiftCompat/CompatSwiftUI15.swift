import Foundation
import Combine
import SwiftUI
import UniformTypeIdentifiers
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

/// 保存 navigationDestination(for:) 注册的目标页。只在主线程的视图更新中访问。
final class CompatNavigationRegistry: ObservableObject {
    /// 最近显示的导航栈，供 NavigationLink(value:) 压入页面
    static weak var current: CompatNavigationRegistry?

    /// 没有绑定路径（或类型不符）时，由 NavigationLink(value:) 压入的元素
    @Published var pushed: [AnyHashable] = []
    /// 绑定了路径时写回应用自己的数组；类型不符返回 false
    var appendToPath: ((AnyHashable) -> Bool)?

    func push(_ value: AnyHashable) {
        if pushed.isEmpty, appendToPath?(value) == true { return }
        pushed.append(value)
    }

    private var builders: [ObjectIdentifier: (AnyHashable) -> AnyView?] = [:]
    private var lastElements: [Int: AnyHashable] = [:]

    func register<D: Hashable, C: View>(_ type: D.Type, _ destination: @escaping (D) -> C) {
        builders[ObjectIdentifier(type)] = { value in
            (value.base as? D).map { AnyView(destination($0)) }
        }
    }

    func view(for element: AnyHashable) -> AnyView? {
        builders[ObjectIdentifier(type(of: element.base))]?(element)
    }

    /// 返回动画期间路径已经变短，用最近一次的元素避免页面先变空白
    func element(at index: Int, in elements: [AnyHashable]) -> AnyHashable? {
        if index < elements.count {
            lastElements[index] = elements[index]
        }
        return lastElements[index]
    }
}

private struct CompatNavigationRegistryKey: EnvironmentKey {
    static var defaultValue: CompatNavigationRegistry? { nil }
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs === rhs }
}

extension EnvironmentValues {
    var compatNavigationRegistry: CompatNavigationRegistry? {
        get { self[CompatNavigationRegistryKey.self] }
        set { self[CompatNavigationRegistryKey.self] = newValue }
    }
}

/// 第 index 层的隐藏跳转：路径长度超过 index 时压入对应页面
struct CompatNavigationLevel: View {
    let index: Int
    let elements: [AnyHashable]
    let truncate: (Int) -> Void
    let registry: CompatNavigationRegistry

    var body: some View {
        NavigationLink(
            isActive: Binding(
                get: { elements.count > index },
                set: { if !$0 { truncate(index) } }
            ),
            destination: {
                CompatNavigationPage(index: index, elements: elements, truncate: truncate, registry: registry)
            },
            label: { EmptyView() }
        )
        .isDetailLink(false)
        .opacity(0)
        .accessibilityHidden(true)
    }
}

struct CompatNavigationPage: View {
    let index: Int
    let elements: [AnyHashable]
    let truncate: (Int) -> Void
    let registry: CompatNavigationRegistry
    @State private var retry = 0

    private var page: AnyView? {
        _ = retry
        return registry.element(at: index, in: elements).flatMap { registry.view(for: $0) }
    }

    var body: some View {
        let current = page
        Group {
            if let current = current {
                current
            } else {
                // 目标页可能在首次显示之后才注册，补一次刷新
                Color.clear.onAppear {
                    if retry < 3 { DispatchQueue.main.async { retry += 1 } }
                }
            }
        }
        .background(
            CompatNavigationLevel(index: index + 1, elements: elements, truncate: truncate, registry: registry)
        )
        .environment(\.compatNavigationRegistry, registry)
    }
}

public struct CompatNavigationStack<Data, Root: View>: View {
    private let rootView: Root
    private let readPath: () -> [AnyHashable]
    private let truncate: (Int) -> Void
    private let append: (AnyHashable) -> Bool
    @StateObject private var registry = CompatNavigationRegistry()

    public init(
        @ViewBuilder root: () -> Root
    ) where Data == CompatNavigationPath {
        self.rootView = root()
        self.readPath = { [] }
        self.truncate = { _ in }
        self.append = { _ in false }
    }

    public init(
        path: Binding<Data>,
        @ViewBuilder root: () -> Root
    ) where Data: MutableCollection, Data: RandomAccessCollection, Data: RangeReplaceableCollection, Data.Element: Hashable {
        self.rootView = root()
        self.readPath = { path.wrappedValue.map { AnyHashable($0) } }
        self.truncate = { count in
            if path.wrappedValue.count > count {
                path.wrappedValue = Data(path.wrappedValue.prefix(count))
            }
        }
        self.append = { value in
            guard let element = value.base as? Data.Element else { return false }
            path.wrappedValue.append(element)
            return true
        }
    }

    public var body: some View {
        let base = readPath()
        let cut = truncate
        let registry = self.registry
        registry.appendToPath = append
        return NavigationView {
            rootView
                .background(
                    CompatNavigationLevel(
                        index: 0,
                        elements: base + registry.pushed,
                        truncate: { count in
                            let keep = max(0, count - base.count)
                            if registry.pushed.count > keep {
                                registry.pushed = Array(registry.pushed.prefix(keep))
                            }
                            if count < base.count { cut(count) }
                        },
                        registry: registry
                    )
                )
                .environment(\.compatNavigationRegistry, registry)
        }
        .navigationViewStyle(.stack)
        .onAppear { CompatNavigationRegistry.current = registry }
    }
}

struct CompatNavigationDestinationModifier<D: Hashable, C: View>: ViewModifier {
    let destination: (D) -> C
    @Environment(\.compatNavigationRegistry) private var registry

    func body(content: Content) -> some View {
        let _ = registry?.register(D.self, destination)
        content
    }
}

extension View {
    public func _c_navigationDestination<D: Hashable, C: View>(
        for data: D.Type,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        self.modifier(CompatNavigationDestinationModifier(destination: destination))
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
    public init<S: StringProtocol>(_ titleKey: LocalizedStringKey, value: S) {
        self._label = AnyView(Text(titleKey))
        self._content = AnyView(Text(value))
    }

    public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2) {
        self._label = AnyView(Text(title))
        self._content = AnyView(Text(value))
    }

    public init<S: StringProtocol, F: FormatStyle>(_ title: S, value: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {
        self._label = AnyView(Text(title))
        self._content = AnyView(Text(format.format(value)))
    }
}

/// PasteButton 类型在 iOS 15 的 SwiftUI 中已存在（只是没有公开），缺的只是 Transferable 初始化方法。
/// Rex 按系统类型的大小分配空间，因此必须构造系统的 PasteButton，不能用自定义类型顶替。
@available(iOS 16.0, *)
extension PasteButton {
    public init<T: CompatTransferable>(_c_payloadType payloadType: T.Type, onPaste: @escaping ([T]) -> Void) {
        self.init(supportedContentTypes: [UTType.text]) { _ in
            if let value = UIPasteboard.general.string as? T {
                onPaste([value])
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
    public static var automatic: CompatScrollIndicatorVisibility { .init(raw: 0) }
    public static var visible: CompatScrollIndicatorVisibility { .init(raw: 1) }
    public static var hidden: CompatScrollIndicatorVisibility { .init(raw: 2) }
    public static var never: CompatScrollIndicatorVisibility { .init(raw: 3) }
}

public struct CompatScrollDismissesKeyboardMode {
    public let raw: Int
    public static var immediately: CompatScrollDismissesKeyboardMode { .init(raw: 2) }
}

public struct CompatDefaultFocusEvaluationPriority {
    public static var automatic: CompatDefaultFocusEvaluationPriority { .init() }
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
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

private struct CompatTintEnvKey: EnvironmentKey {
    // 必须是系统的 AnyShapeStyle：Rex 按它的大小读写，占位类型会留下残缺数据并在释放时崩溃
    static let defaultValue: AnyShapeStyle? = nil
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == nil && rhs == nil }
}

extension EnvironmentValues {
    public var _c_contentTransition: CompatContentTransition {
        get { self[CompatContentTransitionEnvKey.self] }
        set { self[CompatContentTransitionEnvKey.self] = newValue }
    }

    public var _c_tint: AnyShapeStyle? {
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

    // iOS 16 的 .toolbar(.hidden, for: .tabBar)：iOS 15 上用 UIKit 直接隐藏所在 UITabBarController 的标签栏，
    // 离开页面时恢复（SenPlayer 播放界面横屏时底部导航栏露出来）。其他栏位保持原样。
    @ViewBuilder
    public func _c_toolbar(_ visibility: Visibility, for bars: CompatToolbarPlacement...) -> some View {
        if bars.contains(where: { $0.raw == 2 }) && visibility != .automatic {
            self.background(Compat_TabBarVisibility(hidden: visibility == .hidden).frame(width: 0, height: 0))
        } else {
            self
        }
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

// ----------------------------------------------------------------------------
// Optional / _ConditionalContent : ToolbarContent（iOS 16 才有的系统遵循）
//
// 下面两个结构体与系统的 Optional<Wrapped>、_ConditionalContent<First, Second> 内存布局相同。
// 链接后 scripts/retarget_conformances.py 会把它们的遵循描述符改为指向系统类型，
// 这样运行时按类型名解析 View.Body 时也能查到遵循，而不只是静态引用可用。
// 因此见证方法收到的 Self 实际是系统类型，实现里一律先转成系统类型再处理。
// ----------------------------------------------------------------------------
public typealias CompatResolvedToolbarItem = ToolbarItem<(), AnyView>

private func compatCustomToolbarBody<T: ToolbarContent>(_ content: T) -> Any? {
    if T.Body.self == Never.self || T.Body.self == CompatResolvedToolbarItem.self { return nil }
    return content.body
}

/// iOS 15 的工具栏项数量是静态的：有内容时取出其中的位置和视图，没有内容时给出空视图
func compatResolveToolbarItem(_ root: Any) -> CompatResolvedToolbarItem {
    var placement: ToolbarItemPlacement = .automatic
    var views: [AnyView] = []

    func walk(_ value: Any, _ depth: Int) {
        if let found = value as? ToolbarItemPlacement {
            if views.isEmpty { placement = found }
            return
        }
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle != .optional {
            if let view = value as? any View {
                views.append(AnyView(view))
                return
            }
            if let custom = value as? any ToolbarContent, let body = compatCustomToolbarBody(custom) {
                walk(body, depth + 1)
                return
            }
        }
        guard depth < 12 else { return }
        for child in mirror.children { walk(child.value, depth + 1) }
    }
    walk(root, 0)

    let resolved: AnyView
    switch views.count {
    case 0: resolved = AnyView(EmptyView())
    case 1: resolved = views[0]
    default:
        let all = views
        resolved = AnyView(HStack { ForEach(0..<all.count, id: \.self) { all[$0] } })
    }
    return ToolbarItem(placement: placement) { resolved }
}

extension Optional where Wrapped: ToolbarContent {
    var compatToolbarItem: CompatResolvedToolbarItem { compatResolveToolbarItem(self as Any) }
}

extension _ConditionalContent where TrueContent: ToolbarContent, FalseContent: ToolbarContent {
    var compatToolbarItem: CompatResolvedToolbarItem { compatResolveToolbarItem(self) }
}

@frozen
public struct CompatOptionalToolbarContent<Wrapped> {
    public var value: Wrapped?
}

extension CompatOptionalToolbarContent: ToolbarContent where Wrapped: ToolbarContent {
    public typealias Body = ToolbarItem<(), AnyView>

    public var body: ToolbarItem<(), AnyView> {
        return compatResolveToolbarItem(value as Any)
    }

    public static func _makeContent(
        content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList
    ) {
        let real = unsafeBitCast(content, to: _GraphValue<Wrapped?>.self)
        ToolbarItem<(), AnyView>._makeContent(
            content: real[\Wrapped?.compatToolbarItem], inputs: inputs, resolved: &resolved)
    }
}

@frozen
public struct CompatConditionalToolbarContent<First, Second> {
    @frozen
    public enum Storage {
        case trueContent(First)
        case falseContent(Second)
    }
    public var storage: Storage
}

extension CompatConditionalToolbarContent: ToolbarContent where First: ToolbarContent, Second: ToolbarContent {
    public typealias Body = ToolbarItem<(), AnyView>

    public var body: ToolbarItem<(), AnyView> {
        return compatResolveToolbarItem(storage)
    }

    public static func _makeContent(
        content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList
    ) {
        let real = unsafeBitCast(content, to: _GraphValue<_ConditionalContent<First, Second>>.self)
        ToolbarItem<(), AnyView>._makeContent(
            content: real[\_ConditionalContent<First, Second>.compatToolbarItem], inputs: inputs, resolved: &resolved)
    }
}

// SenPlayer：iOS 17 悬停效果开关（iPhone 上无效果）
extension View {
    public func _c_hoverEffectDisabled(_ disabled: Bool = true) -> some View { self }
}


// ----------------------------------------------------------------------------
// 标签栏显隐（供 _c_toolbar(_:for: .tabBar) 使用）
// F5 用 UIViewControllerRepresentable 实现，iOS 15 上实例化其协议见证表时 Swift 运行时直接中止
// （进播放/详情页闪退）。改为纯 SwiftUI 视图：出现时找到窗口里的 UITabBarController 隐藏标签栏，消失时恢复。
// ----------------------------------------------------------------------------
struct Compat_TabBarVisibility: View {
    let hidden: Bool
    @State private var token = UUID()

    var body: some View {
        Color.clear
            .onAppear { Compat_TabBarVisibility.request(token, hidden) }
            // 同一页面里在 .visible / .hidden 之间切换（进入播放时）不会重新 onAppear，要跟着值变化
            .onChange(of: hidden) { Compat_TabBarVisibility.request(token, $0) }
            .onDisappear { Compat_TabBarVisibility.withdraw(token) }
    }

    // 原生 iOS 16 由最上层页面决定底部栏；这里按页面登记要求，以最后出现且仍在的那条为准。
    // F9 日志：详情页（隐藏）→ 推入播放页（隐藏）→ 详情页被盖住触发 onDisappear 把底部栏改回显示。
    private static var requests: [(token: UUID, hidden: Bool)] = []

    static func request(_ token: UUID, _ hide: Bool) {
        if let i = requests.firstIndex(where: { $0.token == token }) {
            requests[i].hidden = hide
        } else {
            requests.append((token, hide))
        }
        apply(requests.last?.hidden ?? false)
    }

    static func withdraw(_ token: UUID) {
        requests.removeAll { $0.token == token }
        apply(requests.last?.hidden ?? false)
    }

    /// 最近一次请求的状态；转屏、布局后 UIKit 可能把底部栏重新显示，隐藏期间延时补设几次
    private static var wantHidden = false

    static func apply(_ hide: Bool) {
        DispatchQueue.main.async {
            wantHidden = hide
            let n = setHidden(hide)
            CompatLog15.write("[iOS15Compat] 底部栏: 隐藏=\(hide ? 1 : 0) 找到=\(n) 要求数=\(requests.count)")
            guard hide else { return }
            for delay in [0.3, 1.0, 2.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    if wantHidden { _ = setHidden(true) }
                }
            }
        }
    }

    /// 在所有窗口里找底部栏控制器（含子控制器与弹出的控制器），返回处理的个数
    @discardableResult
    private static func setHidden(_ hide: Bool) -> Int {
        var tabs: [UITabBarController] = []
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for window in ws.windows { collect(window.rootViewController, into: &tabs, depth: 0) }
        }
        for tab in tabs where tab.tabBar.isHidden != hide { tab.tabBar.isHidden = hide }
        return tabs.count
    }

    private static func collect(_ vc: UIViewController?, into tabs: inout [UITabBarController], depth: Int) {
        guard let vc = vc, depth < 40 else { return }
        if let tab = vc as? UITabBarController, !tabs.contains(where: { $0 === tab }) { tabs.append(tab) }
        for child in vc.children { collect(child, into: &tabs, depth: depth + 1) }
        if let presented = vc.presentedViewController, presented.presentingViewController === vc {
            collect(presented, into: &tabs, depth: depth + 1)
        }
    }
}

