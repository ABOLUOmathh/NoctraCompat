import Foundation
import SwiftUI
import UIKit

// ============================================================================
// SwiftUI iOS 17/18：滚动状态、转场、子视图集合、弹簧与自定义动画 -> iOS 16.0+
// ============================================================================

// MARK: 滚动

public struct CompatScrollGeometry: Equatable, Sendable {
    public var contentOffset: CGPoint
    public var contentSize: CGSize
    public var contentInsets: EdgeInsets
    public var containerSize: CGSize
    public init(contentOffset: CGPoint, contentSize: CGSize, contentInsets: EdgeInsets, containerSize: CGSize) {
        self.contentOffset = contentOffset
        self.contentSize = contentSize
        self.contentInsets = contentInsets
        self.containerSize = containerSize
    }
    public var visibleRect: CGRect { CGRect(origin: contentOffset, size: containerSize) }

    init(_ s: UIScrollView) {
        let i = s.adjustedContentInset
        self.init(contentOffset: s.contentOffset, contentSize: s.contentSize,
                  contentInsets: EdgeInsets(top: i.top, leading: i.left, bottom: i.bottom, trailing: i.right),
                  containerSize: s.bounds.size)
    }
}

@frozen
public enum CompatScrollPhase: Hashable, Sendable {
    case idle
    case tracking
    case interacting
    case decelerating
    case animating
}

public struct CompatScrollPhaseChangeContext {
    public var geometry: CompatScrollGeometry
    public var velocity: CGVector?
}

public struct CompatScrollAnchorRole: Hashable, Sendable {
    let raw: Int
    public static var initialOffset: Self { .init(raw: 0) }
    public static var sizeChanges: Self { .init(raw: 1) }
    public static var alignment: Self { .init(raw: 2) }
}

public struct CompatScrollPosition: Equatable, Sendable {
    enum Target: @unchecked Sendable {
        case none
        case id(AnyHashable, UnitPoint?)
        case edge(Edge)
        case offset(x: CGFloat?, y: CGFloat?)
    }
    var target: Target = .none
    var serial: UInt64 = 0
    nonisolated(unsafe) private static var counter: UInt64 = 0

    private mutating func request(_ t: Target) {
        target = t
        Self.counter &+= 1
        serial = Self.counter
    }
    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self) {}
    public init<ID: Hashable & Sendable>(idType: ID.Type = Never.self, edge: Edge) { request(.edge(edge)) }
    public mutating func scrollTo<ID: Hashable & Sendable>(id: ID, anchor: UnitPoint? = nil) { request(.id(id, anchor)) }
    public mutating func scrollTo(edge: Edge) { request(.edge(edge)) }
    public mutating func scrollTo(x: CGFloat) { request(.offset(x: x, y: nil)) }
    public mutating func scrollTo(y: CGFloat) { request(.offset(x: nil, y: y)) }
    public func viewID<ID: Hashable & Sendable>(type: ID.Type) -> ID? {
        if case .id(let id, _) = target { return id.base as? ID }
        return nil
    }
    public static func == (l: Self, r: Self) -> Bool { l.serial == r.serial }
}

/// 放在滚动视图背后，找到对应的 UIScrollView 并监听其变化
final class CompatScrollProbeView: UIView {
    var onChange: ((UIScrollView) -> Void)?
    private(set) weak var scrollView: UIScrollView?
    private var observers: [NSKeyValueObservation] = []
    private var retries = 0

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            observers.removeAll()
            scrollView = nil
        } else {
            retries = 0
            attach()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if scrollView == nil { attach() }
    }

    private func attach() {
        guard window != nil, scrollView == nil else { return }
        guard let found = locate() else {
            retries += 1
            if retries < 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.attach() }
            }
            return
        }
        scrollView = found
        let notify: (UIScrollView) -> Void = { [weak self] s in self?.onChange?(s) }
        observers = [
            found.observe(\.contentOffset) { s, _ in notify(s) },
            found.observe(\.contentSize) { s, _ in notify(s) },
            found.observe(\.bounds) { s, _ in notify(s) }
        ]
        notify(found)
    }

    private func locate() -> UIScrollView? {
        let mine = convert(bounds, to: nil)
        guard mine.width > 0, mine.height > 0 else { return nil }
        var node: UIView? = superview
        var depth = 0
        while let n = node, depth < 12 {
            var best: UIScrollView?
            var bestArea: CGFloat = 0
            var queue = n.subviews, scanned = 0
            while !queue.isEmpty, scanned < 400 {
                let v = queue.removeFirst()
                scanned += 1
                if let s = v as? UIScrollView, !(s is UITextView) {
                    let hit = s.convert(s.bounds, to: nil).intersection(mine)
                    let area = hit.isNull ? 0 : hit.width * hit.height
                    if area > bestArea { best = s; bestArea = area }
                    continue
                }
                queue.append(contentsOf: v.subviews)
            }
            if let best, bestArea >= mine.width * mine.height * 0.5 { return best }
            if let s = n as? UIScrollView { return s }
            node = n.superview
            depth += 1
        }
        return nil
    }
}

extension View {
    /// 滚动探测视图只用来读取 UIScrollView 状态，不应参与点击判断：默认不接受命中测试
    /// （文稿目录有 compat_off_probehit.flag 时恢复旧行为，用于对比）
    @ViewBuilder
    func compatProbeBackground(_ probe: CompatScrollProbe) -> some View {
        if CompatABSwitch.probeHitTesting {
            background(probe)
        } else {
            background(probe.allowsHitTesting(false))
        }
    }
}

