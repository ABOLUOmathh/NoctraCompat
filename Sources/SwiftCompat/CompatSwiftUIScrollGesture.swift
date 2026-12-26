import Foundation
import SwiftUI
import CoreGraphics

// ============================================================================
// SwiftUI iOS 17+ 坐标、手势、转场、滚动、特效、着色器、关键帧动画兼容层
// ============================================================================

// ----------------------------------------------------------------------------
// 1. CoordinateSpaceProtocol + Local/Global/NamedCoordinateSpace + 手势 + GeometryProxy
// ----------------------------------------------------------------------------
public protocol CompatCoordinateSpaceProtocol {
    var _c_coordinateSpace: CoordinateSpace { get }
}

public struct CompatLocalCoordinateSpace: CompatCoordinateSpaceProtocol {
    public init() {}
    public var _c_coordinateSpace: CoordinateSpace { .local }
}

public struct CompatGlobalCoordinateSpace: CompatCoordinateSpaceProtocol {
    public init() {}
    public var _c_coordinateSpace: CoordinateSpace { .global }
}

public struct CompatNamedCoordinateSpace: CompatCoordinateSpaceProtocol, Equatable {
    public let _name: AnyHashable
    public init<T: Hashable>(_ name: T) {
        self._name = AnyHashable(name)
    }
    public var _c_coordinateSpace: CoordinateSpace { .named(_name) }
}

extension CompatCoordinateSpaceProtocol where Self == CompatLocalCoordinateSpace {
    public static var local: CompatLocalCoordinateSpace { CompatLocalCoordinateSpace() }
}

extension CompatCoordinateSpaceProtocol where Self == CompatGlobalCoordinateSpace {
    public static var global: CompatGlobalCoordinateSpace { CompatGlobalCoordinateSpace() }
}

extension CompatCoordinateSpaceProtocol where Self == CompatNamedCoordinateSpace {
    public static var scrollView: CompatNamedCoordinateSpace { CompatNamedCoordinateSpace("_compat_scrollView") }
    public static func scrollView(axis: Axis) -> CompatNamedCoordinateSpace { CompatNamedCoordinateSpace("_compat_scrollView_\(axis)") }
    public static func named<T: Hashable>(_ name: T) -> CompatNamedCoordinateSpace { CompatNamedCoordinateSpace(name) }
}

extension GeometryProxy {
    public func _c_frame<T: CompatCoordinateSpaceProtocol>(in coordinateSpace: T) -> CGRect {
        self.frame(in: coordinateSpace._c_coordinateSpace)
    }

    public func _c_bounds(of coordinateSpace: CompatNamedCoordinateSpace) -> CGRect? {
        CGRect(origin: .zero, size: self.size)
    }
}

extension DragGesture {
    public init<T: CompatCoordinateSpaceProtocol>(
        _c_minimumDistance minimumDistance: CGFloat = 10,
        coordinateSpace: T
    ) {
        self.init(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace._c_coordinateSpace)
    }
}

extension SpatialTapGesture {
    public init<T: CompatCoordinateSpaceProtocol>(
        _c_count count: Int = 1,
        coordinateSpace: T
    ) {
        self.init(count: count, coordinateSpace: coordinateSpace._c_coordinateSpace)
    }
}

extension View {
    public func _c_onTapGesture<T: CompatCoordinateSpaceProtocol>(
        count: Int = 1,
        coordinateSpace: T,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        self.onTapGesture(count: count, coordinateSpace: coordinateSpace._c_coordinateSpace, perform: action)
    }
}

public struct CompatMagnifyGesture: Gesture {
    public struct Value: Equatable {
        public var time: Date = Date()
        public var magnification: CGFloat = 1.0
        public var velocity: CGFloat = 0.0
        public var startAnchor: UnitPoint = .center
        public var startLocation: CGPoint = .zero
    }

    public var minimumScaleDelta: CGFloat

    public init(minimumScaleDelta: CGFloat = 0.01) {
        self.minimumScaleDelta = minimumScaleDelta
    }

    public var body: AnyGesture<Value> {
        AnyGesture(
            MagnificationGesture(minimumScaleDelta: minimumScaleDelta)
                .map { scale in
                    Value(magnification: scale)
                }
        )
    }
}

// ----------------------------------------------------------------------------
// 2. Transition 协议与具体转场类型 -> 映射到 iOS 16 原生 AnyTransition
// ----------------------------------------------------------------------------
// ----------------------------------------------------------------------------
// 3. ScrollView iOS 17+ 体系 (ScrollTarget / ScrollPosition / ContentMargins / ScrollTransition 等)
// ----------------------------------------------------------------------------
public struct CompatScrollTarget {
    public var rect: CGRect
    public var anchor: UnitPoint?
    public init(rect: CGRect = .zero, anchor: UnitPoint? = nil) {
        self.rect = rect
        self.anchor = anchor
    }
}

