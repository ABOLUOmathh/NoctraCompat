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

public struct CompatSpatialTapGesture: Gesture {
    public var count: Int
    public init<T: CompatCoordinateSpaceProtocol>(
        count: Int = 1,
        coordinateSpace: T = .local
    ) {
        self.count = count
    }

    public struct Value: Equatable, @unchecked Sendable {
        public var location: CGPoint
    }

    /// 点击判定交给 TapGesture，触点位置由同时进行的零距离拖动给出（iOS 15 的 TapGesture 不带位置）
    public var body: AnyGesture<Value> {
        AnyGesture(
            TapGesture(count: count)
                .simultaneously(with: DragGesture(minimumDistance: 0))
                .map { Value(location: $0.second?.location ?? .zero) }
        )
    }
}

extension View {
    public func _c_onTapGesture<T: CompatCoordinateSpaceProtocol>(
        count: Int = 1,
        coordinateSpace: T,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        self.onTapGesture(count: count) {
            action(.zero)
        }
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
public protocol CompatTransition {
    func _c_toAnyTransition() -> AnyTransition
}

public struct CompatCombinedTransition<A: CompatTransition, B: CompatTransition>: CompatTransition {
    let a: A
    let b: B
    public func _c_toAnyTransition() -> AnyTransition {
        a._c_toAnyTransition().combined(with: b._c_toAnyTransition())
    }
}

extension CompatTransition {
    public func combined<T: CompatTransition>(with other: T) -> some CompatTransition {
        CompatCombinedTransition(a: self, b: other)
    }
}

public struct CompatIdentityTransition: CompatTransition {
    public init() {}
    public func _c_toAnyTransition() -> AnyTransition { .identity }
}

public struct CompatOpacityTransition: CompatTransition {
    public init() {}
    public func _c_toAnyTransition() -> AnyTransition { .opacity }
}

public struct CompatMoveTransition: CompatTransition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    public func _c_toAnyTransition() -> AnyTransition { .move(edge: edge) }
}

public struct CompatScaleTransition: CompatTransition {
    public var scale: Double
    public var anchor: UnitPoint
    public init(_ scale: Double, anchor: UnitPoint = .center) {
        self.scale = scale
        self.anchor = anchor
    }
    public func _c_toAnyTransition() -> AnyTransition { .scale(scale: scale, anchor: anchor) }
}

public struct CompatOffsetTransition: CompatTransition {
    public var offset: CGSize
    public init(_ offset: CGSize) { self.offset = offset }
    public func _c_toAnyTransition() -> AnyTransition { .offset(offset) }
}

extension AnyTransition {
    public init<T: CompatTransition>(_ transition: T) {
        self = transition._c_toAnyTransition()
    }
}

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

public struct CompatAppliedVisualEffect: CompatVisualEffect {
    public init() {}
}

extension CompatVisualEffect {
    public func _c_layerEffect(_ shader: CompatShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some CompatVisualEffect {
        CompatAppliedVisualEffect()
    }
    public func _c_scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some CompatVisualEffect {
        CompatAppliedVisualEffect()
    }
    public func _c_rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some CompatVisualEffect {
        CompatAppliedVisualEffect()
    }
    public func _c_rotation3DEffect(
        _ angle: Angle,
        axis: (x: CGFloat, y: CGFloat, z: CGFloat),
        anchor: UnitPoint = .center,
        anchorZ: CGFloat = 0,
        perspective: CGFloat = 1
    ) -> some CompatVisualEffect {
        CompatAppliedVisualEffect()
    }
    public func _c_offset(x: CGFloat = 0, y: CGFloat = 0) -> some CompatVisualEffect {
        CompatAppliedVisualEffect()
    }
    public func _c_opacity(_ opacity: Double) -> some CompatVisualEffect {
        CompatAppliedVisualEffect()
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
        self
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
        self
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
        if time <= 0 { return .zero }
        let d = max(0.05, duration)
        if time >= d { return target }
        let t = time / d
        // 平滑阻尼插值曲线 (ease-out cubic)
        let progress = 1.0 - pow(1.0 - t, 3.0)
        var res = target
        res.scale(by: progress)
        return res
    }
}

public struct CompatUnitCurve {
    public let kind: Int
    public static var linear: CompatUnitCurve { .init(kind: 0) }
    public static var easeIn: CompatUnitCurve { .init(kind: 1) }
    public static var easeOut: CompatUnitCurve { .init(kind: 2) }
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