struct CompatScrollProbe: UIViewRepresentable {
    var update: ((CompatScrollProbeView) -> Void)?
    var onChange: (UIScrollView) -> Void

    func makeUIView(context: Context) -> CompatScrollProbeView {
        let v = CompatScrollProbeView()
        v.isUserInteractionEnabled = false
        v.accessibilityElementsHidden = true
        v.onChange = onChange
        return v
    }
    func updateUIView(_ v: CompatScrollProbeView, context: Context) {
        v.onChange = onChange
        update?(v)
    }
}

private final class CompatScrollGeometryBox<T: Equatable> {
    var last: T?
    var pending = false
}

private struct CompatScrollGeometryModifier<T: Equatable>: ViewModifier {
    let transform: (CompatScrollGeometry) -> T
    let action: (T, T) -> Void
    @State private var box = CompatScrollGeometryBox<T>()

    @ViewBuilder
    func body(content: Content) -> some View {
        if CompatABSwitch.scrollGeometry { content } else { probed(content) }
    }
    private func probed(_ content: Content) -> some View {
        content.compatProbeBackground(CompatScrollProbe { s in
            let box = box
            guard !box.pending else { return }
            box.pending = true
            // 合并同一轮布局内的多次变化，并避开视图更新过程
            DispatchQueue.main.async { [weak s] in
                box.pending = false
                guard let s else { return }
                let new = transform(CompatScrollGeometry(s))
                let old = box.last
                box.last = new
                if old == nil { action(new, new) } else if let old, old != new { action(old, new) }
            }
        })
    }
}

private final class CompatScrollPhaseBox {
    var phase = CompatScrollPhase.idle
    var idle: DispatchWorkItem?
    var lastOffset: CGPoint?
}

private struct CompatScrollPhaseModifier: ViewModifier {
    let action: (CompatScrollPhase, CompatScrollPhase, CompatScrollPhaseChangeContext) -> Void
    @State private var box = CompatScrollPhaseBox()

    private func move(_ box: CompatScrollPhaseBox, to phase: CompatScrollPhase, _ s: UIScrollView) {
        guard box.phase != phase else { return }
        let old = box.phase
        box.phase = phase
        let context = CompatScrollPhaseChangeContext(geometry: CompatScrollGeometry(s), velocity: nil)
        DispatchQueue.main.async { action(old, phase, context) }
    }

    private func settle(_ box: CompatScrollPhaseBox, _ s: UIScrollView) {
        box.idle?.cancel()
        let item = DispatchWorkItem { [weak s] in
            guard let s else { return }
            if s.isDragging || s.isTracking || s.isDecelerating { settle(box, s) } else { move(box, to: .idle, s) }
        }
        box.idle = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: item)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if CompatABSwitch.scrollPhase { content } else { probed(content) }
    }
    private func probed(_ content: Content) -> some View {
        content.compatProbeBackground(CompatScrollProbe { s in
            let box = box
            guard let last = box.lastOffset else { box.lastOffset = s.contentOffset; return }
            guard last != s.contentOffset else { return }
            box.lastOffset = s.contentOffset
            let phase: CompatScrollPhase = s.isDragging ? .interacting : (s.isDecelerating ? .decelerating : .animating)
            move(box, to: phase, s)
            settle(box, s)
        })
    }
}

private final class CompatScrollPositionBox {
    var applied: UInt64 = 0
}

private struct CompatScrollPositionModifier: ViewModifier {
    @Binding var position: CompatScrollPosition
    let anchor: UnitPoint?
    @State private var box = CompatScrollPositionBox()

    private func apply(_ s: UIScrollView, _ p: CompatScrollPosition, _ proxy: ScrollViewProxy, animated: Bool) {
        guard s.contentSize != .zero, box.applied != p.serial else { return }
        box.applied = p.serial
        let i = s.adjustedContentInset
        let maxX = max(-i.left, s.contentSize.width + i.right - s.bounds.width)
        let maxY = max(-i.top, s.contentSize.height + i.bottom - s.bounds.height)
        var o = s.contentOffset
        switch p.target {
        case .none: return
        case .id(let id, let a):
            if animated { withAnimation { proxy.scrollTo(id, anchor: a ?? anchor) } } else { proxy.scrollTo(id, anchor: a ?? anchor) }
            return
        case .edge(.top): o.y = -i.top
        case .edge(.bottom): o.y = maxY
        case .edge(.leading): o.x = -i.left
        case .edge(.trailing): o.x = maxX
        case .offset(let x, let y):
            if let x { o.x = min(max(x, -i.left), maxX) }
            if let y { o.y = min(max(y, -i.top), maxY) }
        }
        s.setContentOffset(o, animated: animated)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if CompatABSwitch.scrollPosition { content } else { positioned(content) }
    }
    private func positioned(_ content: Content) -> some View {
        ScrollViewReader { proxy in
            content.compatProbeBackground(CompatScrollProbe(update: { v in
                let p = position
                DispatchQueue.main.async { if let s = v.scrollView { apply(s, p, proxy, animated: true) } }
            }, onChange: { s in
                let p = position
                if box.applied != p.serial { DispatchQueue.main.async { apply(s, p, proxy, animated: false) } }
            }))
        }
    }
}

private final class CompatAnchorBox {
    var size: CGSize = .zero
    var bounds: CGSize = .zero
    var atEnd = true
    var placed = false
}

/// 起始位置与内容增长时保持在指定一端（聊天列表常用底部）
struct CompatDefaultAnchorModifier: ViewModifier {
    let anchor: UnitPoint?
    let initial: Bool
    let follow: Bool
    @State private var box = CompatAnchorBox()

