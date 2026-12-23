import UIKit
import SwiftUI
import StoreKit
import ObjectiveC

// ============================================================================
// UIKit iOS 17/18：界面特征（trait）覆盖、图标动画等 -> iOS 16.0+
// ============================================================================

public struct CompatUITraitDisplayGamut: CompatUITraitDefinition {
    public static var defaultValue: UIDisplayGamut { .unspecified }
}
public struct CompatUITraitLayoutDirection: CompatUITraitDefinition {
    public static var defaultValue: UITraitEnvironmentLayoutDirection { .unspecified }
}
public struct CompatUITraitVerticalSizeClass: CompatUITraitDefinition {
    public static var defaultValue: UIUserInterfaceSizeClass { .unspecified }
}
public struct CompatUITraitUserInterfaceIdiom: CompatUITraitDefinition {
    public static var defaultValue: UIUserInterfaceIdiom { .unspecified }
}
public struct CompatUITraitUserInterfaceLevel: CompatUITraitDefinition {
    public static var defaultValue: UIUserInterfaceLevel { .unspecified }
}
struct CompatUITraitActiveAppearance: CompatUITraitDefinition {
    static var defaultValue: UIUserInterfaceActiveAppearance { .unspecified }
}
struct CompatUITraitLegibilityWeight: CompatUITraitDefinition {
    static var defaultValue: UILegibilityWeight { .unspecified }
}

public protocol CompatUIMutableTraits {
    subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value { get set }
    subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> CGFloat where T.Value == CGFloat { get set }
    subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> Bool where T.Value == Bool { get set }
    subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value where T.Value: RawRepresentable, T.Value.RawValue == Int { get set }
    func contains(_ trait: any CompatUITraitDefinition.Type) -> Bool
    mutating func remove(_ trait: any CompatUITraitDefinition.Type)
}

extension CompatUIMutableTraits {
    public var userInterfaceStyle: UIUserInterfaceStyle {
        get { self[CompatUITraitUserInterfaceStyle.self] }
        set { self[CompatUITraitUserInterfaceStyle.self] = newValue }
    }
    public var horizontalSizeClass: UIUserInterfaceSizeClass {
        get { self[CompatUITraitHorizontalSizeClass.self] }
        set { self[CompatUITraitHorizontalSizeClass.self] = newValue }
    }
    public var verticalSizeClass: UIUserInterfaceSizeClass {
        get { self[CompatUITraitVerticalSizeClass.self] }
        set { self[CompatUITraitVerticalSizeClass.self] = newValue }
    }
    public var displayGamut: UIDisplayGamut {
        get { self[CompatUITraitDisplayGamut.self] }
        set { self[CompatUITraitDisplayGamut.self] = newValue }
    }
    public var displayScale: CGFloat {
        get { self[CompatUITraitDisplayScale.self] }
        set { self[CompatUITraitDisplayScale.self] = newValue }
    }
    public var layoutDirection: UITraitEnvironmentLayoutDirection {
        get { self[CompatUITraitLayoutDirection.self] }
        set { self[CompatUITraitLayoutDirection.self] = newValue }
    }
    public var activeAppearance: UIUserInterfaceActiveAppearance {
        get { self[CompatUITraitActiveAppearance.self] }
        set { self[CompatUITraitActiveAppearance.self] = newValue }
    }
    public var legibilityWeight: UILegibilityWeight {
        get { self[CompatUITraitLegibilityWeight.self] }
        set { self[CompatUITraitLegibilityWeight.self] = newValue }
    }
    public var userInterfaceIdiom: UIUserInterfaceIdiom {
        get { self[CompatUITraitUserInterfaceIdiom.self] }
        set { self[CompatUITraitUserInterfaceIdiom.self] = newValue }
    }
    public var userInterfaceLevel: UIUserInterfaceLevel {
        get { self[CompatUITraitUserInterfaceLevel.self] }
        set { self[CompatUITraitUserInterfaceLevel.self] = newValue }
    }
    public var accessibilityContrast: UIAccessibilityContrast {
        get { self[CompatUITraitAccessibilityContrast.self] }
        set { self[CompatUITraitAccessibilityContrast.self] = newValue }
    }
    public var preferredContentSizeCategory: UIContentSizeCategory {
        get { self[CompatUITraitPreferredContentSizeCategory.self] }
        set { self[CompatUITraitPreferredContentSizeCategory.self] = newValue }
    }
    /// iOS 16 没有对应的界面特征
    public var typesettingLanguage: Locale.Language? {
        get { nil }
        set {}
    }
    @available(iOS 17.0, *)
    public var imageDynamicRange: UIImage.DynamicRange {
        get { .unspecified }
        set {}
    }
}