public struct CompatScrollTargetBehaviorContext {
    public var originalTarget: CompatScrollTarget = CompatScrollTarget()
    public var velocity: CGVector = .zero
    public var contentSize: CGSize = .zero
    public var containerSize: CGSize = .zero
    public var axes: Axis.Set = .vertical
}

public protocol CompatScrollTargetBehavior {
    func updateTarget(_ target: inout CompatScrollTarget, context: CompatScrollTargetBehaviorContext)
    static func _makeInputs(_ value: _GraphValue<Self>, inputs: inout _ViewInputs)
}

extension CompatScrollTargetBehavior {
    public static func _makeInputs(_ value: _GraphValue<Self>, inputs: inout _ViewInputs) {}
}

public struct CompatViewAlignedScrollTargetBehavior: CompatScrollTargetBehavior {
    public struct LimitBehavior {
        public let raw: Int
        public static var automatic: LimitBehavior { LimitBehavior(raw: 0) }
        public static var always: LimitBehavior { LimitBehavior(raw: 1) }
        public static var never: LimitBehavior { LimitBehavior(raw: 2) }
    }

    public var limitBehavior: LimitBehavior
    public init(limitBehavior: LimitBehavior = .automatic) {
        self.limitBehavior = limitBehavior
    }

    public func updateTarget(_ target: inout CompatScrollTarget, context: CompatScrollTargetBehaviorContext) {}
}

public struct CompatPagingScrollTargetBehavior: CompatScrollTargetBehavior {
    public init() {}
    public func updateTarget(_ target: inout CompatScrollTarget, context: CompatScrollTargetBehaviorContext) {}
}

public struct CompatScrollBounceBehavior {
    public let raw: Int
    public static var automatic: CompatScrollBounceBehavior { .init(raw: 0) }
    public static var always: CompatScrollBounceBehavior { .init(raw: 1) }
    public static var basedOnSize: CompatScrollBounceBehavior { .init(raw: 2) }
}

public struct CompatContentMarginPlacement {
    public let raw: Int
    public static var automatic: CompatContentMarginPlacement { .init(raw: 0) }
    public static var scrollContent: CompatContentMarginPlacement { .init(raw: 1) }
    public static var scrollIndicators: CompatContentMarginPlacement { .init(raw: 2) }
}

public enum CompatScrollTransitionPhase: Equatable {
    case topLeading
    case identity
    case bottomTrailing

    public var isIdentity: Bool { self == .identity }
    public var value: Double {
        switch self {
        case .topLeading: return -1.0
        case .identity: return 0.0
        case .bottomTrailing: return 1.0
        }
    }
}

public struct CompatScrollTransitionConfiguration {
    public struct Threshold {
        public let value: Double
        public static func visible(_ amount: Double) -> Threshold { Threshold(value: amount) }
    }

    public var thresholdValue: Double = 0
    public init() {}
    public static var identity: CompatScrollTransitionConfiguration { .init() }
    public static var interactive: CompatScrollTransitionConfiguration { .init() }
    public static func animated(_ animation: Animation = .default) -> CompatScrollTransitionConfiguration { .init() }
    public func threshold(_ threshold: Threshold) -> CompatScrollTransitionConfiguration {
        var copy = self
        copy.thresholdValue = threshold.value
        return copy
    }
}

// ----------------------------------------------------------------------------
// 4. VisualEffect & Metal Shader (安全透传，保证布局不崩溃)
// ----------------------------------------------------------------------------
public struct CompatShader {
    public struct Argument {
        public let kind: Int
        public static var boundingRect: Argument { .init(kind: 0) }
        public static func _float(_ x: Float) -> Argument { .init(kind: 1) }
        public static func _float2(_ x: Float, _ y: Float) -> Argument { .init(kind: 2) }
        public static func color(_ color: Color) -> Argument { .init(kind: 3) }
    }
    public init() {}
}

@dynamicCallable
public struct CompatShaderFunction {
    public let name: String
    public init(name: String) { self.name = name }
    public func dynamicallyCall(withArguments args: [CompatShader.Argument]) -> CompatShader {
        CompatShader()
    }
}

@dynamicMemberLookup
public struct CompatShaderLibrary {
    public static subscript(dynamicMember name: String) -> CompatShaderFunction {
        CompatShaderFunction(name: name)
    }
}

