import Foundation
import SwiftUI
import UIKit
import Darwin

// ============================================================================
// SwiftUI iOS 17+ 核心兼容层（高调用量 UI / 状态 / 导航 / 动画 / 弹窗）
// 目标部署版本: arm64-apple-ios16.0
// ============================================================================

// ----------------------------------------------------------------------------
// 1. Text.foregroundStyle(_:)  (Noctra 中高达 1,078 处调用!)
//    目标: _$s7SwiftUI4TextV15foregroundStyleyACxAA05ShapeE0RzlF
// ----------------------------------------------------------------------------
extension Text {
    public func _c_foregroundStyle<S: ShapeStyle>(_ style: S) -> Text {
        if let color = style as? Color {
            return self.foregroundColor(color)
        }
        if style is TintShapeStyle {
            return self.foregroundColor(.accentColor)
        }
        if style is HierarchicalShapeStyle {
            let desc = String(describing: style).lowercased()
            if desc.contains("primary") {
                return self.foregroundColor(.primary)
            } else if desc.contains("tertiary") {
                return self.foregroundColor(.secondary.opacity(0.65))
            } else if desc.contains("quaternary") {
                return self.foregroundColor(.secondary.opacity(0.4))
            }
            return self.foregroundColor(.secondary)
        }
        // 兼容包装 Color / Gradient 的复合 ShapeStyle
        let mirror = Mirror(reflecting: style)
        for child in mirror.children {
            if let c = child.value as? Color {
                return self.foregroundColor(c)
            }
            if let g = child.value as? Gradient, let first = g.stops.first?.color {
                return self.foregroundColor(first)
            }
        }
        return self
    }

    // iOS 16.1 新增 API（iOS 16.0 / 16.0.2 / 16.0.3 缺失）
    // 目标: _$s7SwiftUI4TextV10fontDesignyAcA4FontV0E0OSgF
    // 注意：严禁在此直接调用 self.fontDesign(design)，否则会与 -alias_list 同名导出冲突或导致递归！
    public func _c_fontDesign(_ design: Font.Design?) -> Text {
        return self
    }
}

// ----------------------------------------------------------------------------
// 2. View.onChange(of:initial:_:) 两个重载 (Noctra 中 383 处调用!)
//    目标:
//      _$s7SwiftUI4ViewPAAE8onChange2of7initial_Qrqd___Sbyqd___qd__tctSQRd__lF (+QOMQ)
//      _$s7SwiftUI4ViewPAAE8onChange2of7initial_Qrqd___SbyyctSQRd__lF (+QOMQ)
// ----------------------------------------------------------------------------
private final class CompatOnChange2Box<V> {
    var previous: V
    var latestValue: V
    var initial: Bool
    var action: (V, V) -> Void
    var didFireInitial: Bool = false
    // 防振荡：1 秒内动作触发超过 40 次视为“动作→布局→值变化→动作”的反馈循环，此后每 250 毫秒最多执行一次
    var fireWindowStart: TimeInterval = 0
    var fireCount = 0
    var lastFire: TimeInterval = 0

    func shouldFire() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now - fireWindowStart > 1 { fireWindowStart = now; fireCount = 0 }
        fireCount += 1
        CompatOnChangeRate.fired(V.self)
        if fireCount > 40 && now - lastFire < 0.25 { return false }
        lastFire = now
        return true
    }

    init(value: V, initial: Bool, action: @escaping (V, V) -> Void) {
        self.previous = value
        self.latestValue = value
        self.initial = initial
        self.action = action
    }
}

internal struct CompatOnChange2Modifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    @State private var box: CompatOnChange2Box<V>

    init(value: V, initial: Bool, action: @escaping (V, V) -> Void) {
        self.value = value
        self.initial = initial
        self.action = action
        self._box = State(initialValue: CompatOnChange2Box(value: value, initial: initial, action: action))
    }

    func body(content: Content) -> some View {
        let currentBox = box
        CompatOnChangeRate.evaluated(V.self, value)
        currentBox.latestValue = value
        currentBox.initial = initial
        currentBox.action = action
        return content
            .onAppear {
                if currentBox.initial && !currentBox.didFireInitial {
                    currentBox.didFireInitial = true
                    let latest = currentBox.latestValue
                    currentBox.previous = latest
                    let fn = currentBox.action
                    fn(latest, latest)
                }
            }
            .onChange(of: value) { newValue in
                let old = currentBox.previous
                currentBox.previous = newValue
                guard currentBox.shouldFire() else { return }
                let fn = currentBox.action
                fn(old, newValue)
            }
    }
}

