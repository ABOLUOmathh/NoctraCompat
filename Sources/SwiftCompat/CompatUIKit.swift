import UIKit

// ============================================================================
// UIKit iOS 17+ 缺失符号兼容实现（覆盖 Noctra + Rex 全部 51 个 UIKit 符号）
// ============================================================================

// ----------------------------------------------------------------------------
// 1. UITraitDefinition / 内置 Trait 类型 / UIMutableTraits / UITraitOverrides
// ----------------------------------------------------------------------------
public protocol CompatUITraitDefinition {
    associatedtype Value
    static var defaultValue: Value { get }
    static var identifier: String { get }
    static var name: String { get }
    static var affectsColorAppearance: Bool { get }
    static var _isPrivate: Bool { get }
    static var _defaultValueRepresentsUnspecified: Bool { get }
}

extension CompatUITraitDefinition {
    public static var identifier: String { String(reflecting: Self.self) }
    public static var name: String { String(describing: Self.self) }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { false }
}

public struct CompatUITraitSceneCaptureState: CompatUITraitDefinition {
    public static var defaultValue: Int { 1 }
    public init() {}
}

public struct CompatUITraitUserInterfaceStyle: CompatUITraitDefinition {
    public static var defaultValue: UIUserInterfaceStyle { .unspecified }
    public init() {}
}

public struct CompatUITraitDisplayScale: CompatUITraitDefinition {
    public static var defaultValue: CGFloat { 0 }
    public init() {}
}

public struct CompatUITraitHorizontalSizeClass: CompatUITraitDefinition {
    public static var defaultValue: UIUserInterfaceSizeClass { .unspecified }
    public init() {}
}

public struct CompatUITraitAccessibilityContrast: CompatUITraitDefinition {
    public static var defaultValue: UIAccessibilityContrast { .unspecified }
    public init() {}
}

public struct CompatUITraitPreferredContentSizeCategory: CompatUITraitDefinition {
    public static var defaultValue: UIContentSizeCategory { .unspecified }
    public init() {}
}

public protocol CompatUIMutableTraits {
    var _c_horizontalSizeClassStorage: UIUserInterfaceSizeClass { get set }
    var _c_userInterfaceStyleStorage: UIUserInterfaceStyle { get set }
}

extension CompatUIMutableTraits {
    public var horizontalSizeClass: UIUserInterfaceSizeClass {
        get { _c_horizontalSizeClassStorage }
        set { _c_horizontalSizeClassStorage = newValue }
    }

    public var userInterfaceStyle: UIUserInterfaceStyle {
        get { _c_userInterfaceStyleStorage }
        set { _c_userInterfaceStyleStorage = newValue }
    }
}

private final class CompatGlobalTraitCache {
    static let lock = NSLock()
    static var values: [ObjectIdentifier: Any] = [:]

    static func set(_ key: ObjectIdentifier, value: Any?) {
        lock.lock()
        if let v = value {
            values[key] = v
        } else {
            values.removeValue(forKey: key)
        }
        lock.unlock()
    }

    static func get<T>(_ key: ObjectIdentifier, as type: T.Type) -> T? {
        lock.lock()
        let v = values[key] as? T
        lock.unlock()
        return v
    }
}

public struct CompatUITraitOverrides: CompatUIMutableTraits {
    public var _c_horizontalSizeClassStorage: UIUserInterfaceSizeClass = .unspecified
    public var _c_userInterfaceStyleStorage: UIUserInterfaceStyle = .unspecified
    private var _storage: [ObjectIdentifier: Any] = [:]

    public init() {}

    public mutating func remove(_ trait: any CompatUITraitDefinition.Type) {
        let key = ObjectIdentifier(trait)
        _storage.removeValue(forKey: key)
        CompatGlobalTraitCache.set(key, value: nil)
        if trait == CompatUITraitHorizontalSizeClass.self {
            _c_horizontalSizeClassStorage = .unspecified
        } else if trait == CompatUITraitUserInterfaceStyle.self {
            _c_userInterfaceStyleStorage = .unspecified
        }
    }

    public func contains(_ trait: any CompatUITraitDefinition.Type) -> Bool {
        if _storage[ObjectIdentifier(trait)] != nil { return true }
        if trait == CompatUITraitHorizontalSizeClass.self { return _c_horizontalSizeClassStorage != .unspecified }
        if trait == CompatUITraitUserInterfaceStyle.self { return _c_userInterfaceStyleStorage != .unspecified }
        return false
    }