public protocol CompatVisualEffect {}

public struct CompatEmptyVisualEffect: CompatVisualEffect {
    public init() {}
}

/// visualEffect 闭包里叠加的效果，按调用顺序记录，取得视图尺寸后再换算成变换
public enum CompatVisualEffectOp: Equatable {
    case offset(CGFloat, CGFloat)
    case scale(CGFloat, CGFloat, UnitPoint)
    case rotation(Double, UnitPoint)
    case opacity(Double)
}

public struct CompatAppliedVisualEffect: CompatVisualEffect {
    public var ops: [CompatVisualEffectOp]
    public init() { ops = [] }
    public init(ops: [CompatVisualEffectOp]) { self.ops = ops }
}

extension CompatVisualEffect {
    var _c_veOps: [CompatVisualEffectOp] { (self as? CompatAppliedVisualEffect)?.ops ?? [] }
    func _c_veAdding(_ op: CompatVisualEffectOp) -> CompatAppliedVisualEffect {
        CompatAppliedVisualEffect(ops: _c_veOps + [op])
    }
    public func _c_layerEffect(_ shader: CompatShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some CompatVisualEffect {
        CompatAppliedVisualEffect(ops: _c_veOps)
    }
    public func _c_scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some CompatVisualEffect {
        _c_veAdding(.scale(s, s, anchor))
    }
    public func _c_rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some CompatVisualEffect {
        _c_veAdding(.rotation(angle.radians, anchor))
    }
    public func _c_rotation3DEffect(
        _ angle: Angle,
        axis: (x: CGFloat, y: CGFloat, z: CGFloat),
        anchor: UnitPoint = .center,
        anchorZ: CGFloat = 0,
        perspective: CGFloat = 1
    ) -> some CompatVisualEffect {
        CompatAppliedVisualEffect(ops: _c_veOps)
    }
    public func _c_offset(x: CGFloat = 0, y: CGFloat = 0) -> some CompatVisualEffect {
        _c_veAdding(.offset(x, y))
    }
    public func _c_opacity(_ opacity: Double) -> some CompatVisualEffect {
        _c_veAdding(.opacity(opacity))
    }
}

/// 换算结果：相对视图左上角的变换与不透明度
struct CompatVisualEffectResult: Equatable {
    var transform: CGAffineTransform = .identity
    var opacity: Double = 1
    var set = false
    init() {}
    init(ops: [CompatVisualEffectOp], size: CGSize) {
        set = true
        for op in ops {
            switch op {
            case let .offset(x, y):
                transform = transform.concatenating(CGAffineTransform(translationX: x, y: y))
            case let .scale(sx, sy, a):
                let ax = a.x * size.width, ay = a.y * size.height
                transform = transform.concatenating(CGAffineTransform(translationX: -ax, y: -ay))
                    .concatenating(CGAffineTransform(scaleX: sx, y: sy))
                    .concatenating(CGAffineTransform(translationX: ax, y: ay))
            case let .rotation(r, a):
                let ax = a.x * size.width, ay = a.y * size.height
                transform = transform.concatenating(CGAffineTransform(translationX: -ax, y: -ay))
                    .concatenating(CGAffineTransform(rotationAngle: r))
                    .concatenating(CGAffineTransform(translationX: ax, y: ay))
            case let .opacity(o):
                opacity *= o
            }
        }
    }
}

struct CompatVisualEffectKey: PreferenceKey {
    static var defaultValue: CompatVisualEffectResult { CompatVisualEffectResult() }
    static func reduce(value: inout CompatVisualEffectResult, nextValue: () -> CompatVisualEffectResult) {
        let n = nextValue()
        if n.set { value = n }
    }
}

/// iOS 17 visualEffect：按视图自身几何计算效果，只影响绘制、不影响布局
struct CompatVisualEffectModifier<E: CompatVisualEffect>: ViewModifier {
    let effect: (CompatEmptyVisualEffect, GeometryProxy) -> E
    @State private var result = CompatVisualEffectResult()
    func body(content: Content) -> some View {
        content
            .transformPreference(CompatVisualEffectKey.self) { $0 = CompatVisualEffectResult() }
            .transformEffect(result.transform)
            .opacity(result.opacity)
            .background(GeometryReader { proxy in
                Color.clear.preference(
                    key: CompatVisualEffectKey.self,
                    value: CompatVisualEffectResult(ops: effect(CompatEmptyVisualEffect(), proxy)._c_veOps, size: proxy.size))
            }.allowsHitTesting(false))
            .onPreferenceChange(CompatVisualEffectKey.self) { v in
                if v.set && v != result { result = v }
            }
            .transformPreference(CompatVisualEffectKey.self) { $0 = CompatVisualEffectResult() }
    }
}

// ----------------------------------------------------------------------------
// 5. ScrollView / VisualEffect / Shader / ContainerRelativeFrame 视图修饰符
// ----------------------------------------------------------------------------
extension View {
    public func _c_colorEffect(_ shader: CompatShader, isEnabled: Bool = true) -> some View {
        self
    }