/// 应用自定义的特征没有系统存储，全局保留最近一次设置的值
private enum CompatCustomTraits {
    static let lock = NSLock()
    nonisolated(unsafe) static var values: [ObjectIdentifier: Any] = [:]
    static func set(_ key: ObjectIdentifier, _ value: Any?) {
        lock.lock()
        values[key] = value
        lock.unlock()
    }
    static func get(_ key: ObjectIdentifier) -> Any? {
        lock.lock()
        defer { lock.unlock() }
        return values[key]
    }
}

public struct CompatUITraitOverrides: CompatUIMutableTraits {
    var values: [ObjectIdentifier: Any] = [:]
    /// 作用于某个视图、控制器或场景的覆盖需要登记自定义特征；构造 trait collection 时不需要
    var publishes = true

    public init() {}

    private func read<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value {
        values[ObjectIdentifier(trait)] as? T.Value ?? T.defaultValue
    }
    private mutating func write<T: CompatUITraitDefinition>(_ trait: T.Type, _ value: T.Value) {
        let key = ObjectIdentifier(trait)
        values[key] = value
        if publishes { CompatCustomTraits.set(key, value) }
    }

    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value {
        get { read(trait) }
        set { write(trait, newValue) }
    }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> CGFloat where T.Value == CGFloat {
        get { read(trait) }
        set { write(trait, newValue) }
    }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> Bool where T.Value == Bool {
        get { read(trait) }
        set { write(trait, newValue) }
    }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value where T.Value: RawRepresentable, T.Value.RawValue == Int {
        get { read(trait) }
        set { write(trait, newValue) }
    }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value where T.Value: RawRepresentable {
        get { read(trait) }
        set { write(trait, newValue) }
    }
    public func contains(_ trait: any CompatUITraitDefinition.Type) -> Bool { values[ObjectIdentifier(trait)] != nil }
    public mutating func remove(_ trait: any CompatUITraitDefinition.Type) {
        values[ObjectIdentifier(trait)] = nil
        if publishes { CompatCustomTraits.set(ObjectIdentifier(trait), nil) }
    }

    private func value<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value? { values[ObjectIdentifier(trait)] as? T.Value }

    /// 其中系统认识的部分
    var system: [UITraitCollection] {
        var out: [UITraitCollection] = []
        if let v = value(CompatUITraitUserInterfaceStyle.self) { out.append(.init(userInterfaceStyle: v)) }
        if let v = value(CompatUITraitHorizontalSizeClass.self) { out.append(.init(horizontalSizeClass: v)) }
        if let v = value(CompatUITraitVerticalSizeClass.self) { out.append(.init(verticalSizeClass: v)) }
        if let v = value(CompatUITraitDisplayGamut.self) { out.append(.init(displayGamut: v)) }
        if let v = value(CompatUITraitDisplayScale.self) { out.append(.init(displayScale: v)) }
        if let v = value(CompatUITraitLayoutDirection.self) { out.append(.init(layoutDirection: v)) }
        if let v = value(CompatUITraitActiveAppearance.self) { out.append(.init(activeAppearance: v)) }
        if let v = value(CompatUITraitLegibilityWeight.self) { out.append(.init(legibilityWeight: v)) }
        if let v = value(CompatUITraitUserInterfaceIdiom.self) { out.append(.init(userInterfaceIdiom: v)) }
        if let v = value(CompatUITraitUserInterfaceLevel.self) { out.append(.init(userInterfaceLevel: v)) }
        if let v = value(CompatUITraitAccessibilityContrast.self) { out.append(.init(accessibilityContrast: v)) }
        if let v = value(CompatUITraitPreferredContentSizeCategory.self) { out.append(.init(preferredContentSizeCategory: v)) }
        return out
    }
}