    public subscript<Trait: CompatUITraitDefinition>(_ trait: Trait.Type) -> Trait.Value {
        get {
            if let v = _storage[ObjectIdentifier(trait)] as? Trait.Value {
                return v
            }
            if trait == CompatUITraitHorizontalSizeClass.self, let v = _c_horizontalSizeClassStorage as? Trait.Value {
                return v
            }
            if trait == CompatUITraitUserInterfaceStyle.self, let v = _c_userInterfaceStyleStorage as? Trait.Value {
                return v
            }
            return Trait.defaultValue
        }
        set {
            let key = ObjectIdentifier(trait)
            _storage[key] = newValue
            CompatGlobalTraitCache.set(key, value: newValue)
            if trait == CompatUITraitHorizontalSizeClass.self, let v = newValue as? UIUserInterfaceSizeClass {
                _c_horizontalSizeClassStorage = v
            } else if trait == CompatUITraitUserInterfaceStyle.self, let v = newValue as? UIUserInterfaceStyle {
                _c_userInterfaceStyleStorage = v
            }
        }
    }
}

extension UITraitCollection {
    public subscript<Trait: CompatUITraitDefinition>(_ trait: Trait.Type) -> Trait.Value {
        if trait == CompatUITraitDisplayScale.self, let v = self.displayScale as? Trait.Value {
            return v
        }
        if trait == CompatUITraitHorizontalSizeClass.self, let v = self.horizontalSizeClass as? Trait.Value {
            return v
        }
        if trait == CompatUITraitUserInterfaceStyle.self, let v = self.userInterfaceStyle as? Trait.Value {
            return v
        }
        if trait == CompatUITraitAccessibilityContrast.self, let v = self.accessibilityContrast as? Trait.Value {
            return v
        }
        if trait == CompatUITraitPreferredContentSizeCategory.self, let v = self.preferredContentSizeCategory as? Trait.Value {
            return v
        }
        if let cached = CompatGlobalTraitCache.get(ObjectIdentifier(trait), as: Trait.Value.self) {
            return cached
        }
        return Trait.defaultValue
    }
}

private var kCompatTraitOverridesKey: UInt8 = 0
private var kCompatPresTraitOverridesKey: UInt8 = 0
private var kCompatContentUnavailableViewKey: UInt8 = 0

private final class CompatTraitOverridesBox: NSObject {
    var value: CompatUITraitOverrides
    init(value: CompatUITraitOverrides) { self.value = value }
}

extension UIViewController {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get {
            if let box = objc_getAssociatedObject(self, &kCompatTraitOverridesKey) as? CompatTraitOverridesBox {
                return box.value
            }
            var ov = CompatUITraitOverrides()
            ov._c_userInterfaceStyleStorage = self.overrideUserInterfaceStyle
            return ov
        }
        set {
            let box = CompatTraitOverridesBox(value: newValue)
            objc_setAssociatedObject(self, &kCompatTraitOverridesKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            if newValue._c_userInterfaceStyleStorage != .unspecified {
                self.overrideUserInterfaceStyle = newValue._c_userInterfaceStyleStorage
            }
            if newValue._c_horizontalSizeClassStorage != .unspecified {
                let tc = UITraitCollection(horizontalSizeClass: newValue._c_horizontalSizeClassStorage)
                self.parent?.setOverrideTraitCollection(tc, forChild: self)
            }
        }
    }

    public func _c_registerForTraitChanges<SelfType: UITraitEnvironment>(
        _ traits: [any CompatUITraitDefinition.Type],
        handler: @escaping (SelfType, UITraitCollection) -> Void
    ) -> any CompatUITraitChangeRegistration {
        return CompatTraitChangeToken()
    }

