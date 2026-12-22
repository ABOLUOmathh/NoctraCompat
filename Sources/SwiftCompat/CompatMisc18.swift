// 其他框架中 iOS 17/18 新增、应用启动与聊天主流程会用到的零散接口
import Foundation
import SwiftUI
import UIKit
import PhotosUI
import Accessibility

// MARK: WidgetKit 控制中心控件（iOS 18 功能，iOS 16 无对应界面，刷新请求忽略）

public struct CompatControlInfo: Sendable {
    public let kind: String
}

public class CompatControlCenter: @unchecked Sendable {
    fileprivate static let instance = CompatControlCenter()

    @_silgen_name("$s9WidgetKit13ControlCenterC14reloadControls6ofKindySS_tFTj")
    public final func _compatReload(ofKind kind: String) {}

    @_silgen_name("$s9WidgetKit13ControlCenterC15currentControlsSayAA0C4InfoVGyYaKFTj")
    public final func _compatCurrent() async throws -> [CompatControlInfo] { [] }
}

@_silgen_name("$s9WidgetKit13ControlCenterC6sharedACvgZ")
public func _compatControlCenterShared() -> CompatControlCenter { CompatControlCenter.instance }

// MARK: MarketplaceKit 安装来源（iOS 16 无法查询，如实返回“其他”）

public enum CompatAppDistributor: Hashable, Sendable {
    case appStore
    case testFlight
    case marketplace(String)
    case web
    case other

    public static var current: CompatAppDistributor { get async { .other } }
}

// MARK: 无障碍播报

public protocol Compat_AccessibilityNotifications {
    var _compatText: String { get }
}

public struct CompatAccessibilityAnnouncement: Compat_AccessibilityNotifications {
    let text: String
    public var _compatText: String { text }

    @_silgen_name("$s13Accessibility0A12NotificationO12AnnouncementVyAESScfC")
    public static func _make(_ s: __owned String) -> CompatAccessibilityAnnouncement { .init(text: s) }

    @_silgen_name("$s13Accessibility0A12NotificationO12AnnouncementVyAE10Foundation16AttributedStringVcfC")
    public static func _make(_ s: __owned AttributedString) -> CompatAccessibilityAnnouncement {
        .init(text: NSAttributedString(s).string)
    }
}

extension Compat_AccessibilityNotifications {
    @_silgen_name("$s13Accessibility01_A13NotificationsPAAE4postyyF")
    public func _compatPost() {
        let text = _compatText
        DispatchQueue.main.async { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

@_silgen_name("$sSo21AccessibilitySettingsV0A0E40prefersNonBlinkingTextInsertionIndicatorSbvgZ")
public func _compatPrefersNonBlinking() -> Bool { false }

// MARK: Foundation

extension String {
    @_silgen_name("$sSS10FoundationE4data5using20allowLossyConversionAA4DataVSgSSAAE8EncodingV_SbtF")
    public func _compatData(using encoding: String.Encoding, allowLossyConversion lossy: Bool) -> Data? {
        (self as NSString).data(using: encoding.rawValue, allowLossyConversion: lossy)
    }
}

extension URLComponents {
    @_silgen_name("$s10Foundation13URLComponentsV6string25encodingInvalidCharactersACSgSSh_SbtcfC")
    public static func _compatInit(string: __shared String, encodingInvalidCharacters: Bool) -> URLComponents? {
        if let c = NSURLComponents(string: string) { return c as URLComponents }
        guard encodingInvalidCharacters else { return nil }
        let allowed = CharacterSet(charactersIn: "%#?/:@!$&'()*+,;=-._~"
            + "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard let fixed = (string as NSString).addingPercentEncoding(withAllowedCharacters: allowed),
              let c = NSURLComponents(string: fixed) else { return nil }
        return c as URLComponents
    }
}

// 这些下划线方法是新版标准接口内联后的落点；只用逐个移动实现，避免与标准接口互相调用
extension AttributedString.CharacterView {
    @_silgen_name("$s10Foundation16AttributedStringV13CharacterViewV6_countSivg")
    public func _compatCount() -> Int { _compatDistance(from: startIndex, to: endIndex) }

    @_silgen_name("$s10Foundation16AttributedStringV13CharacterViewV9_distance4from2toSiAC5IndexV_AJtF")
    public func _compatDistance(from start: AttributedString.Index, to end: AttributedString.Index) -> Int {
        let forward = start <= end
        var i = forward ? start : end
        let stop = forward ? end : start
        var n = 0
        while i < stop {
            i = index(after: i)
            n += forward ? 1 : -1
        }
        return n
    }

    @_silgen_name("$s10Foundation16AttributedStringV13CharacterViewV6_index_8offsetByAC5IndexVAI_SitF")
    public func _compatIndex(_ start: AttributedString.Index, offsetBy distance: Int) -> AttributedString.Index {
        var i = start
        for _ in 0..<abs(distance) { i = distance > 0 ? index(after: i) : index(before: i) }
        return i
    }

    @_silgen_name("$s10Foundation16AttributedStringV13CharacterViewV6_index_8offsetBy07limitedH0AC5IndexVSgAJ_SiAJtF")
    public func _compatIndex(_ start: AttributedString.Index, offsetBy distance: Int,
                             limitedBy limit: AttributedString.Index) -> AttributedString.Index? {
        var i = start
        for _ in 0..<abs(distance) {
            if i == limit { return nil }
            i = distance > 0 ? index(after: i) : index(before: i)
        }
        return i
    }
}

// MARK: 照片选择器的 iOS 17 选项（iOS 16 选择器没有这些外观选项，忽略）

@available(iOS 18.0, *)
extension PHPickerConfiguration {
    public var _compatDisabled: PHPickerCapabilities {
        @_silgen_name("$s8PhotosUI21PHPickerConfigurationV20disabledCapabilitiesSo0cF0Vvg") get { [] }
        @_silgen_name("$s8PhotosUI21PHPickerConfigurationV20disabledCapabilitiesSo0cF0Vvs") set {}
    }
    public var _compatEdges: NSDirectionalRectEdge {
        @_silgen_name("$s8PhotosUI21PHPickerConfigurationV26edgesWithoutContentMarginsSo21NSDirectionalRectEdgeVvg") get { [] }
        @_silgen_name("$s8PhotosUI21PHPickerConfigurationV26edgesWithoutContentMarginsSo21NSDirectionalRectEdgeVvs") set {}
    }
}

// MARK: 与 UIKit trait 互通的 SwiftUI 环境值

@available(iOS 18.0, *)
public protocol CompatUITraitBridgedEnvironmentKey: EnvironmentKey {
    static func read(from traitCollection: UITraitCollection) -> Value
    static func write(to mutableTraits: inout any UIMutableTraits, value: Value)
}

private func compatRead<K: EnvironmentKey>(_ e: EnvironmentValues, _ key: K.Type) -> K.Value { e[key] }
private func compatWrite<K: EnvironmentKey>(_ e: inout EnvironmentValues, _ key: K.Type, _ v: K.Value) { e[key] = v }

@available(iOS 18.0, *)
extension EnvironmentValues {
    public subscript<K: CompatUITraitBridgedEnvironmentKey>(_compat key: K.Type) -> K.Value {
        @_silgen_name("$s7SwiftUI17EnvironmentValuesVy5ValueQzxmcAA014UITraitBridgedC3KeyRzluig")
        get { compatRead(self, key) }
        @_silgen_name("$s7SwiftUI17EnvironmentValuesVy5ValueQzxmcAA014UITraitBridgedC3KeyRzluis")
        set { compatWrite(&self, key, newValue) }
    }
}