/// 诊断：按值类型统计 onChange 修饰器每秒的重算与触发次数，超过 300 次/秒时记录一次
@_silgen_name("ios16compat_note") private func compatOnChangeNote(_ text: UnsafePointer<CChar>)
private enum CompatOnChangeRate {
    private static var start: TimeInterval = 0
    private static var evals: [ObjectIdentifier: (name: String, n: Int, fires: Int, sample: String)] = [:]
    private static var reported = Set<ObjectIdentifier>()

    static func evaluated<V>(_ type: V.Type, _ value: V) {
        guard Thread.isMainThread else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - start > 1 { start = now; evals.removeAll(keepingCapacity: true) }
        let id = ObjectIdentifier(type)
        var e = evals[id] ?? ("\(type)", 0, 0, "")
        e.n += 1
        if e.n % 50 == 0 { e.sample = String(String(describing: value).prefix(120)) }
        evals[id] = e
        if e.n == 300 && !reported.contains(id) {
            reported.insert(id)
            compatOnChangeNote("onchange-storm \(e.name) 重算\(e.n)/s 触发\(e.fires) 值=\(e.sample)")
        }
    }
    static func fired<V>(_ type: V.Type) {
        guard Thread.isMainThread else { return }
        let id = ObjectIdentifier(type)
        if var e = evals[id] { e.fires += 1; evals[id] = e }
    }
}

private final class CompatOnChange0Box {
    var initial: Bool
    var action: () -> Void
    var didFireInitial: Bool = false

    init(initial: Bool, action: @escaping () -> Void) {
        self.initial = initial
        self.action = action
    }
}

internal struct CompatOnChange0Modifier<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: () -> Void
    @State private var box: CompatOnChange0Box

    init(value: V, initial: Bool, action: @escaping () -> Void) {
        self.value = value
        self.initial = initial
        self.action = action
        self._box = State(initialValue: CompatOnChange0Box(initial: initial, action: action))
    }

    func body(content: Content) -> some View {
        let currentBox = box
        currentBox.initial = initial
        currentBox.action = action
        return content
            .onAppear {
                if currentBox.initial && !currentBox.didFireInitial {
                    currentBox.didFireInitial = true
                    let fn = currentBox.action
                    fn()
                }
            }
            .onChange(of: value) { _ in
                let fn = currentBox.action
                fn()
            }
    }
}

extension View {
    public func _c_onChange2<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void
    ) -> some View {
        self.modifier(CompatOnChange2Modifier(value: value, initial: initial, action: action))
    }

    public func _c_onChange0<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        self.modifier(CompatOnChange0Modifier(value: value, initial: initial, action: action))
    }
}

// ----------------------------------------------------------------------------
// 3. SwiftUI.Bindable (63+ 处调用，配合 CompatObservable 使用)
// ----------------------------------------------------------------------------
@dynamicMemberLookup
public struct CompatBindable<Value> {
    public var wrappedValue: Value

    public var projectedValue: CompatBindable<Value> {
        self
    }
}

extension CompatBindable where Value: AnyObject, Value: CompatObservable {
    public init(wrappedValue: Value) {
        self.wrappedValue = wrappedValue
    }
}

extension CompatBindable where Value: AnyObject {
    public subscript<Subject>(
        dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>
    ) -> Binding<Subject> {
        if CompatSwitch.off("stablebinding") {
            let obj = wrappedValue
            return Binding<Subject>(get: { obj[keyPath: keyPath] }, set: { obj[keyPath: keyPath] = $0 })
        }
        // 同一“对象 + 键路径”复用同一个底层绑定位置，再用恒等键路径投影取当前值：
        // SwiftUI 按位置判断绑定是否变化，每次新建 Binding(get:set:) 会让 NavigationStack(path:) 等每次都认为输入变了而反复更新
        return CompatBindingCache.base(wrappedValue, keyPath)[dynamicMember: \Subject.self]
    }
}