    public var _c_contentUnavailableConfiguration: (any UIContentConfiguration)? {
        get { nil }
        set {
            if let oldView = objc_getAssociatedObject(self, &kCompatContentUnavailableViewKey) as? UIView {
                oldView.removeFromSuperview()
                objc_setAssociatedObject(self, &kCompatContentUnavailableViewKey, nil, .OBJC_ASSOCIATION_ASSIGN)
            }
            guard let config = newValue, self.isViewLoaded else { return }
            let overlay = config.makeContentView()
            overlay.translatesAutoresizingMaskIntoConstraints = false
            self.view.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
                overlay.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
                overlay.topAnchor.constraint(equalTo: self.view.topAnchor),
                overlay.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            ])
            objc_setAssociatedObject(self, &kCompatContentUnavailableViewKey, overlay, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

extension UIPresentationController {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get {
            if let box = objc_getAssociatedObject(self, &kCompatPresTraitOverridesKey) as? CompatTraitOverridesBox {
                return box.value
            }
            return CompatUITraitOverrides()
        }
        set {
            let box = CompatTraitOverridesBox(value: newValue)
            objc_setAssociatedObject(self, &kCompatPresTraitOverridesKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            var tcs: [UITraitCollection] = []
            if newValue._c_userInterfaceStyleStorage != .unspecified {
                tcs.append(UITraitCollection(userInterfaceStyle: newValue._c_userInterfaceStyleStorage))
            }
            if newValue._c_horizontalSizeClassStorage != .unspecified {
                tcs.append(UITraitCollection(horizontalSizeClass: newValue._c_horizontalSizeClassStorage))
            }
            self.overrideTraitCollection = tcs.isEmpty ? nil : UITraitCollection(traitsFrom: tcs)
        }
    }
}

/// 充当 UITraitChangeRegistration 的轻量级令牌对象
@objc public protocol CompatUITraitChangeRegistration: NSObjectProtocol {}

private final class CompatTraitChangeToken: NSObject, CompatUITraitChangeRegistration {}

extension UIView {
    public func _c_registerForTraitChanges<SelfType: UITraitEnvironment>(
        _ traits: [any CompatUITraitDefinition.Type],
        handler: @escaping (SelfType, UITraitCollection) -> Void
    ) -> any CompatUITraitChangeRegistration {
        return CompatTraitChangeToken()
    }

    public func _c_unregisterForTraitChanges(_ registration: any CompatUITraitChangeRegistration) {}

    public class func _c_animate(
        springDuration: TimeInterval = 0.5,
        bounce: CGFloat = 0.0,
        initialSpringVelocity: CGFloat = 0.0,
        delay: TimeInterval = 0.0,
        options: UIView.AnimationOptions = [],
        animations: () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        let damping = max(0.05, min(1.0, 1.0 - bounce))
        withoutActuallyEscaping(animations) { escapingAnimations in
            UIView.animate(
                withDuration: springDuration,
                delay: delay,
                usingSpringWithDamping: damping,
                initialSpringVelocity: initialSpringVelocity,
                options: options,
                animations: escapingAnimations,
                completion: completion
            )
        }
    }
}

// ----------------------------------------------------------------------------
// 2. UIImageView.addSymbolEffect & UISymbolEffectCompletionContext
// ----------------------------------------------------------------------------
public final class CompatUISymbolEffectCompletionContext {
    public init() {}
}

extension UIImageView {
    public func _c_addSymbolEffect<T: CompatDiscreteSymbolEffect & CompatSymbolEffect>(
        _ effect: T,
        options: CompatSymbolEffectOptions = .default,
        animated: Bool = true,
        completion: ((CompatUISymbolEffectCompletionContext) -> Void)? = nil
    ) {
        if let completion = completion {
            DispatchQueue.main.async {
                completion(CompatUISymbolEffectCompletionContext())
            }
        }
    }
}

// ----------------------------------------------------------------------------
// 3. UIAction iOS 17 selectedImage 便捷初始化器
// ----------------------------------------------------------------------------
extension UIAction {
    public convenience init(
        _c_title title: String,
        subtitle: String? = nil,
        image: UIImage? = nil,
        selectedImage: UIImage? = nil,
        identifier: UIAction.Identifier? = nil,
        discoverabilityTitle: String? = nil,
        attributes: UIMenuElement.Attributes = [],
        state: UIMenuElement.State = .off,
        handler: @escaping UIActionHandler
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            image: image ?? selectedImage,
            identifier: identifier,
            discoverabilityTitle: discoverabilityTitle,
            attributes: attributes,
            state: state,
            handler: handler
        )
    }
}

// ----------------------------------------------------------------------------
// 4. UIContentUnavailableConfiguration (真实渲染空态/加载态 UIView + 重试按钮)
// ----------------------------------------------------------------------------
public struct CompatUIContentUnavailableConfiguration: UIContentConfiguration {
    public struct ButtonProperties {
        public var primaryAction: UIAction?
        public init() {}
    }

    public var isLoading: Bool = false
    public var image: UIImage?
    public var text: String?
    public var button: UIButton.Configuration = .plain()
    public var buttonProperties: ButtonProperties = ButtonProperties()

    public init() {}

    public static func empty() -> CompatUIContentUnavailableConfiguration {
        CompatUIContentUnavailableConfiguration()
    }

    public static func loading() -> CompatUIContentUnavailableConfiguration {
        var c = CompatUIContentUnavailableConfiguration()
        c.isLoading = true
        return c
    }