    @ViewBuilder
    func body(content: Content) -> some View {
        if CompatABSwitch.defaultAnchor { content } else { anchored(content) }
    }
    private func anchored(_ content: Content) -> some View {
        content.compatProbeBackground(CompatScrollProbe { s in
            guard let anchor, anchor.y > 0 || anchor.x > 0 else { return }
            let box = box
            guard s.contentSize.height > 0, s.bounds.height > 0 else { return }
            let i = s.adjustedContentInset
            let end = s.contentSize.height + i.bottom - s.bounds.height
            let resized = box.size != s.contentSize || box.bounds != s.bounds.size
            if resized {
                box.size = s.contentSize
                box.bounds = s.bounds.size
                let should = (!box.placed && initial) || (follow && box.atEnd)
                box.placed = true
                if should, end > -i.top, !s.isDragging {
                    let y = -i.top + (end + i.top) * anchor.y
                    if abs(s.contentOffset.y - y) > 0.5 { s.contentOffset.y = y }
                }
            } else {
                box.atEnd = s.contentOffset.y >= end * anchor.y - 24
            }
        })
    }
}

private final class CompatVisibilityBox {
    var visible: Bool?
}

private struct CompatScrollVisibilityModifier: ViewModifier {
    let threshold: Double
    let action: (Bool) -> Void
    @State private var box = CompatVisibilityBox()

    private func report(_ frame: CGRect) {
        let screen = UIScreen.main.bounds
        let hit = frame.intersection(screen)
        let area = frame.width * frame.height
        let shown = area > 0 && !hit.isNull && Double(hit.width * hit.height / area) >= max(threshold, 0.0001)
        guard box.visible != shown else { return }
        let first = box.visible == nil
        box.visible = shown
        if !first || shown { action(shown) }
    }

    func body(content: Content) -> some View {
        content.background(GeometryReader { p in
            let frame = p.frame(in: .global)
            Color.clear
                .onAppear { report(frame) }
                .onChange(of: frame) { report($0) }
                .onDisappear {
                    if box.visible == true {
                        box.visible = false
                        action(false)
                    }
                }
        })
    }
}

extension View {
    public func _c_onScrollGeometryChange<T: Equatable>(
        for type: T.Type, of transform: @escaping (CompatScrollGeometry) -> T,
        action: @escaping (_ oldValue: T, _ newValue: T) -> Void
    ) -> some View {
        self.modifier(CompatScrollGeometryModifier(transform: transform, action: action))
    }
    public func _c_onScrollPhaseChange(
        _ action: @escaping (_ oldPhase: CompatScrollPhase, _ newPhase: CompatScrollPhase) -> Void
    ) -> some View {
        self.modifier(CompatScrollPhaseModifier { old, new, _ in action(old, new) })
    }
    public func _c_onScrollPhaseChange(
        _ action: @escaping (_ oldPhase: CompatScrollPhase, _ newPhase: CompatScrollPhase, _ context: CompatScrollPhaseChangeContext) -> Void
    ) -> some View {
        self.modifier(CompatScrollPhaseModifier(action: action))
    }
    public func _c_onScrollTargetVisibilityChange<ID: Hashable>(
        idType: ID.Type, threshold: Double = 0.5, _ action: @escaping ([ID]) -> Void
    ) -> some View { self }
    public func _c_onScrollVisibilityChange(threshold: Double = 0.5, _ action: @escaping (Bool) -> Void) -> some View {
        self.modifier(CompatScrollVisibilityModifier(threshold: threshold, action: action))
    }
    public func _c_scrollPosition(_ position: Binding<CompatScrollPosition>, anchor: UnitPoint? = nil) -> some View {
        self.modifier(CompatScrollPositionModifier(position: position, anchor: anchor))
    }
    public func _c_scrollIndicatorsFlash(onAppear: Bool) -> some View { self }
    public func _c_defaultScrollAnchor(_ anchor: UnitPoint?, for role: CompatScrollAnchorRole) -> some View {
        self.modifier(CompatDefaultAnchorModifier(anchor: anchor, initial: role == .initialOffset, follow: role == .sizeChanges))
    }
    public func _c_contentMargins(
        _ edges: Edge.Set = .all, _ insets: EdgeInsets, for placement: CompatContentMarginPlacement = .automatic
    ) -> some View {
        self.modifier(CompatSafeAreaPaddingModifier(
            edges: placement.raw == 2 ? [] : edges, insets: insets))
    }
    public func _c_containerRelativeFrame(
        _ axes: Axis.Set, count: Int, span: Int = 1, spacing: CGFloat, alignment: Alignment = .center
    ) -> some View {
        self.frame(maxWidth: axes.contains(.horizontal) ? .infinity : nil,
                   maxHeight: axes.contains(.vertical) ? .infinity : nil, alignment: alignment)
    }
    public func _c_onGeometryChange<T: Equatable>(
        for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
        action: @escaping (_ oldValue: T, _ newValue: T) -> Void
    ) -> some View {
        self.background(Group {
            if !CompatABSwitch.geometryChange {
                GeometryReader { proxy in
                    Color.clear.modifier(CompatOnChange2Modifier(value: transform(proxy), initial: true, action: action))
                }
                .allowsHitTesting(false)
            }
        })
    }
}

extension CompatViewAlignedScrollTargetBehavior.LimitBehavior {
    public static var alwaysByOne: Self { .init(raw: 3) }
}