/// @Bindable 绑定位置缓存：弱引用对象，对象释放后条目失效并在下次清理
private enum CompatBindingCache {
    private struct Key: Hashable { let object: ObjectIdentifier; let keyPath: AnyKeyPath }
    private final class Entry { weak var object: AnyObject?; let binding: Any; init(_ o: AnyObject, _ b: Any) { object = o; binding = b } }
    private final class Last<T> { var value: T; init(_ v: T) { value = v } }
    nonisolated(unsafe) private static var entries: [Key: Entry] = [:]
    private static let lock = NSLock()

    static func base<Root: AnyObject, Subject>(_ object: Root, _ keyPath: ReferenceWritableKeyPath<Root, Subject>) -> Binding<Subject> {
        let key = Key(object: ObjectIdentifier(object), keyPath: keyPath)
        lock.lock()
        if let e = entries[key], e.object === object, let b = e.binding as? Binding<Subject> {
            lock.unlock()
            // Binding 结构里存的是创建时的值快照（wrappedValue 直接返回快照），复用时必须换成当前值：
            // 否则 $model.x 永远读到第一次的旧值（ChatGPT 登录页的展示队列一直是空闲 → “登录或注册”点了没反应）。
            // 位置对象保持不变，SwiftUI 仍认为是同一个绑定；读取当前值也会照常登记界面依赖。
            if let fresh = refreshed(b, object[keyPath: keyPath]) { return fresh }
            return Binding<Subject>(get: { object[keyPath: keyPath] }, set: { object[keyPath: keyPath] = $0 })
        }
        lock.unlock()
        // 闭包弱引用对象，避免缓存让对象无法释放；对象已释放时读到最后一次的值
        let last = Last(object[keyPath: keyPath])
        let binding = Binding<Subject>(
            get: { [weak object] in
                guard let object else { return last.value }
                let v = object[keyPath: keyPath]
                last.value = v
                return v
            },
            set: { [weak object] v in object?[keyPath: keyPath] = v }
        )
        lock.lock()
        if entries.count > 512 { entries = entries.filter { $0.value.object != nil } }
        entries[key] = Entry(object, binding)
        lock.unlock()
        return binding
    }

    /// Binding<Value> 布局：transaction(8) + location(8) + _value（按 Value 对齐）。首次用 Binding.constant 自检，
    /// 布局不符时返回 nil（调用方退回新建 Binding）。
    private static let layoutOK: Bool = {
        let probe = Binding.constant(0x5A5A_1234_00C0_FFEE as Int)
        let ok = withUnsafeBytes(of: probe) { raw -> Bool in
            raw.count >= 24 && raw.load(fromByteOffset: 16, as: Int.self) == 0x5A5A_1234_00C0_FFEE
        }
        if !ok { CompatSwitch.noteOnce("binding-layout-mismatch") }
        return ok && MemoryLayout<Binding<Int>>.size == 24
    }()

    private static func refreshed<S>(_ binding: Binding<S>, _ value: S) -> Binding<S>? {
        let align = MemoryLayout<S>.alignment
        let offset = (16 + align - 1) & ~(align - 1)
        guard layoutOK, MemoryLayout<Binding<S>>.size == offset + MemoryLayout<S>.size else { return nil }
        var copy = binding
        withUnsafeMutableBytes(of: &copy) { raw in
            raw.baseAddress!.advanced(by: offset).assumingMemoryBound(to: S.self).pointee = value
        }
        return copy
    }
}

// ----------------------------------------------------------------------------
// 4. ToolbarItemPlacement.topBarLeading / topBarTrailing
// ----------------------------------------------------------------------------
extension ToolbarItemPlacement {
    public static var _c_topBarLeading: ToolbarItemPlacement {
        .navigationBarLeading
    }

    public static var _c_topBarTrailing: ToolbarItemPlacement {
        .navigationBarTrailing
    }
}

// ----------------------------------------------------------------------------
// 5. View.navigationDestination(item:destination:)
// ----------------------------------------------------------------------------
extension View {
    public func _c_navigationDestination<D: Hashable, C: View>(
        item: Binding<D?>,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        // 从原绑定按键路径投影，保持绑定位置稳定（每次新建 Binding(get:set:) 会让 SwiftUI 认为输入每次都变）
        let isPresented = item[dynamicMember: \Optional<D>._compatIsSome]
        return self.navigationDestination(isPresented: isPresented) {
            if let value = item.wrappedValue {
                destination(value)
            } else {
                EmptyView()
            }
        }
    }
}

// ----------------------------------------------------------------------------
// 6. ContentUnavailableView
// ----------------------------------------------------------------------------
public struct CompatContentUnavailableView<Label: View, Description: View, Actions: View>: View {
    private let label: Label
    private let description: Description
    private let actions: Actions