    /// 搜索无结果页：放大镜图标 + 本地化文案
    public static func search() -> CompatUIContentUnavailableConfiguration {
        var c = CompatUIContentUnavailableConfiguration()
        c.image = UIImage(
            systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .regular)
        )
        let lang = Locale.preferredLanguages.first ?? "en"
        if lang.hasPrefix("zh-Hant") || lang.hasPrefix("zh-HK") || lang.hasPrefix("zh-TW") {
            c.text = "無結果"
        } else if lang.hasPrefix("zh") {
            c.text = "无结果"
        } else {
            c.text = "No Results"
        }
        return c
    }

    public func makeContentView() -> any UIView & UIContentView {
        CompatUIContentUnavailableView(configuration: self)
    }

    public func updated(for state: any UIConfigurationState) -> CompatUIContentUnavailableConfiguration {
        self
    }
}

@objc(UIContentUnavailableView)
public final class CompatUIContentUnavailableView: UIView, UIContentView {
    public var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let stack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let imageView = UIImageView()
    private let label = UILabel()
    private let button = UIButton(type: .system)
    private var installedAction: UIAction?

    public init(configuration: CompatUIContentUnavailableConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        backgroundColor = .clear
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
        ])
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = .secondaryLabel
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.numberOfLines = 0
        label.textAlignment = .center
        stack.addArrangedSubview(spinner)
        stack.addArrangedSubview(imageView)
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(button)
        apply()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func apply() {
        guard let cfg = configuration as? CompatUIContentUnavailableConfiguration else { return }
        if cfg.isLoading {
            spinner.isHidden = false
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
            spinner.isHidden = true
        }
        imageView.image = cfg.image
        imageView.isHidden = (cfg.image == nil)
        label.text = cfg.text
        label.isHidden = (cfg.text == nil || cfg.text?.isEmpty == true)
        if let old = installedAction {
            button.removeAction(old, for: .touchUpInside)
            installedAction = nil
        }
        if let action = cfg.buttonProperties.primaryAction {
            button.isHidden = false
            button.configuration = cfg.button
            button.addAction(action, for: .touchUpInside)
            installedAction = action
        } else if cfg.button.title != nil {
            button.isHidden = false
            button.configuration = cfg.button
        } else {
            button.isHidden = true
        }
    }
}

/// UIContentUnavailableView(configuration:) 的分配入口。调用方在 x20 传入系统类而不是对象，
/// 不能别名到只负责初始化的入口；这里忽略它并创建兼容视图。
@_silgen_name("$sSo24UIContentUnavailableViewC5UIKitE13configurationAbC0aB13ConfigurationV_tcfC")
public func _compat_makeContentUnavailableView(
    _ configuration: __owned CompatUIContentUnavailableConfiguration
) -> CompatUIContentUnavailableView {
    CompatUIContentUnavailableView(configuration: configuration)
}

/// 供 runtime.c 构造函数读取 CompatUIContentUnavailableConfiguration : UIContentConfiguration 的真实 Witness Table
@_cdecl("ios16compat_cuc_witness_table")
public func ios16compat_cuc_witness_table() -> UnsafeRawPointer {
    let ex: any UIContentConfiguration = CompatUIContentUnavailableConfiguration.empty()
    return withUnsafeBytes(of: ex) { buf in
        buf.load(fromByteOffset: 4 * MemoryLayout<Int>.size, as: UnsafeRawPointer.self)
    }
}

// ----------------------------------------------------------------------------
// 5. UITraitCollection.traitCollectionWithTraits: / traitCollectionByModifyingTraits:
// ----------------------------------------------------------------------------
@objc public final class CompatObjCMutableTraits: NSObject {
    @objc public var userInterfaceStyle: UIUserInterfaceStyle = .unspecified
    @objc public var displayScale: CGFloat = 0
    @objc public var horizontalSizeClass: UIUserInterfaceSizeClass = .unspecified
    @objc public var verticalSizeClass: UIUserInterfaceSizeClass = .unspecified
    @objc public var layoutDirection: UITraitEnvironmentLayoutDirection = .unspecified
    @objc public var userInterfaceIdiom: UIUserInterfaceIdiom = .unspecified
    @objc public var userInterfaceLevel: UIUserInterfaceLevel = .unspecified
    @objc public var accessibilityContrast: UIAccessibilityContrast = .unspecified
    @objc public var legibilityWeight: UILegibilityWeight = .unspecified
    @objc public var preferredContentSizeCategory: UIContentSizeCategory = .unspecified
    @objc public var displayGamut: UIDisplayGamut = .unspecified
    @objc public var activeAppearance: UIUserInterfaceActiveAppearance = .unspecified
    @objc public var forceTouchCapability: UIForceTouchCapability = .unknown
    @objc public var imageDynamicRange: Int = 0
    @objc public var sceneCaptureState: Int = 1
    @objc public var typesettingLanguage: String = ""
    @objc public var toolbarItemPresentationSize: Int = -1
    @objc public var listEnvironment: Int = 0