extension CompatScrollTransitionConfiguration {
    public static func interactive(timingCurve: CompatUnitCurve = .easeInOut) -> CompatScrollTransitionConfiguration { .init() }
}

extension CompatScrollTransitionConfiguration.Threshold {
    public static var centered: Self { .init(value: 0.5) }
}

extension CompatVisualEffect {
    public func _c_scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some CompatVisualEffect {
        _c_veAdding(.scale(x, y, anchor))
    }
}

extension CompatShader.Argument {
    public static func _float4(_ x: Float, _ y: Float, _ z: Float, _ w: Float) -> Self { .init(kind: 4) }
    public static func data(_ data: Data) -> Self { .init(kind: 5) }
}

extension CompatShaderLibrary {
    public static func bundle(_ bundle: Bundle) -> CompatShaderLibrary { CompatShaderLibrary() }
    public subscript(dynamicMember name: String) -> CompatShaderFunction { CompatShaderFunction(name: name) }
}

// MARK: 转场

@frozen
public enum CompatTransitionPhase: Hashable, Sendable {
    case willAppear
    case identity
    case didDisappear
    public var isIdentity: Bool { self == .identity }
    public var value: Double {
        switch self {
        case .willAppear: return -1
        case .identity: return 0
        case .didDisappear: return 1
        }
    }
}

public struct CompatTransitionProperties: Sendable {
    public var hasMotion: Bool
    public init(hasMotion: Bool = true) { self.hasMotion = hasMotion }
}

public struct Compat_Transition_ContentTransition {}

public protocol CompatTransition {
    associatedtype Body: View
    typealias Content = CompatPlaceholderContentView<Self>
    @ViewBuilder func body(content: Content, phase: CompatTransitionPhase) -> Body
    static var properties: CompatTransitionProperties { get }
    func _makeContentTransition(transition: inout Compat_Transition_ContentTransition)
}

/// 有系统等价物的转场直接使用系统实现
protocol CompatNativeTransition {
    var native: AnyTransition { get }
}

private struct CompatTransitionStage<T: CompatTransition>: ViewModifier {
    let transition: T
    let phase: CompatTransitionPhase
    func body(content: Content) -> some View {
        transition.body(content: CompatPlaceholderContentView(content), phase: phase)
    }
}

extension CompatTransition {
    public static var properties: CompatTransitionProperties { CompatTransitionProperties() }
    public func _makeContentTransition(transition: inout Compat_Transition_ContentTransition) {}

    public func apply<V: View>(content: V, phase: CompatTransitionPhase) -> some View {
        body(content: CompatPlaceholderContentView(content), phase: phase)
    }
    public func animation(_ animation: Animation?) -> some CompatTransition {
        CompatAnimatedTransition(base: self, animation: animation)
    }
    public func combined<T: CompatTransition>(with other: T) -> some CompatTransition {
        CompatCombinedTransition(a: self, b: other)
    }

    func toAnyTransition() -> AnyTransition {
        if let n = self as? any CompatNativeTransition { return n.native }
        let identity = CompatTransitionStage(transition: self, phase: .identity)
        return .asymmetric(
            insertion: .modifier(active: CompatTransitionStage(transition: self, phase: .willAppear), identity: identity),
            removal: .modifier(active: CompatTransitionStage(transition: self, phase: .didDisappear), identity: identity))
    }
}

public struct CompatAnimatedTransition<Base: CompatTransition>: CompatTransition, CompatNativeTransition {
    let base: Base
    let animation: Animation?
    var native: AnyTransition { base.toAnyTransition().animation(animation) }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        base.body(content: CompatPlaceholderContentView(content), phase: phase)
    }
}

public struct CompatCombinedTransition<A: CompatTransition, B: CompatTransition>: CompatTransition, CompatNativeTransition {
    let a: A
    let b: B
    var native: AnyTransition { a.toAnyTransition().combined(with: b.toAnyTransition()) }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        b.body(content: CompatPlaceholderContentView(a.body(content: CompatPlaceholderContentView(content), phase: phase)), phase: phase)
    }
}

public struct CompatAsymmetricTransition<Insertion: CompatTransition, Removal: CompatTransition>: CompatTransition, CompatNativeTransition {
    public var insertion: Insertion
    public var removal: Removal
    public init(insertion: Insertion, removal: Removal) {
        self.insertion = insertion
        self.removal = removal
    }
    var native: AnyTransition { .asymmetric(insertion: insertion.toAnyTransition(), removal: removal.toAnyTransition()) }
    @ViewBuilder
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        if phase == .didDisappear {
            removal.body(content: CompatPlaceholderContentView(content), phase: phase)
        } else {
            insertion.body(content: CompatPlaceholderContentView(content), phase: phase)
        }
    }
}

public struct CompatIdentityTransition: CompatTransition, CompatNativeTransition {
    public init() {}
    var native: AnyTransition { .identity }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View { content }
}

public struct CompatOpacityTransition: CompatTransition, CompatNativeTransition {
    public init() {}
    var native: AnyTransition { .opacity }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0)
    }
}

public struct CompatMoveTransition: CompatTransition, CompatNativeTransition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    var native: AnyTransition { .move(edge: edge) }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View { content }
}

public struct CompatPushTransition: CompatTransition, CompatNativeTransition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    var native: AnyTransition { .push(from: edge) }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View { content }
}

public struct CompatScaleTransition: CompatTransition, CompatNativeTransition {
    public var scale: Double
    public var anchor: UnitPoint
    public init(_ scale: Double, anchor: UnitPoint = .center) {
        self.scale = scale
        self.anchor = anchor
    }
    var native: AnyTransition { .scale(scale: scale, anchor: anchor) }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        content.scaleEffect(phase.isIdentity ? 1 : scale, anchor: anchor)
    }
}