    public init(
        @ViewBuilder label: () -> Label,
        @ViewBuilder description: () -> Description = { EmptyView() },
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.label = label()
        self.description = description()
        self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: 12) {
            label
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            description
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            actions
                .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// ----------------------------------------------------------------------------
// 7. Color.Resolved (@frozen 4-Float HFA, 精确匹配 Noctra 反汇编 s0..s3) & Color.resolve(in:)
// ----------------------------------------------------------------------------
@frozen
public struct CompatColorResolved: Hashable {
    public var linearRed: Float
    public var linearGreen: Float
    public var linearBlue: Float
    public var opacity: Float

    public init(linearRed: Float, linearGreen: Float, linearBlue: Float, opacity: Float) {
        self.linearRed = linearRed
        self.linearGreen = linearGreen
        self.linearBlue = linearBlue
        self.opacity = opacity
    }

    private static func linearToSRGB(_ c: Float) -> Float {
        if c <= 0.0031308 { return c * 12.92 }
        return 1.055 * powf(max(c, 0), 1.0 / 2.4) - 0.055
    }

    public var red: Float { Self.linearToSRGB(linearRed) }
    public var green: Float { Self.linearToSRGB(linearGreen) }
    public var blue: Float { Self.linearToSRGB(linearBlue) }

    public var cgColor: CGColor {
        UIColor(
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(opacity)
        ).cgColor
    }
}

extension Color {
    private static func srgbToLinear(_ c: Float) -> Float {
        if c <= 0.04045 { return c / 12.92 }
        return powf((c + 0.055) / 1.055, 2.4)
    }

    public func _c_resolve(in environment: EnvironmentValues) -> CompatColorResolved {
        // 必须按传入环境的深浅色与对比度取色；直接 getRed 会用 UITraitCollection.current，
        // 在视图更新之外往往是浅色，导致深色界面下 Color.primary 被取成黑色
        let traits = UITraitCollection(traitsFrom: [
            UITraitCollection.current,
            UITraitCollection(userInterfaceStyle: environment.colorScheme == .dark ? .dark : .light),
            UITraitCollection(accessibilityContrast: environment.colorSchemeContrast == .increased ? .high : .normal)
        ])
        let uiColor = UIColor(self).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return CompatColorResolved(
                linearRed: Self.srgbToLinear(Float(r)),
                linearGreen: Self.srgbToLinear(Float(g)),
                linearBlue: Self.srgbToLinear(Float(b)),
                opacity: Float(a)
            )
        }
        var w: CGFloat = 0
        if uiColor.getWhite(&w, alpha: &a) {
            let lin = Self.srgbToLinear(Float(w))
            return CompatColorResolved(linearRed: lin, linearGreen: lin, linearBlue: lin, opacity: Float(a))
        }
        return CompatColorResolved(linearRed: 0.5, linearGreen: 0.5, linearBlue: 0.5, opacity: 1.0)
    }
}

// ----------------------------------------------------------------------------
// 8. SensoryFeedback & View.sensoryFeedback(_:trigger:) / (_:trigger:condition:)
// ----------------------------------------------------------------------------
public struct CompatSensoryFeedback: Equatable {
    public struct Weight: Equatable {
        public let raw: Int
        public static var light: Weight { Weight(raw: 0) }
        public static var medium: Weight { Weight(raw: 1) }
        public static var heavy: Weight { Weight(raw: 2) }
    }

    public let kind: Int
    public let weight: Weight
    public let intensity: Double

    public static var success: CompatSensoryFeedback {
        CompatSensoryFeedback(kind: 1, weight: .medium, intensity: 1.0)
    }

    public static func impact(weight: Weight = .medium, intensity: Double = 1.0) -> CompatSensoryFeedback {
        CompatSensoryFeedback(kind: 0, weight: weight, intensity: intensity)
    }

    func triggerFeedback() {
        if kind == 1 {
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(.success)
            return
        }
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        switch weight.raw {
        case 0: style = .light
        case 2: style = .heavy
        default: style = .medium
        }
        let gen = UIImpactFeedbackGenerator(style: style)
        gen.impactOccurred(intensity: CGFloat(max(0, min(1, intensity))))
    }
}

extension View {
    public func _c_sensoryFeedback<T: Equatable>(
        _ feedback: CompatSensoryFeedback,
        trigger: T
    ) -> some View {
        self.onChange(of: trigger) { _ in
            feedback.triggerFeedback()
        }
    }