    public func _c_layerEffect(_ shader: CompatShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some View {
        self
    }

    public func _c_visualEffect<E: CompatVisualEffect>(
        _ effect: @escaping @Sendable (CompatEmptyVisualEffect, GeometryProxy) -> E
    ) -> some View {
        self.modifier(CompatVisualEffectModifier(effect: effect))
    }

    public func _c_contentMargins(
        _ length: CGFloat,
        for placement: CompatContentMarginPlacement = .automatic
    ) -> some View {
        self.padding(placement.raw == 2 ? CGFloat(0) : length)
    }

    public func _c_contentMargins(
        _ edges: Edge.Set = .all,
        _ length: CGFloat?,
        for placement: CompatContentMarginPlacement = .automatic
    ) -> some View {
        self.padding(edges, (placement.raw == 2 ? CGFloat(0) : (length ?? CGFloat(0))))
    }

    public func _c_scrollPosition<ID: Hashable>(
        id: Binding<ID?>,
        anchor: UnitPoint? = nil
    ) -> some View {
        self
    }

    public func _c_scrollTransition<E: CompatVisualEffect>(
        _ configuration: CompatScrollTransitionConfiguration = .interactive,
        axis: Axis? = nil,
        transition: @escaping @Sendable (CompatEmptyVisualEffect, CompatScrollTransitionPhase) -> E
    ) -> some View {
        self
    }

    public func _c_scrollClipDisabled(_ disabled: Bool = true) -> some View {
        self
    }

    public func _c_scrollTargetLayout(isEnabled: Bool = true) -> some View {
        self
    }

    public func _c_defaultScrollAnchor(_ anchor: UnitPoint?) -> some View {
        self.modifier(CompatDefaultAnchorModifier(anchor: anchor, initial: true, follow: true))
    }

    public func _c_scrollBounceBehavior(
        _ behavior: CompatScrollBounceBehavior,
        axes: Axis.Set = [.vertical]
    ) -> some View {
        self
    }

    public func _c_scrollTargetBehavior<B: CompatScrollTargetBehavior>(_ behavior: B) -> some View {
        self
    }

    public func _c_containerRelativeFrame(
        _ axes: Axis.Set,
        alignment: Alignment = .center,
        _ length: @escaping (CGFloat, Axis) -> CGFloat
    ) -> some View {
        self
    }
}

// ----------------------------------------------------------------------------
// 6. Spring / UnitCurve / KeyframeAnimator / PhaseAnimator
// ----------------------------------------------------------------------------
public struct CompatSpring {
    public var duration: TimeInterval
    public var bounce: Double
    public init(duration: TimeInterval = 0.5, bounce: Double = 0.0) {
        self.duration = duration
        self.bounce = bounce
    }
    public init(response: Double, dampingRatio: Double) {
        self.duration = response
        self.bounce = max(-1, min(1, 1.0 - dampingRatio))
    }

    public var settlingDuration: TimeInterval {
        max(0.05, duration)
    }