    @objc(setObject:forTrait:) public func setObject(_ object: Any?, forTrait trait: AnyClass) {}
    @objc(setNSIntegerValue:forTrait:) public func setNSIntegerValue(_ value: Int, forTrait trait: AnyClass) {}
    @objc(setCGFloatValue:forTrait:) public func setCGFloatValue(_ value: CGFloat, forTrait trait: AnyClass) {}

    public override init() {
        super.init()
    }

    public convenience init(base: UITraitCollection) {
        self.init()
        self.userInterfaceStyle = base.userInterfaceStyle
        self.displayScale = base.displayScale
        self.horizontalSizeClass = base.horizontalSizeClass
        self.verticalSizeClass = base.verticalSizeClass
        self.layoutDirection = base.layoutDirection
        self.userInterfaceIdiom = base.userInterfaceIdiom
        self.userInterfaceLevel = base.userInterfaceLevel
        self.accessibilityContrast = base.accessibilityContrast
        self.legibilityWeight = base.legibilityWeight
        self.preferredContentSizeCategory = base.preferredContentSizeCategory
        self.displayGamut = base.displayGamut
        self.activeAppearance = base.activeAppearance
        self.forceTouchCapability = base.forceTouchCapability
    }

    public func buildTraitCollection(base: UITraitCollection?) -> UITraitCollection {
        var list: [UITraitCollection] = []
        if let base = base {
            list.append(base)
        }
        if userInterfaceStyle != .unspecified {
            list.append(UITraitCollection(userInterfaceStyle: userInterfaceStyle))
        }
        if displayScale > 0 {
            list.append(UITraitCollection(displayScale: displayScale))
        }
        if horizontalSizeClass != .unspecified {
            list.append(UITraitCollection(horizontalSizeClass: horizontalSizeClass))
        }
        if verticalSizeClass != .unspecified {
            list.append(UITraitCollection(verticalSizeClass: verticalSizeClass))
        }
        if layoutDirection != .unspecified {
            list.append(UITraitCollection(layoutDirection: layoutDirection))
        }
        if userInterfaceIdiom != .unspecified {
            list.append(UITraitCollection(userInterfaceIdiom: userInterfaceIdiom))
        }
        if userInterfaceLevel != .unspecified {
            list.append(UITraitCollection(userInterfaceLevel: userInterfaceLevel))
        }
        if accessibilityContrast != .unspecified {
            list.append(UITraitCollection(accessibilityContrast: accessibilityContrast))
        }
        if legibilityWeight != .unspecified {
            list.append(UITraitCollection(legibilityWeight: legibilityWeight))
        }
        if preferredContentSizeCategory != .unspecified {
            list.append(UITraitCollection(preferredContentSizeCategory: preferredContentSizeCategory))
        }
        if displayGamut != .unspecified {
            list.append(UITraitCollection(displayGamut: displayGamut))
        }
        if activeAppearance != .unspecified {
            list.append(UITraitCollection(activeAppearance: activeAppearance))
        }
        if forceTouchCapability != .unknown {
            list.append(UITraitCollection(forceTouchCapability: forceTouchCapability))
        }
        return list.isEmpty ? UITraitCollection() : UITraitCollection(traitsFrom: list)
    }
}

@_cdecl("ios16compat_mutable_traits_create")
public func ios16compat_mutable_traits_create(_ basePtr: UnsafeRawPointer?) -> UnsafeMutableRawPointer {
    let traits: CompatObjCMutableTraits
    if let basePtr = basePtr {
        let base = Unmanaged<UITraitCollection>.fromOpaque(basePtr).takeUnretainedValue()
        traits = CompatObjCMutableTraits(base: base)
    } else {
        traits = CompatObjCMutableTraits()
    }
    return Unmanaged.passRetained(traits).toOpaque()
}

@_cdecl("ios16compat_mutable_traits_finish")
public func ios16compat_mutable_traits_finish(_ traitsPtr: UnsafeMutableRawPointer, _ basePtr: UnsafeRawPointer?) -> UnsafeMutableRawPointer {
    let traits = Unmanaged<CompatObjCMutableTraits>.fromOpaque(traitsPtr).takeRetainedValue()
    let base: UITraitCollection? = basePtr.map {
        Unmanaged<UITraitCollection>.fromOpaque($0).takeUnretainedValue()
    }
    let tc = traits.buildTraitCollection(base: base)
    return Unmanaged.passRetained(tc).toOpaque()
}