    public func _c_sensoryFeedback<T: Equatable>(
        _ feedback: CompatSensoryFeedback,
        trigger: T,
        condition: @escaping (_ oldValue: T, _ newValue: T) -> Bool
    ) -> some View {
        self.modifier(CompatOnChange2Modifier(value: trigger, initial: false) { oldVal, newVal in
            if condition(oldVal, newVal) {
                feedback.triggerFeedback()
            }
        })
    }
}

// ----------------------------------------------------------------------------
// 9. withAnimation(_:completionCriteria:_:completion:) & AnimationCompletionCriteria
// ----------------------------------------------------------------------------
public struct CompatAnimationCompletionCriteria: Equatable {
    public let raw: Int
    public static var logicallyComplete: CompatAnimationCompletionCriteria { .init(raw: 0) }
    public static var removed: CompatAnimationCompletionCriteria { .init(raw: 1) }
}

public func _c_withAnimation<Result>(
    _ animation: Animation? = .default,
    completionCriteria: CompatAnimationCompletionCriteria = .logicallyComplete,
    _ body: () throws -> Result,
    completion: @escaping () -> Void
) rethrows -> Result {
    let result = try SwiftUI.withAnimation(animation, body)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
        completion()
    }
    return result
}

// ----------------------------------------------------------------------------
// 10. PlaceholderContentView & View.animation(_:body:) & _GeometryGroupEffect
// ----------------------------------------------------------------------------
public struct CompatPlaceholderContentView<Value>: View {
    private let _content: AnyView

    public init<V: View>(_ view: V) {
        self._content = AnyView(view)
    }

    public var body: some View {
        _content
    }
}

extension View {
    public func _c_animation<V: View>(
        _ animation: Animation?,
        @ViewBuilder body: (CompatPlaceholderContentView<Self>) -> V
    ) -> some View {
        body(CompatPlaceholderContentView(self))
            .animation(animation, value: 0)
    }
}

@frozen
public struct Compat_GeometryGroupEffect: ViewModifier {
    public init() {}
    public func body(content: Content) -> some View {
        content
    }
}

/// 辅助类型：与 64 位 CGFloat 内存布局完全一致（8 字节 Double），用于为 CGFloat : SwiftUI.Animatable 提供真实 Witness Table
@frozen
public struct DblAnimBox: Animatable {
    public var value: Double
    public init(_ value: Double = 0) { self.value = value }
    public var animatableData: Double {
        get { value }
        set { value = newValue }
    }
}

@inline(never)
private func _compatForceResolveAnimatable<T: Animatable>(_ type: T.Type) -> Any.Type {
    let dataType = T.AnimatableData.self
    var zero = T.AnimatableData.zero
    zero.scale(by: 1.0)
    _ = zero
    return dataType
}

@_cdecl("ios16compat_prewarm_dblanim_wt")
public func _compatPrewarmDblAnimWT() {
    _ = _compatForceResolveAnimatable(DblAnimBox.self)
}

public func _c_forceGeometryGroupEffectWP() -> any ViewModifier {
    Compat_GeometryGroupEffect()
}

// ----------------------------------------------------------------------------
// 11. ContentTransition.numericText(value:) & .symbolEffect
// ----------------------------------------------------------------------------
extension ContentTransition {
    public static func _c_numericText(value: Double) -> ContentTransition {
        .numericText()
    }

    public static func _c_symbolEffect<T: CompatContentTransitionSymbolEffect & CompatSymbolEffect>(
        _ effect: T,
        options: CompatSymbolEffectOptions = .default
    ) -> ContentTransition {
        .identity
    }
}

// ----------------------------------------------------------------------------
// 12. presentationBackground / presentationCornerRadius (iOS 16.4+, 16.0~16.3.1 缺失)
// ----------------------------------------------------------------------------
extension View {
    public func _c_presentationBackground<S: ShapeStyle>(_ style: S) -> some View {
        self
    }

    public func _c_presentationBackground<V: View>(
        alignment: Alignment = .center,
        @ViewBuilder content: () -> V
    ) -> some View {
        self
    }

    public func _c_presentationCornerRadius(_ cornerRadius: CGFloat?) -> some View {
        self
    }
}