    public func value<V: VectorArithmetic>(
        target: V,
        initialVelocity: V = .zero,
        time: TimeInterval
    ) -> V {
        position(target: target, initialVelocity: initialVelocity, time: max(0, time))
    }
}

public protocol CompatKeyframeTrackContent<Value> {
    associatedtype Value: Animatable
}

public protocol CompatKeyframes<Value> {
    associatedtype Value
}

public struct CompatLinearKeyframe<Value: Animatable>: CompatKeyframeTrackContent {
    public init(_ to: Value, duration: TimeInterval, timingCurve: CompatUnitCurve = .linear) {}
}

public struct CompatCubicKeyframe<Value: Animatable>: CompatKeyframeTrackContent {
    public init(_ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil) {}
}

public struct CompatSpringKeyframe<Value: Animatable>: CompatKeyframeTrackContent {
    public init(_ to: Value, duration: TimeInterval? = nil, spring: CompatSpring = CompatSpring(), startVelocity: Value? = nil) {}
}

public struct CompatMoveKeyframe<Value: Animatable>: CompatKeyframeTrackContent {
    public init(_ to: Value) {}
}

public struct CompatEmptyTrackContent<Value: Animatable>: CompatKeyframeTrackContent {
    public init() {}
}

@resultBuilder
public struct CompatKeyframeTrackContentBuilder<Value: Animatable> {
    public static func buildExpression<K: CompatKeyframeTrackContent>(_ content: K) -> K where K.Value == Value {
        content
    }
    public static func buildPartialBlock<K: CompatKeyframeTrackContent>(first: K) -> K where K.Value == Value {
        first
    }
    public static func buildPartialBlock<A: CompatKeyframeTrackContent, B: CompatKeyframeTrackContent>(
        accumulated: A,
        next: B
    ) -> some CompatKeyframeTrackContent<Value> where A.Value == Value, B.Value == Value {
        CompatEmptyTrackContent<Value>()
    }
}

public struct CompatKeyframeTrack<Root, TrackValue: Animatable, Content: CompatKeyframeTrackContent>: CompatKeyframes where Content.Value == TrackValue {
    public typealias Value = Root

    public init(
        _ keyPath: WritableKeyPath<Root, TrackValue>,
        @CompatKeyframeTrackContentBuilder<TrackValue> content: () -> Content
    ) {}

    public init(
        @CompatKeyframeTrackContentBuilder<TrackValue> content: () -> Content
    ) where Root == TrackValue {}
}

public struct CompatEmptyKeyframes<Value>: CompatKeyframes {
    public init() {}
}

@resultBuilder
public struct CompatKeyframesBuilder<Value> {
    public static func buildExpression<K: CompatKeyframes>(_ content: K) -> K where K.Value == Value {
        content
    }
    public static func buildFinalResult<K: CompatKeyframes>(_ content: K) -> K where K.Value == Value {
        content
    }
    public static func buildPartialBlock<K: CompatKeyframes>(first: K) -> K where K.Value == Value {
        first
    }
    public static func buildPartialBlock<A: CompatKeyframes, B: CompatKeyframes>(
        accumulated: A,
        next: B
    ) -> some CompatKeyframes<Value> where A.Value == Value, B.Value == Value {
        CompatEmptyKeyframes<Value>()
    }

    public static func buildExpression<K: CompatKeyframeTrackContent>(_ content: K) -> K where K.Value == Value {
        content
    }
    public static func buildPartialBlock<K: CompatKeyframeTrackContent>(first: K) -> K where K.Value == Value {
        first
    }
    public static func buildPartialBlock<A: CompatKeyframeTrackContent, B: CompatKeyframeTrackContent>(
        accumulated: A,
        next: B
    ) -> some CompatKeyframeTrackContent<Value> where A.Value == Value, B.Value == Value {
        CompatEmptyTrackContent<Value>()
    }
    public static func buildFinalResult<K: CompatKeyframeTrackContent>(_ content: K) -> CompatKeyframeTrack<Value, Value, K> where K.Value == Value {
        CompatKeyframeTrack { content }
    }
}

public struct CompatKeyframeTimeline<Value> {
    public let initialValue: Value
    public let duration: TimeInterval

    public init<K: CompatKeyframes>(
        initialValue: Value,
        @CompatKeyframesBuilder<Value> content: () -> K
    ) where K.Value == Value {
        self.initialValue = initialValue
        self.duration = 0.5
    }

    public func value(time: TimeInterval) -> Value {
        initialValue
    }
}

extension View {
    public func _c_phaseAnimator<Phase: Equatable, Phases: Sequence, Trigger: Equatable, Content: View>(
        _ phases: Phases,
        trigger: Trigger,
        @ViewBuilder content: @escaping (CompatPlaceholderContentView<Self>, Phase) -> Content,
        animation: @escaping (Phase) -> Animation? = { _ in .default }
    ) -> some View where Phases.Element == Phase {
        Group {
            if let first = phases.first(where: { _ in true }) {
                content(CompatPlaceholderContentView(self), first)
            } else {
                self
            }
        }
    }

    public func _c_keyframeAnimator<Value, Trigger: Equatable, Content: View, Tracks: CompatKeyframes>(
        initialValue: Value,
        trigger: Trigger,
        @ViewBuilder content: @escaping @Sendable (CompatPlaceholderContentView<Self>, Value) -> Content,
        @CompatKeyframesBuilder<Value> keyframes: @escaping (Value) -> Tracks
    ) -> some View where Tracks.Value == Value {
        AnyView(content(CompatPlaceholderContentView(self), initialValue))
    }
}