public struct CompatOffsetTransition: CompatTransition, CompatNativeTransition {
    public var offset: CGSize
    public init(_ offset: CGSize) { self.offset = offset }
    var native: AnyTransition { .offset(offset) }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        content.offset(phase.isIdentity ? .zero : offset)
    }
}

public struct CompatBlurReplaceTransition: CompatTransition {
    public struct Configuration: Equatable {
        let raw: Int
        public static var downUp: Configuration { .init(raw: 0) }
        public static var upUp: Configuration { .init(raw: 1) }
    }
    public var configuration: Configuration
    public init(configuration: Configuration) { self.configuration = configuration }
    public func body(content: Content, phase: CompatTransitionPhase) -> some View {
        content
            .blur(radius: phase.isIdentity ? 0 : 6)
            .scaleEffect(phase.isIdentity ? 1 : (phase == .willAppear || configuration.raw == 1 ? 0.9 : 1.05))
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

extension AnyTransition {
    public init<T: CompatTransition>(_ transition: T) {
        self = transition.toAnyTransition()
    }
}

// MARK: 子视图集合

public protocol CompatContainerValueKey {
    associatedtype Value
    static var defaultValue: Value { get }
}

public struct CompatContainerValues {
    var values: [ObjectIdentifier: Any] = [:]
    public subscript<K: CompatContainerValueKey>(_ key: K.Type) -> K.Value {
        get { values[ObjectIdentifier(key)] as? K.Value ?? K.defaultValue }
        set { values[ObjectIdentifier(key)] = newValue }
    }
}

private struct CompatContainerTrait: _ViewTraitKey {
    static var defaultValue: [(inout CompatContainerValues) -> Void] { [] }
}

@frozen
public struct Compat_ContainerValueWritingModifier<Value>: ViewModifier {
    public var keyPath: WritableKeyPath<CompatContainerValues, Value>
    public var value: Value
    public init(keyPath: WritableKeyPath<CompatContainerValues, Value>, value: Value) {
        self.keyPath = keyPath
        self.value = value
    }
    public func body(content: Content) -> some View {
        let keyPath = keyPath, value = value
        return content._trait(CompatContainerTrait.self, [{ $0[keyPath: keyPath] = value }])
    }
}

public struct CompatSubview: View, Identifiable {
    public struct ID: Hashable {
        let base: AnyHashable
    }
    enum Source {
        case element(_VariadicView_Children.Element)
        case view(AnyView)
    }
    let source: Source
    public let id: ID

    init(_ e: _VariadicView_Children.Element) {
        source = .element(e)
        id = ID(base: AnyHashable(e.id))
    }
    init(whole view: AnyView) {
        source = .view(view)
        id = ID(base: AnyHashable(0))
    }

    public var containerValues: CompatContainerValues {
        var v = CompatContainerValues()
        if case .element(let e) = source { for write in e[CompatContainerTrait.self] { write(&v) } }
        return v
    }

    @ViewBuilder
    public var body: some View {
        switch source {
        case .element(let e): e
        case .view(let v): v
        }
    }
}

public struct CompatSubviewsCollection: RandomAccessCollection, View {
    var items: [CompatSubview]
    /// ForEach(sections:) 无法在 iOS 16 上把内容拆成分组时，保留原始内容；
    /// Group(subviews:) 遇到它会直接渲染原内容（保留其中原生 Section），避免 Section 套 Section 导致列表为空。
    var sectionPassthrough: AnyView? = nil
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(index: Int) -> CompatSubview { items[index] }
    public subscript(bounds: Range<Int>) -> CompatSubviewsCollectionSlice {
        CompatSubviewsCollectionSlice(items: items[bounds])
    }
    public var body: some View { ForEach(items) { $0 } }
}

public struct CompatSubviewsCollectionSlice: RandomAccessCollection, View {
    var items: ArraySlice<CompatSubview>
    public var startIndex: Int { items.startIndex }
    public var endIndex: Int { items.endIndex }
    public subscript(index: Int) -> CompatSubview { items[index] }
    public subscript(bounds: Range<Int>) -> CompatSubviewsCollectionSlice {
        CompatSubviewsCollectionSlice(items: items[bounds])
    }
    public var body: some View { ForEach(items) { $0 } }
}

public struct CompatSectionConfiguration: Identifiable {
    public struct ID: Hashable { let raw: Int }
    public let id: ID
    var values = CompatContainerValues()
    var items: [CompatSubview]
    var passthrough: AnyView? = nil
    public var containerValues: CompatContainerValues { values }
    public var header: CompatSubviewsCollection { CompatSubviewsCollection(items: []) }
    public var footer: CompatSubviewsCollection { CompatSubviewsCollection(items: []) }
    public var content: CompatSubviewsCollection { CompatSubviewsCollection(items: items, sectionPassthrough: passthrough) }
}

public struct CompatSectionCollection: RandomAccessCollection {
    var items: [CompatSectionConfiguration]
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(index: Int) -> CompatSectionConfiguration { items[index] }
}

private struct CompatVariadicRoot<Result: View>: _VariadicView_MultiViewRoot {
    let transform: ([CompatSubview]) -> Result
    func body(children: _VariadicView.Children) -> some View {
        compatDebugLog("VariadicRoot children=\(children.count) result=\(Result.self)")
        return transform(children.map { CompatSubview($0) })
    }
}

// 排查用：仅当 App 的 Documents/compat_debug.flag 存在时，把信息追加到 Documents/compat_debug.txt
let compatDebugEnabled: Bool = {
    guard let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return false }
    return FileManager.default.fileExists(atPath: d.appendingPathComponent("compat_debug.flag").path)
}()

func compatDebugLog(_ msg: @autoclosure () -> String) {
    guard compatDebugEnabled,
          let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    let url = d.appendingPathComponent("compat_debug.txt")
    let line = (msg().prefix(600) + "\n").data(using: .utf8) ?? Data()
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile(); h.write(line); try? h.close()
    } else {
        try? line.write(to: url)
    }
}