// ----------------------------------------------------------------------------
// 13. StrokeShapeView / StrokeBorderShapeView (@frozen 精确对齐 Apple SwiftUICore 布局)
//     以及 EnvironmentValues / UIHostingController
// ----------------------------------------------------------------------------
@frozen
public struct CompatStrokeShapeView<Content: Shape, Style: ShapeStyle, Background: View>: View {
    public var view: ModifiedContent<_ShapeView<_StrokedShape<Content>, Style>, _BackgroundModifier<Background>>

    public var body: some View {
        view
    }
}

@frozen
public struct CompatStrokeBorderShapeView<Content: InsettableShape, Style: ShapeStyle, Background: View>: View {
    public var shape: Content
    public var view: ModifiedContent<_ShapeView<_StrokedShape<Content.InsetShape>, Style>, _BackgroundModifier<Background>>

    public var body: some View {
        view
    }
}

extension EnvironmentValues {
    public var _c_accessibilityPlayAnimatedImages: Bool {
        true
    }
}

extension UIHostingController {
    public var _c_safeAreaRegions: SafeAreaRegions {
        get { .all }
        set { _ = newValue }
    }
}

// ----------------------------------------------------------------------------
// 14. LazyState / _IndefiniteSymbolEffectModifier / Path.subtracting / 新 View 修饰符
//     已在 Rex 反汇编中验证 LazyState<Value> 精确 2 字段布局：
//       Field 0 ([meta+24] = 0)  : _value: Storage
//       Field 1 ([meta+28])      : _location: AnyObject? (与 SwiftUI.State<Storage> 逐字节同构)
// ----------------------------------------------------------------------------
public struct CompatLazyState<Value>: DynamicProperty {
    public enum Storage {
        case value(Value)
        case thunk(() -> Value)
    }

    public var _value: Storage
    public var _location: AnyObject?

    public init(wrappedValue thunk: @autoclosure () -> Value) {
        self._value = .value(thunk())
        self._location = nil
    }

    public static func _makeProperty<V>(
        in buffer: inout _DynamicPropertyBuffer,
        container: _GraphValue<V>,
        fieldOffset: Int,
        inputs: inout _GraphInputs
    ) {
        State<Storage>._makeProperty(
            in: &buffer,
            container: container,
            fieldOffset: fieldOffset,
            inputs: &inputs
        )
    }

    private func _extractValue(from storage: Storage) -> Value {
        switch storage {
        case .value(let v):
            return v
        case .thunk(let fn):
            return fn()
        }
    }

    public var wrappedValue: Value {
        get {
            if _location != nil && MemoryLayout<Self>.size == MemoryLayout<State<Storage>>.size {
                let st = unsafeBitCast(self, to: State<Storage>.self)
                switch st.wrappedValue {
                case .value(let v):
                    return v
                case .thunk(let fn):
                    let v = fn()
                    st.wrappedValue = .value(v)
                    return v
                }
            }
            return _extractValue(from: _value)
        }
        nonmutating set {
            if _location != nil && MemoryLayout<Self>.size == MemoryLayout<State<Storage>>.size {
                let st = unsafeBitCast(self, to: State<Storage>.self)
                st.wrappedValue = .value(newValue)
            }
        }
    }

    public var projectedValue: Binding<Value> {
        if _location != nil && MemoryLayout<Self>.size == MemoryLayout<State<Storage>>.size && !CompatSwitch.off("stablelazy") {
            let st = unsafeBitCast(self, to: State<Storage>.self)
            let storageBinding = st.projectedValue
            // 先把延迟初始值固定下来，再按键路径投影：绑定位置稳定，SwiftUI 不会每次都认为绑定变了
            if case .thunk(let fn) = storageBinding.wrappedValue { storageBinding.wrappedValue = .value(fn()) }
            return storageBinding[dynamicMember: \Storage._compatValue]
        }
        if _location != nil && MemoryLayout<Self>.size == MemoryLayout<State<Storage>>.size {
            let st = unsafeBitCast(self, to: State<Storage>.self)
            let storageBinding = st.projectedValue
            return Binding<Value>(
                get: {
                    switch storageBinding.wrappedValue {
                    case .value(let v):
                        return v
                    case .thunk(let fn):
                        let v = fn()
                        storageBinding.wrappedValue = .value(v)
                        return v
                    }
                },
                set: { newValue in
                    storageBinding.wrappedValue = .value(newValue)
                }
            )
        }
        let fallback = _extractValue(from: _value)
        return Binding<Value>(get: { fallback }, set: { _ in })
    }
}