private var kCompatOverrides: UInt8 = 0
private var kCompatCustomValues: UInt8 = 0

private final class CompatOverridesBox: NSObject {
    let value: CompatUITraitOverrides
    init(_ value: CompatUITraitOverrides) { self.value = value }
}

private func storedOverrides(_ object: AnyObject) -> CompatUITraitOverrides {
    (objc_getAssociatedObject(object, &kCompatOverrides) as? CompatOverridesBox)?.value ?? CompatUITraitOverrides()
}

private func store(_ value: CompatUITraitOverrides, on object: AnyObject) {
    objc_setAssociatedObject(object, &kCompatOverrides, CompatOverridesBox(value), .OBJC_ASSOCIATION_RETAIN)
}

extension UIView {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get { storedOverrides(self) }
        set {
            store(newValue, on: self)
            let style = newValue[CompatUITraitUserInterfaceStyle.self]
            if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
        }
    }
}

extension UIWindowScene {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get { storedOverrides(self) }
        set {
            store(newValue, on: self)
            let style = newValue[CompatUITraitUserInterfaceStyle.self]
            for window in windows where window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style }
        }
    }
}

extension UIViewController {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get { storedOverrides(self) }
        set {
            store(newValue, on: self)
            let style = newValue[CompatUITraitUserInterfaceStyle.self]
            if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
            var rest = newValue
            rest.publishes = false
            rest.remove(CompatUITraitUserInterfaceStyle.self)
            let system = rest.system
            if let parent, !system.isEmpty { parent.setOverrideTraitCollection(UITraitCollection(traitsFrom: system), forChild: self) }
        }
    }
    public func _c_unregisterForTraitChanges(_ registration: any CompatUITraitChangeRegistration) {
        CompatTraitChanges.remove(self, registration)
    }
}

extension UIPresentationController {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get { storedOverrides(self) }
        set {
            store(newValue, on: self)
            let system = newValue.system
            overrideTraitCollection = system.isEmpty ? nil : UITraitCollection(traitsFrom: system)
        }
    }
}

extension UITraitCollection {
    private func lookup<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value {
        let known: Any?
        switch trait {
        case is CompatUITraitUserInterfaceStyle.Type: known = userInterfaceStyle
        case is CompatUITraitHorizontalSizeClass.Type: known = horizontalSizeClass
        case is CompatUITraitVerticalSizeClass.Type: known = verticalSizeClass
        case is CompatUITraitDisplayGamut.Type: known = displayGamut
        case is CompatUITraitDisplayScale.Type: known = displayScale
        case is CompatUITraitLayoutDirection.Type: known = layoutDirection
        case is CompatUITraitUserInterfaceIdiom.Type: known = userInterfaceIdiom
        case is CompatUITraitUserInterfaceLevel.Type: known = userInterfaceLevel
        case is CompatUITraitAccessibilityContrast.Type: known = accessibilityContrast
        case is CompatUITraitPreferredContentSizeCategory.Type: known = preferredContentSizeCategory
        default:
            let own = objc_getAssociatedObject(self, &kCompatCustomValues) as? CompatOverridesBox
            known = own?.value.values[ObjectIdentifier(trait)] ?? CompatCustomTraits.get(ObjectIdentifier(trait))
        }
        return known as? T.Value ?? T.defaultValue
    }

    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value { lookup(trait) }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> CGFloat where T.Value == CGFloat { lookup(trait) }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> Bool where T.Value == Bool { lookup(trait) }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value
        where T.Value: RawRepresentable, T.Value.RawValue == Int { lookup(trait) }
    public subscript<T: CompatUITraitDefinition>(_ trait: T.Type) -> T.Value where T.Value: RawRepresentable { lookup(trait) }