public struct CompatGroupElementsOfContent<Subviews: View, Content: View>: View {
    let base: Subviews
    let transform: (CompatSubviewsCollection) -> Content
    @ViewBuilder
    public var body: some View {
        if let c = base as? CompatSubviewsCollection, let whole = c.sectionPassthrough {
            whole
        } else {
            _VariadicView.Tree(CompatVariadicRoot { transform(CompatSubviewsCollection(items: $0)) }) { base }
        }
    }
}

public struct CompatGroupSectionsOfContent<Sections: View, Content: View>: View {
    let base: Sections
    let transform: (CompatSectionCollection) -> Content
    public var body: some View {
        _VariadicView.Tree(CompatVariadicRoot { items in
            transform(CompatSectionCollection(items: items.isEmpty ? [] : [
                CompatSectionConfiguration(id: .init(raw: 0), items: items)
            ]))
        }) { base }
    }
}

public struct CompatForEachSubviewCollection<Content>: RandomAccessCollection {
    var items: [CompatSubview]
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(index: Int) -> CompatSubview { items[index] }
}

public struct CompatForEachSectionCollection<Content>: RandomAccessCollection {
    var items: [CompatSectionConfiguration]
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(index: Int) -> CompatSectionConfiguration { items[index] }
}

private func _compatSubviews<V: View>(of view: V) -> [CompatSubview] {
    if let c = view as? CompatSubviewsCollection { return c.items }
    if let c = view as? CompatSubviewsCollectionSlice { return Array(c.items) }
    if let s = view as? CompatSubview { return [s] }
    return [CompatSubview(whole: AnyView(view))]
}

extension Group {
    @_silgen_name("$s7SwiftUI5GroupV8subviews9transformACyAA0C17ElementsOfContentVyqd__qd_0_GGqd___qd_0_AA18SubviewsCollectionVctcAHRszAA4ViewRd__AaLRd_0_r0_lufC")
    public static func _compatInit<Base: View, Result: View>(
        subviews view: Base, transform: @escaping (CompatSubviewsCollection) -> Result
    ) -> Group<CompatGroupElementsOfContent<Base, Result>> where Content == CompatGroupElementsOfContent<Base, Result> {
        Group { CompatGroupElementsOfContent(base: view, transform: transform) }
    }

    @_silgen_name("$s7SwiftUI5GroupV8sections9transformACyAA0C17SectionsOfContentVyqd__qd_0_GGqd___qd_0_AA17SectionCollectionVctcAHRszAA4ViewRd__AaLRd_0_r0_lufC")
    public static func _compatInit<Base: View, Result: View>(
        sections view: Base, transform: @escaping (CompatSectionCollection) -> Result
    ) -> Group<CompatGroupSectionsOfContent<Base, Result>> where Content == CompatGroupSectionsOfContent<Base, Result> {
        Group { CompatGroupSectionsOfContent(base: view, transform: transform) }
    }
}

extension ForEach where Data == CompatForEachSubviewCollection<Content>, ID == CompatSubview.ID, Content: View {
    @_silgen_name("$s7SwiftUI7ForEachV8subviews7contentACyAA0cD17SubviewCollectionVyq0_GAA0G0V2IDVq0_Gqd___q0_AJctcAHRszALRs_AA4ViewR0_AaNRd__lufC")
    public static func _compatInit<V: View>(subviews view: V, content: @escaping (CompatSubview) -> Content) -> ForEach<Data, ID, Content> {
        let items = _compatSubviews(of: view)
        compatDebugLog("ForEach(subviews:) view=\(V.self) items=\(items.count)")
        return ForEach(CompatForEachSubviewCollection<Content>(items: items), id: \.id, content: content)
    }
}

extension ForEach where Data == CompatForEachSectionCollection<Content>, ID == CompatSectionConfiguration.ID, Content: View {
    @_silgen_name("$s7SwiftUI7ForEachV8sections7contentACyAA0cD17SectionCollectionVyq0_GAA0G13ConfigurationV2IDVq0_Gqd___q0_AJctcAHRszALRs_AA4ViewR0_AaNRd__lufC")
    public static func _compatInit<V: View>(
        sections view: V, content: @escaping (CompatSectionConfiguration) -> Content
    ) -> ForEach<Data, ID, Content> {
        var section = CompatSectionConfiguration(id: .init(raw: 0), items: _compatSubviews(of: view))
        if !(view is CompatSubviewsCollection), !(view is CompatSubviewsCollectionSlice), !(view is CompatSubview) {
            section.passthrough = AnyView(view)
        }
        compatDebugLog("ForEach(sections:) view=\(V.self) items=\(section.items.count) passthrough=\(section.passthrough != nil)")
        return ForEach(CompatForEachSectionCollection<Content>(items: [section]), id: \.id, content: content)
    }
}

// MARK: 弹簧与曲线