extension CompatLazyState.Storage {
    /// 供绑定按键路径投影使用
    public var _compatValue: Value {
        get {
            switch self {
            case .value(let v): return v
            case .thunk(let fn): return fn()
            }
        }
        set { self = .value(newValue) }
    }
}

extension Optional {
    /// navigationDestination(item:) 兼容用：有值即“显示中”，置 false 时清空
    public var _compatIsSome: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}

/// 精确 3 字段布局（已在 Rex 反汇编中验证偏移 [meta+20]=options, [meta+24]=isActive）
@frozen
public struct Compat_IndefiniteSymbolEffectModifier: ViewModifier {
    public var configuration: CompatSymbolEffectConfiguration
    public var options: CompatSymbolEffectOptions
    public var isActive: Bool

    public init(
        configuration: CompatSymbolEffectConfiguration,
        options: CompatSymbolEffectOptions,
        isActive: Bool
    ) {
        self.configuration = configuration
        self.options = options
        self.isActive = isActive
    }

    public func body(content: Content) -> some View {
        content
    }
}

extension Path {
    public func _c_subtracting(_ other: Path, eoFill: Bool = false) -> Path {
        self
    }
}

extension View {
    public func _c_coordinateSpace(_ name: CompatNamedCoordinateSpace) -> some View {
        self.coordinateSpace(name: name._name)
    }

    public func _c_onContinuousHover<T: CompatCoordinateSpaceProtocol>(
        coordinateSpace: T = .local,
        perform action: @escaping (HoverPhase) -> Void
    ) -> some View {
        self.onContinuousHover(coordinateSpace: coordinateSpace._c_coordinateSpace, perform: action)
    }

    public func _c_containerRelativeFrame(
        _ axes: Axis.Set,
        alignment: Alignment = .center
    ) -> some View {
        self.frame(
            maxWidth: axes.contains(.horizontal) ? .infinity : nil,
            maxHeight: axes.contains(.vertical) ? .infinity : nil,
            alignment: alignment
        )
    }

    public func _c_containerBackground<V: View>(
        for container: CompatContainerBackgroundPlacement,
        alignment: Alignment = .center,
        @ViewBuilder content: () -> V
    ) -> some View {
        self.background(alignment: alignment, content: content)
    }

    public func _c_containerBackground<S: ShapeStyle>(
        _ style: S,
        for container: CompatContainerBackgroundPlacement
    ) -> some View {
        self.background(style)
    }
}

public struct CompatContainerBackgroundPlacement: Equatable, Hashable, Sendable {
    public init() {}
    public static var widget: CompatContainerBackgroundPlacement { CompatContainerBackgroundPlacement() }
}

// ----------------------------------------------------------------------------
// 15. SwiftUI.Section.create(isExpanded:content:header:footer:) (iOS 26 SDK 桥接)
//     Xcode 26 编译的 Section.init 在非 iOS 26 分支会对 (Parent, Content, Footer, Binding<Bool>?)
//     做 unsafeBitCast；iOS 16 的 Section 无 isExpanded 字段（小 17 字节）会直接触发 BRK #1。
//     通过接管 Section.create 并打开存在类型，安全转调 iOS 13-16 原生 Section(header:footer:content:)。
// ----------------------------------------------------------------------------
@inline(never)
private func _compatOpenSectionF<P: View, C: View, F: View>(
    header: P,
    content: C,
    footer: F
) -> Any {
    Section(header: header, footer: footer) {
        content
    }
}

@inline(never)
private func _compatOpenSectionC<P: View, C: View>(
    header: P,
    content: C,
    footer: any View
) -> Any {
    _compatOpenSectionF(header: header, content: content, footer: footer)
}

@inline(never)
private func _compatOpenSectionP<P: View>(
    header: P,
    content: any View,
    footer: any View
) -> Any {
    _compatOpenSectionC(header: header, content: content, footer: footer)
}

extension Section {
    public static func _c_create(
        isExpanded: Binding<Bool>?,
        content: Content,
        header: Parent,
        footer: Footer
    ) -> Section<Parent, Content, Footer> {
        _ = isExpanded
        if let h = header as? any View,
           let c = content as? any View,
           let f = footer as? any View,
           let sec = _compatOpenSectionP(header: h, content: c, footer: f) as? Section<Parent, Content, Footer> {
            return sec
        }
        fatalError("[iOS16Compat] Section.create received non-View type on iOS 16")
    }
}