    private static func build(base: UITraitCollection?, _ mutations: (inout any CompatUIMutableTraits) -> Void) -> UITraitCollection {
        var overrides = CompatUITraitOverrides()
        overrides.publishes = false
        if let base, let own = objc_getAssociatedObject(base, &kCompatCustomValues) as? CompatOverridesBox {
            overrides.values = own.value.values
        }
        if let base { overrides[CompatUITraitPreferredContentSizeCategory.self] = base.preferredContentSizeCategory }
        var traits: any CompatUIMutableTraits = overrides
        mutations(&traits)
        let result = traits as? CompatUITraitOverrides ?? overrides
        let collection = UITraitCollection(traitsFrom: (base.map { [$0] } ?? []) + result.system)
        objc_setAssociatedObject(collection, &kCompatCustomValues, CompatOverridesBox(result), .OBJC_ASSOCIATION_RETAIN)
        return collection
    }

    @_silgen_name("$sSo17UITraitCollectionC5UIKitE9mutationsAByAC15UIMutableTraits_pzXE_tcfC")
    public static func _compatInit(mutations: (inout any CompatUIMutableTraits) -> Void) -> UITraitCollection {
        build(base: nil, mutations)
    }

    @_silgen_name("$sSo17UITraitCollectionC5UIKitE15modifyingTraitsyAByAC09UIMutableE0_pzXEF")
    public func _compatModifying(_ mutations: (inout any CompatUIMutableTraits) -> Void) -> UITraitCollection {
        Self.build(base: self, mutations)
    }

    public var _c_typesettingLanguage: Locale.Language? { nil }

    public static var _c_systemTraitsAffectingColorAppearance: [any CompatUITraitDefinition.Type] {
        [CompatUITraitUserInterfaceStyle.self, CompatUITraitUserInterfaceLevel.self, CompatUITraitDisplayGamut.self,
         CompatUITraitAccessibilityContrast.self, CompatUITraitActiveAppearance.self]
    }
}

// MARK: 图标切换动画

public struct CompatAutomaticSymbolEffect: CompatSymbolEffect {
    public init() {}
}

extension CompatSymbolEffectOptions {
    public static func speed(_ speed: Double) -> CompatSymbolEffectOptions { CompatSymbolEffectOptions() }
}

extension UIImageView {
    @_silgen_name("$sSo11UIImageViewC5UIKitE14setSymbolImage_17contentTransition7options10completionySo0A0C_x7Symbols0E13EffectOptionsVyAC08UISymbolL17CompletionContextVcSgtAJ07ContentheL0RzAJ0eL0RzlF")
    public func _compatSetSymbolImage<T: CompatContentTransitionSymbolEffect & CompatSymbolEffect>(
        _ image: UIImage, contentTransition: T, options: CompatSymbolEffectOptions,
        completion: ((CompatUISymbolEffectCompletionContext) -> Void)?
    ) {
        UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction],
                          animations: { self.image = image },
                          completion: { _ in completion?(CompatUISymbolEffectCompletionContext()) })
    }
}

extension UIPopoverPresentationControllerSourceItem {
    @_silgen_name("$sSo41UIPopoverPresentationControllerSourceItemP5UIKitE5frame2inSo6CGRectVSgSo6UIViewC_tF")
    public func _compatFrame(in target: UIView) -> CGRect? {
        if let v = self as? UIView { return v.convert(v.bounds, to: target) }
        return nil
    }
}

// MARK: 购买确认

extension Product {
    @_silgen_name("$s8StoreKit7ProductV8purchase9confirmIn7optionsAC14PurchaseResultOx_ShyAC0H6OptionVGtYaKSo7UISceneCRbzlF")
    public func _compatPurchase<S: UIScene>(confirmIn scene: S, options: Set<PurchaseOption>) async throws -> PurchaseResult {
        try await purchase(options: options)
    }
}

