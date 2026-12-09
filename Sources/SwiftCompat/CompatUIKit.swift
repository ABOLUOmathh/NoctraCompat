import UIKit

// ============================================================================
// UIKit iOS 17+ 缺失符号兼容实现（共 12 个符号）
// ============================================================================

public protocol CompatUITraitDefinition {}

public struct CompatUITraitSceneCaptureState: CompatUITraitDefinition {
    public init() {}
}

public struct CompatUITraitUserInterfaceStyle: CompatUITraitDefinition {
    public init() {}
}

public protocol CompatUIMutableTraits {
    var _c_horizontalSizeClassStorage: UIUserInterfaceSizeClass { get set }
}

extension CompatUIMutableTraits {
    public var horizontalSizeClass: UIUserInterfaceSizeClass {
        get { _c_horizontalSizeClassStorage }
        set { _c_horizontalSizeClassStorage = newValue }
    }
}

public struct CompatUITraitOverrides: CompatUIMutableTraits {
    public var _c_horizontalSizeClassStorage: UIUserInterfaceSizeClass = .unspecified
    public var userInterfaceStyle: UIUserInterfaceStyle = .unspecified

    public init() {}
}

private var kCompatTraitOverridesKey: UInt8 = 0

extension UIViewController {
    public var _c_traitOverrides: CompatUITraitOverrides {
        get {
            if let box = objc_getAssociatedObject(self, &kCompatTraitOverridesKey) as? CompatTraitOverridesBox {
                return box.value
            }
            var ov = CompatUITraitOverrides()
            ov.userInterfaceStyle = self.overrideUserInterfaceStyle
            return ov
        }
        set {
            let box = CompatTraitOverridesBox(value: newValue)
            objc_setAssociatedObject(self, &kCompatTraitOverridesKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            if newValue.userInterfaceStyle != .unspecified {
                self.overrideUserInterfaceStyle = newValue.userInterfaceStyle
            }
            if newValue._c_horizontalSizeClassStorage != .unspecified {
                let tc = UITraitCollection(horizontalSizeClass: newValue._c_horizontalSizeClassStorage)
                self.parent?.setOverrideTraitCollection(tc, forChild: self)
            }
        }
    }
}

private final class CompatTraitOverridesBox: NSObject {
    var value: CompatUITraitOverrides
    init(value: CompatUITraitOverrides) { self.value = value }
}

/// 充当 UITraitChangeRegistration 的轻量级令牌对象
@objc public protocol CompatUITraitChangeRegistration: NSObjectProtocol {}

private final class CompatTraitChangeToken: NSObject, CompatUITraitChangeRegistration {}

extension UIView {
    // 签名精确对应:
    // _$sSo6UIViewC5UIKitE23registerForTraitChanges_7handlerSo25UITraitChangeRegistration_pSayAC0H10Definition_pXpG_yx_So0H10CollectionCtctSo0H11EnvironmentRzlF
    public func _c_registerForTraitChanges<SelfType: UITraitEnvironment>(
        _ traits: [any CompatUITraitDefinition.Type],
        handler: @escaping (SelfType, UITraitCollection) -> Void
    ) -> any CompatUITraitChangeRegistration {
        // 返回合法的 NSObject 令牌，避免持有引用计数异常
        return CompatTraitChangeToken()
    }
}

extension UIAction {
    // 签名精确对应 iOS 17 新增 selectedImage 参数的便捷初始化器:
    // _$sSo8UIActionC5UIKitE5title8subtitle5image13selectedImage10identifier20discoverabilityTitle10attributes5state7handlerABSS_SSSgSo7UIImageCSgAPSo0A10IdentifieraSgAMSo23UIMenuElementAttributesVSo0pQ5StateVyABctcfC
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