/// 排查开关：App 的 Documents/compat_off_<名称>.flag 存在时关闭对应兼容实现（首次查询后缓存，重启 App 生效）
/// 注意：开关只能改变参数，不能改变兼容函数的返回类型（App 依赖原类型，改了会闪退）
/// 排查用的 A/B 开关：应用文稿目录下存在 compat_off_<名字>.flag 时关闭对应的兼容替代（启动后只读一次）。
/// 默认全部关闭开关，即保持原有行为。
enum CompatABSwitch {
    /// contentMargins 的 safeAreaInset 模拟
    static let contentMargins = CompatSwitch.off("cmargins")
    /// transaction(value:) 的事务改写
    static let valueTransaction = CompatSwitch.off("valuetxn")
    /// onScrollGeometryChange 的滚动探测视图
    static let scrollGeometry = CompatSwitch.off("scrollgeo")
    /// onScrollPhaseChange 的滚动探测视图
    static let scrollPhase = CompatSwitch.off("scrollphase")
    /// scrollPosition 的滚动定位
    static let scrollPosition = CompatSwitch.off("scrollpos")
    /// defaultScrollAnchor 的探测视图
    static let defaultAnchor = CompatSwitch.off("defanchor")
    /// onGeometryChange 的 GeometryReader
    static let geometryChange = CompatSwitch.off("geochange")
    /// 恢复滚动探测视图参与命中测试的旧行为
    static let probeHitTesting = CompatSwitch.off("probehit")
}

enum CompatSwitch {
    nonisolated(unsafe) private static var cache: [String: Bool] = [:]
    private static let lock = NSLock()
    static func off(_ name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let v = cache[name] { return v }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let v = docs.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("compat_off_\(name).flag").path) } ?? false
        cache[name] = v
        return v
    }
    nonisolated(unsafe) private static var noted = Set<String>()
    /// 每种信息只记一次日志
    static func noteOnce(_ text: String) {
        lock.lock(); let first = noted.insert(text).inserted; lock.unlock()
        if first { compatOnChangeNote("switch-note " + text) }
    }
}

// ----------------------------------------------------------------------------
// SenPlayer：View.navigationDestination(isPresented:destination:) 的 iOS 16 修正
// ----------------------------------------------------------------------------
// iOS 16 推入的目标页用的是较早一次求值得到的视图值，之后父视图重新求值只更新构造参数；目标页里
// 用 @State(initialValue:) 保存的值（如 SenPlayer 添加服务器页的服务器类型）因此一直停在旧值（nil），
// 点“保存”时直接静默返回。iOS 17 起系统行为已改。
// 做法：父视图每次求值都把最新的目标页放进引用盒；每次从“未显示”变为“显示”时换一个新身份，
// 让目标页的 @State 按最新的构造参数重新初始化。仍由系统 navigationDestination(isPresented:) 负责推入。
// 打包脚本在兼容库导出本函数时，把应用对原生符号（及其不透明返回类型描述符）的导入改名指向这里。
final class CompatNavDestBox<V: View> {
    var latest: V?
    var generation = 0
    var wasPresented = false
}

struct CompatNavDestHost<V: View>: View {
    let box: CompatNavDestBox<V>
    let fallback: V
    var body: some View {
        // 读取引用盒里的最新目标页；即使系统传来的是旧的宿主值，也能拿到父视图最近一次求值的结果
        (box.latest ?? fallback).id(box.generation)
    }
}

struct CompatNavDestIsPresentedModifier<V: View>: ViewModifier {
    @Binding var isPresented: Bool
    let destination: V
    @State private var box = CompatNavDestBox<V>()

    func body(content: Content) -> some View {
        let b = box
        b.latest = destination
        if isPresented && !b.wasPresented { b.generation &+= 1 }
        b.wasPresented = isPresented
        return content.navigationDestination(isPresented: $isPresented) {
            CompatNavDestHost(box: b, fallback: destination)
        }
    }
}

extension View {
    public func _c_nd<V: View>(isPresented: Binding<Bool>, @ViewBuilder destination: () -> V) -> some View {
        modifier(CompatNavDestIsPresentedModifier(isPresented: isPresented, destination: destination()))
    }
}