// MARK: 自定义颜色样式
// iOS 17 起应用用 resolve(in:) 定义样式，iOS 16 只认识 _apply(to:)。应用类型的默认 _apply 改由这里提供：
// 从类型的协议实现记录里找到 resolve(in:)，求出结果后再交给系统绘制。

@_silgen_name("ios16compat_style_resolver")
private func styleResolver(_ witnessTable: UnsafeRawPointer) -> UnsafeRawPointer?
@_silgen_name("ios16compat_style_resolved_type")
private func styleResolvedType(_ witnessTable: UnsafeRawPointer, _ type: UnsafeRawPointer) -> UnsafeRawPointer?
@_silgen_name("ios16compat_call_resolve")
private func callResolve(_ result: UnsafeMutableRawPointer, _ environment: UnsafeRawPointer, _ style: UnsafeRawPointer,
                         _ type: UnsafeRawPointer, _ witnessTable: UnsafeRawPointer, _ function: UnsafeRawPointer)

private func resolveStyle<S: ShapeStyle>(_ style: S, in environment: EnvironmentValues) -> Any? {
    let existential: any ShapeStyle = style
    // 存在类型布局：3 个字的内容 + 类型 + 协议表
    let table = withUnsafeBytes(of: existential) { $0.load(fromByteOffset: 32, as: UnsafeRawPointer.self) }
    let type = unsafeBitCast(S.self as Any.Type, to: UnsafeRawPointer.self)
    guard let function = styleResolver(table), let resolved = styleResolvedType(table, type) else { return nil }
    func open<R>(_: R.Type) -> Any {
        let buffer = UnsafeMutablePointer<R>.allocate(capacity: 1)
        defer { buffer.deallocate() }
        withUnsafePointer(to: environment) { env in
            withUnsafePointer(to: style) { s in
                callResolve(UnsafeMutableRawPointer(buffer), UnsafeRawPointer(env), UnsafeRawPointer(s), type, table, function)
            }
        }
        return buffer.move()
    }
    return _openExistential(unsafeBitCast(resolved, to: Any.Type.self), do: open)
}

private func color(of resolved: CompatColorResolved) -> Color { Color._compatInit(resolved) }

extension ShapeStyle {
    @_silgen_name("$s7SwiftUI10ShapeStylePAAE6_apply2toyAA01_cd1_C0Vz_tF")
    public func _compatApply(to shape: inout _ShapeStyle_Shape) {
        let environment = Mirror(reflecting: shape).children.first { $0.label == "environment" }?.value as? EnvironmentValues
        guard let result = resolveStyle(self, in: environment ?? EnvironmentValues()) else { return }
        if let resolved = result as? CompatColorResolved {
            color(of: resolved)._apply(to: &shape)
        } else if let style = result as? any ShapeStyle {
            style._apply(to: &shape)
        }
    }
}

public struct CompatLinkShapeStyle: ShapeStyle {
    public init() {}
    public func _apply(to shape: inout _ShapeStyle_Shape) { Color.accentColor._apply(to: &shape) }
}

public struct CompatPlaceholderTextShapeStyle: ShapeStyle {
    public init() {}
    public func _apply(to shape: inout _ShapeStyle_Shape) { Color(uiColor: .placeholderText)._apply(to: &shape) }
}

@available(iOS 17.0, *)
extension Color {
    /// 由可按环境求值的样式创建颜色：跟随深浅色与对比度变化
    @_silgen_name("$s7SwiftUI5ColorVyACxcSHRzAA10ShapeStyleRzAC8ResolvedVAeaDPRtzlufC")
    public static func _compatInit<T: Hashable & ShapeStyle>(_ style: T) -> Color where T.Resolved == Color.Resolved {
        Color(uiColor: UIColor { traits in
            var environment = EnvironmentValues()
            environment.colorScheme = traits.userInterfaceStyle == .dark ? .dark : .light
            guard let r = resolveStyle(style, in: environment) as? CompatColorResolved else { return .clear }
            return UIColor(color(of: r))
        })
    }
}