extension CompatSpring: Hashable {
    public static func == (l: Self, r: Self) -> Bool { l.duration == r.duration && l.bounce == r.bounce }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(duration)
        hasher.combine(bounce)
    }

    private var omega: Double { 2 * .pi / max(duration, 0.0001) }
    public var dampingRatio: Double { bounce >= 0 ? 1 - bounce : 1 / max(1 + bounce, 0.0001) }
    public var response: Double { duration }
    public var mass: Double { 1 }
    public var stiffness: Double { omega * omega }
    public var damping: Double { 2 * dampingRatio * omega }

    private static func bounce(ratio: Double) -> Double { ratio <= 1 ? 1 - ratio : 1 / ratio - 1 }

    public init(mass: Double = 1.0, stiffness: Double, damping: Double, allowOverDamping: Bool = false) {
        var ratio = damping / (2 * (stiffness * mass).squareRoot())
        if !allowOverDamping { ratio = min(ratio, 1) }
        self.init(duration: 2 * .pi * (mass / stiffness).squareRoot(), bounce: Self.bounce(ratio: ratio))
    }

    public init(settlingDuration: TimeInterval, dampingRatio: Double, epsilon: Double = 0.001) {
        let ratio = max(dampingRatio, 0.0001)
        let w = -log(epsilon) / (ratio * max(settlingDuration, 0.0001))
        self.init(duration: 2 * .pi / w, bounce: Self.bounce(ratio: ratio))
    }

    /// 位移系数：y(t) = a·y0 + b·v0，y'(t) = c·y0 + d·v0
    private func coefficients(_ t: Double) -> (a: Double, b: Double, c: Double, d: Double) {
        let w = omega, z = dampingRatio, e = exp(-z * w * t)
        if abs(z - 1) < 1e-6 { return (e * (1 + w * t), e * t, -e * w * w * t, e * (1 - w * t)) }
        let wd = w * abs(1 - z * z).squareRoot()
        let s = z < 1 ? sin(wd * t) : sinh(wd * t), k = z < 1 ? cos(wd * t) : cosh(wd * t)
        return (e * (k + z * w / wd * s), e * s / wd, -e * w * w / wd * s, e * (k - z * w / wd * s))
    }

    public func velocity<V: VectorArithmetic>(target: V, initialVelocity: V = .zero, time: TimeInterval) -> V {
        let k = coefficients(time)
        var x = target, v = initialVelocity
        x.scale(by: -k.c)
        v.scale(by: k.d)
        return x + v
    }

    func position<V: VectorArithmetic>(target: V, initialVelocity: V, time: TimeInterval) -> V {
        let k = coefficients(time)
        var x = target, v = initialVelocity
        x.scale(by: 1 - k.a)
        v.scale(by: k.b)
        return x + v
    }

    public func update<V: VectorArithmetic>(value: inout V, velocity: inout V, target: V, deltaTime: TimeInterval) {
        let delta = target - value
        let next = value + position(target: delta, initialVelocity: velocity, time: deltaTime)
        velocity = self.velocity(target: delta, initialVelocity: velocity, time: deltaTime)
        value = next
    }

    public func settlingDuration<V: VectorArithmetic>(target: V, initialVelocity: V = .zero, epsilon: Double) -> TimeInterval {
        let size = max((target.magnitudeSquared + initialVelocity.magnitudeSquared).squareRoot(), epsilon)
        return max(0, -log(epsilon / size) / (min(dampingRatio, 1) * omega))
    }

    public func value<V: Animatable>(fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval) -> V {
        var out = toValue
        out.animatableData = fromValue.animatableData + position(
            target: toValue.animatableData - fromValue.animatableData,
            initialVelocity: initialVelocity.animatableData, time: time)
        return out
    }

    public func velocity<V: Animatable>(fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval) -> V {
        var out = toValue
        out.animatableData = velocity(target: toValue.animatableData - fromValue.animatableData,
                                      initialVelocity: initialVelocity.animatableData, time: time)
        return out
    }
}

public struct CompatUnitCurve: Hashable, Sendable {
    var x1: Double, y1: Double, x2: Double, y2: Double

    public static func bezier(startControlPoint a: UnitPoint, endControlPoint b: UnitPoint) -> CompatUnitCurve {
        .init(x1: Double(a.x), y1: Double(a.y), x2: Double(b.x), y2: Double(b.y))
    }
    public static var linear: CompatUnitCurve { .init(x1: 0, y1: 0, x2: 1, y2: 1) }
    public static var easeIn: CompatUnitCurve { .init(x1: 0.42, y1: 0, x2: 1, y2: 1) }
    public static var easeOut: CompatUnitCurve { .init(x1: 0, y1: 0, x2: 0.58, y2: 1) }
    public static var easeInOut: CompatUnitCurve { .init(x1: 0.42, y1: 0, x2: 0.58, y2: 1) }

    public var inverse: CompatUnitCurve { .init(x1: y1, y1: x1, x2: y2, y2: x2) }

    private func at(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }
    private func slope(_ a: Double, _ b: Double, _ t: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b)
    }
    private func solve(_ x: Double) -> Double {
        var lo = 0.0, hi = 1.0
        for _ in 0..<40 {
            let m = (lo + hi) / 2
            if at(x1, x2, m) < x { lo = m } else { hi = m }
        }
        return (lo + hi) / 2
    }
    public func value(at progress: Double) -> Double {
        if progress <= 0 { return 0 }
        if progress >= 1 { return 1 }
        return at(y1, y2, solve(progress))
    }
    public func velocity(at progress: Double) -> Double {
        let t = solve(min(max(progress, 0), 1))
        let dx = slope(x1, x2, t)
        return dx == 0 ? 0 : slope(y1, y2, t) / dx
    }
}

extension Animation {
    @_silgen_name("$s7SwiftUI9AnimationV6spring_13blendDurationAcA6SpringV_SdtFZ")
    public static func _compatSpring(_ spring: CompatSpring, blendDuration: TimeInterval) -> Animation {
        .spring(response: spring.response, dampingFraction: spring.dampingRatio, blendDuration: blendDuration)
    }

    @_silgen_name("$s7SwiftUI9AnimationV11timingCurve_8durationAcA04UnitE0V_SdtFZ")
    public static func _compatTiming(_ curve: CompatUnitCurve, duration: TimeInterval) -> Animation {
        .timingCurve(curve.x1, curve.y1, curve.x2, curve.y2, duration: duration)
    }

    /// iOS 16 不支持自定义动画曲线，用系统弹簧代替
    @_silgen_name("$s7SwiftUI9AnimationVyACxcAA06CustomC0RzlufC")
    public static func _compatCustom<A: CompatCustomAnimation>(_ base: A) -> Animation { .spring() }
}

public struct CompatAnimationContext<Value: VectorArithmetic> {
    public var isLogicallyComplete: Bool = false
    public var environment: EnvironmentValues
}

public protocol CompatCustomAnimation: Hashable {
    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout CompatAnimationContext<V>) -> V?
    func velocity<V: VectorArithmetic>(value: V, time: TimeInterval, context: CompatAnimationContext<V>) -> V?
    func shouldMerge<V: VectorArithmetic>(
        previous: Animation, value: V, time: TimeInterval, context: inout CompatAnimationContext<V>
    ) -> Bool
}

extension CompatCustomAnimation {
    public func velocity<V: VectorArithmetic>(value: V, time: TimeInterval, context: CompatAnimationContext<V>) -> V? { nil }
    public func shouldMerge<V: VectorArithmetic>(
        previous: Animation, value: V, time: TimeInterval, context: inout CompatAnimationContext<V>
    ) -> Bool { false }
}

// MARK: 分阶段动画

public struct CompatPhaseAnimator<Phase: Equatable, Content: View>: View {
    let phases: [Phase]
    let trigger: AnyHashableBox?
    let content: (Phase) -> Content
    let animation: (Phase) -> Animation?
    @State private var index = 0
    @State private var run: Task<Void, Never>?

    /// 只需判断触发值是否变化
    struct AnyHashableBox: Equatable {
        let value: Any
        let equals: (Any) -> Bool
        static func == (l: Self, r: Self) -> Bool { l.equals(r.value) }
    }

    public init<S: Sequence, T: Equatable>(
        _ phases: S, trigger: T, @ViewBuilder content: @escaping (Phase) -> Content,
        animation: @escaping (Phase) -> Animation? = { _ in .default }
    ) where S.Element == Phase {
        self.phases = Array(phases)
        self.trigger = AnyHashableBox(value: trigger, equals: { ($0 as? T) == trigger })
        self.content = content
        self.animation = animation
    }

    private func play() {
        run?.cancel()
        guard phases.count > 1 else { return }
        run = Task { @MainActor in
            for i in Array(phases.indices.dropFirst()) + [0] {
                if Task.isCancelled { return }
                withAnimation(animation(phases[i])) { index = i }
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
        }
    }

    @ViewBuilder
    public var body: some View {
        if phases.indices.contains(index) {
            content(phases[index]).onChange(of: trigger) { _ in play() }
        }
    }
}

/// 关键帧动画：显示起始状态
public struct CompatKeyframeAnimator<Value, KeyframePath: CompatKeyframes, Content: View>: View where KeyframePath.Value == Value {
    let initialValue: Value
    let content: (Value) -> Content

    public init(
        initialValue: Value, repeating: Bool = true, @ViewBuilder content: @escaping (Value) -> Content,
        @CompatKeyframesBuilder<Value> keyframes: @escaping (Value) -> KeyframePath
    ) {
        self.initialValue = initialValue
        self.content = content
    }
    public init<T: Equatable>(
        initialValue: Value, trigger: T, @ViewBuilder content: @escaping (Value) -> Content,
        @CompatKeyframesBuilder<Value> keyframes: @escaping (Value) -> KeyframePath
    ) {
        self.initialValue = initialValue
        self.content = content
    }
    public var body: some View { content(initialValue) }
}

extension CompatKeyframeTimeline {
    public func value(progress: Double) -> Value { value(time: progress * duration) }
}

extension View {
    public func _c_keyframeAnimator<Value, C: View, Tracks: CompatKeyframes>(
        initialValue: Value, repeating: Bool = true,
        @ViewBuilder content: @escaping @Sendable (CompatPlaceholderContentView<Self>, Value) -> C,
        @CompatKeyframesBuilder<Value> keyframes: @escaping (Value) -> Tracks
    ) -> some View where Tracks.Value == Value {
        AnyView(content(CompatPlaceholderContentView(self), initialValue))
    }
}

// MARK: 旋转手势

public struct CompatRotateGesture: Gesture {
    public struct Value: Equatable {
        public var time: Date
        public var rotation: Angle
        public var velocity: Angle
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint
    }
    public var minimumAngleDelta: Angle
    public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
    public var body: AnyGesture<Value> {
        AnyGesture(RotationGesture(minimumAngleDelta: minimumAngleDelta).map {
            Value(time: Date(), rotation: $0, velocity: .zero, startAnchor: .center, startLocation: .zero)
        })
    }
}
