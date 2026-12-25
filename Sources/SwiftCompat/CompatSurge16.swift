// ============================================================================
// Surge 6.1.1 专用（surge16 分支）：iOS 17 的 ObjC 接口在 iOS 16 上的替代
// 依据 tools/app_selectors.py + 手机 selcheck + audit_guards：以下调用点没有版本判断，走到即闪退
//   - -[UIViewController setContentUnavailableConfiguration:]（19 处，模块 / 日志簿 / 脚本等空列表）
//   - -registerForTraitChanges:withAction:（10 处，外观变化）
//   - -setAccessibilityLabelBlock: / -setAccessibilityActivateBlock:
//   - +[NSSymbolReplaceContentTransition replaceDownUpTransition] / -[UIImageView setSymbolImage:withContentTransition:]
//   - -[NEVPNProtocol setExcludeAPNs:] / setExcludeCellularServices:（开启 VPN 时）
//   - -[WKPreferences setInactiveSchedulingPolicy:]（网络扩展）
// 原则：系统已有的方法一律不动，只补没有的。
// ============================================================================
import Foundation
import UIKit
import NetworkExtension
import WebKit
import ObjectiveC

// MARK: - 主程序强引用的 iOS 17 类（缺了启动就失败）

@objc(NSSymbolReplaceContentTransition)
public final class CompatSurgeSymbolReplaceTransition: NSObject {
    @objc public class func transition() -> CompatSurgeSymbolReplaceTransition { .init() }
    @objc public class func replaceDownUpTransition() -> CompatSurgeSymbolReplaceTransition { .init() }
    @objc public class func replaceUpUpTransition() -> CompatSurgeSymbolReplaceTransition { .init() }
    @objc public class func replaceOffUpTransition() -> CompatSurgeSymbolReplaceTransition { .init() }
    @objc public func transitionWithByLayer() -> CompatSurgeSymbolReplaceTransition { self }
    @objc public func transitionWithWholeSymbol() -> CompatSurgeSymbolReplaceTransition { self }
}

/// registerForTraitChanges: 传入的特征类，只作标识用
@objc(UITraitUserInterfaceStyle) public final class CompatSurgeTraitUserInterfaceStyle: NSObject {}
@objc(UITraitHorizontalSizeClass) public final class CompatSurgeTraitHorizontalSizeClass: NSObject {}
@objc(UITraitPreferredContentSizeCategory) public final class CompatSurgeTraitPreferredContentSizeCategory: NSObject {}

// MARK: - 安装入口（runtime.c 的构造函数调用）

@_cdecl("ios16compat_surge_install")
public func ios16compat_surge_install() {
    CompatSurgeEmptyState.install()
    CompatSurgeTraitChanges.install()
    CompatSurgeMisc.install()
}

private func compatAdd(_ cls: AnyClass?, _ name: String, _ block: Any, _ types: String) {
    guard let cls = cls else { return }
    let sel = sel_registerName(name)
    if class_getInstanceMethod(cls, sel) != nil { return }  // 系统（或父类）已有：不动
    class_addMethod(cls, sel, imp_implementationWithBlock(block), types)
}

// MARK: - 空列表提示 contentUnavailableConfiguration

private enum CompatSurgeEmptyState {
    static var configKey: UInt8 = 0
    static var viewKey: UInt8 = 0
    static var pendingKey: UInt8 = 0
    static var baseUpdateIMP: IMP?

    static func install() {
        let vc: AnyClass = UIViewController.self
        let set: @convention(block) (UIViewController, AnyObject?) -> Void = { vc, cfg in
            objc_setAssociatedObject(vc, &configKey, cfg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            // 视图控制器的方法只会在主线程被调用
            MainActor.assumeIsolated { apply(vc, cfg) }
        }
        let get: @convention(block) (UIViewController) -> AnyObject? = { vc in
            objc_getAssociatedObject(vc, &configKey) as AnyObject?
        }
        compatAdd(vc, "setContentUnavailableConfiguration:", set, "v@:@")
        compatAdd(vc, "contentUnavailableConfiguration", get, "@@:")

        // iOS 17 由系统在需要时回调应用重写的 updateContentUnavailableConfigurationUsingState:；
        // iOS 16 没人回调，这里在 setNeedsUpdateContentUnavailableConfiguration 时补一次（同一轮合并）
        let updSel = sel_registerName("updateContentUnavailableConfigurationUsingState:")
        let needSel = sel_registerName("setNeedsUpdateContentUnavailableConfiguration")
        if class_getInstanceMethod(vc, updSel) == nil {
            let noop: @convention(block) (UIViewController, AnyObject?) -> Void = { _, _ in }
            class_addMethod(vc, updSel, imp_implementationWithBlock(noop), "v@:@")
        }
        baseUpdateIMP = class_getInstanceMethod(vc, updSel).map { method_getImplementation($0) }
        let need: @convention(block) (UIViewController) -> Void = { vc in requestUpdate(vc) }
        let needIMP = imp_implementationWithBlock(need)
        if let m = class_getInstanceMethod(vc, needSel), class_getInstanceMethod(class_getSuperclass(vc), needSel) == nil {
            method_setImplementation(m, needIMP)  // 主库在 UIViewController 上装的是空实现，换成会回调的版本
        } else {
            class_addMethod(vc, needSel, needIMP, "v@:")
        }
    }

    static func requestUpdate(_ vc: UIViewController) {
        let updSel = sel_registerName("updateContentUnavailableConfigurationUsingState:")
        guard let m = class_getInstanceMethod(type(of: vc), updSel),
              method_getImplementation(m) != baseUpdateIMP else { return }  // 应用没重写就不用回调
        if objc_getAssociatedObject(vc, &pendingKey) != nil { return }
        objc_setAssociatedObject(vc, &pendingKey, true, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        DispatchQueue.main.async { [weak vc] in
            guard let vc = vc else { return }
            objc_setAssociatedObject(vc, &pendingKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            _ = vc.perform(updSel, with: nil)
        }
    }

    /// 能生成内容视图就显示（iOS 16 的 UIKit 里有未公开的同名配置类），否则只记下配置、不显示
    @MainActor static func apply(_ vc: UIViewController, _ cfg: AnyObject?) {
        if let old = objc_getAssociatedObject(vc, &viewKey) as? UIView {
            if let tv = vc.view as? UITableView, tv.backgroundView === old { tv.backgroundView = nil }
            else if let cv = vc.view as? UICollectionView, cv.backgroundView === old { cv.backgroundView = nil }
            else { old.removeFromSuperview() }
            objc_setAssociatedObject(vc, &viewKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        guard let content = cfg as? UIContentConfiguration, vc.isViewLoaded else { return }
        let view = content.makeContentView()
        objc_setAssociatedObject(vc, &viewKey, view, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        // 列表页放在背景视图里（随列表、不挡行）；普通页面盖在内容上面，铺满安全区
        if let tv = vc.view as? UITableView {
            tv.backgroundView = view
        } else if let cv = vc.view as? UICollectionView {
            cv.backgroundView = view
        } else {
            view.translatesAutoresizingMaskIntoConstraints = false
            vc.view.addSubview(view)
            let g = vc.view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: g.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: g.trailingAnchor),
                view.topAnchor.constraint(equalTo: g.topAnchor),
                view.bottomAnchor.constraint(equalTo: g.bottomAnchor),
            ])
        }
    }
}

// MARK: - registerForTraitChanges:（外观、尺寸类、字号变化时回调）

private final class CompatSurgeTraitRegistration: NSObject {
    weak var target: AnyObject?
    let action: Selector?
    let handler: AnyObject?
    init(target: AnyObject?, action: Selector?, handler: AnyObject?) {
        self.target = target; self.action = action; self.handler = handler
    }
}

private enum CompatSurgeTraitChanges {
    static var regsKey: UInt8 = 0
    typealias DidChange = @convention(c) (AnyObject, Selector, UITraitCollection?) -> Void
    typealias Handler = @convention(block) (AnyObject, UITraitCollection?) -> Void

    static func install() {
        for cls in [UIView.self, UIViewController.self, UIPresentationController.self] as [AnyClass] {
            let withAction: @convention(block) (AnyObject, NSArray?, Selector) -> AnyObject = { env, _, action in
                add(env, CompatSurgeTraitRegistration(target: env, action: action, handler: nil))
            }
            let withTarget: @convention(block) (AnyObject, NSArray?, AnyObject?, Selector) -> AnyObject = { env, _, target, action in
                add(env, CompatSurgeTraitRegistration(target: target, action: action, handler: nil))
            }
            let withHandler: @convention(block) (AnyObject, NSArray?, AnyObject?) -> AnyObject = { env, _, handler in
                add(env, CompatSurgeTraitRegistration(target: nil, action: nil, handler: handler))
            }
            compatAdd(cls, "registerForTraitChanges:withAction:", withAction, "@@:@:")
            compatAdd(cls, "registerForTraitChanges:withTarget:action:", withTarget, "@@:@@:")
            compatAdd(cls, "registerForTraitChanges:withHandler:", withHandler, "@@:@@?")
        }
        // 只挂在 UIView / UIViewController 基类上：子类重写后调用 super 的都会经过这里
        for cls in [UIView.self, UIViewController.self] as [AnyClass] {
            let sel = #selector(UITraitEnvironment.traitCollectionDidChange(_:))
            guard let m = class_getInstanceMethod(cls, sel) else { continue }
            let orig = unsafeBitCast(method_getImplementation(m), to: DidChange.self)
            let hook: @convention(block) (AnyObject, UITraitCollection?) -> Void = { obj, prev in
                orig(obj, sel, prev)
                fire(obj, prev)
            }
            if class_addMethod(cls, sel, imp_implementationWithBlock(hook), method_getTypeEncoding(m)) == false {
                method_setImplementation(m, imp_implementationWithBlock(hook))
            }
        }
    }

    static func add(_ env: AnyObject, _ reg: CompatSurgeTraitRegistration) -> AnyObject {
        let list = (objc_getAssociatedObject(env, &regsKey) as? NSMutableArray) ?? {
            let a = NSMutableArray()
            objc_setAssociatedObject(env, &regsKey, a, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            return a
        }()
        list.add(reg)
        return reg
    }

    static func fire(_ env: AnyObject, _ prev: UITraitCollection?) {
        guard let list = objc_getAssociatedObject(env, &regsKey) as? NSArray, list.count > 0,
              let now = (env as? UITraitEnvironment)?.traitCollection else { return }
        if let prev = prev,
           prev.userInterfaceStyle == now.userInterfaceStyle,
           prev.horizontalSizeClass == now.horizontalSizeClass,
           prev.preferredContentSizeCategory == now.preferredContentSizeCategory { return }
        for case let reg as CompatSurgeTraitRegistration in list {
            if let h = reg.handler {
                unsafeBitCast(h, to: Handler.self)(env, prev)
            } else if let t = reg.target as? NSObject, let a = reg.action, t.responds(to: a) {
                switch NSStringFromSelector(a).filter({ $0 == ":" }).count {
                case 0: _ = t.perform(a)
                case 1: _ = t.perform(a, with: env)
                default: _ = t.perform(a, with: env, with: prev)
                }
            }
        }
    }
}

// MARK: - 其他零散方法

private enum CompatSurgeMisc {
    typealias LabelBlock = @convention(block) () -> NSString?

    static func install() {
        // 无障碍文字块：取一次值写进 accessibilityLabel；激活块忽略（系统默认行为照常）
        let labelBlock: @convention(block) (NSObject, AnyObject?) -> Void = { obj, block in
            guard let block = block else { return }
            obj.accessibilityLabel = unsafeBitCast(block, to: LabelBlock.self)() as String?
        }
        let ignoreBlock: @convention(block) (NSObject, AnyObject?) -> Void = { _, _ in }
        compatAdd(NSObject.self, "setAccessibilityLabelBlock:", labelBlock, "v@:@?")
        compatAdd(NSObject.self, "setAccessibilityValueBlock:", ignoreBlock, "v@:@?")
        compatAdd(NSObject.self, "setAccessibilityHintBlock:", ignoreBlock, "v@:@?")
        compatAdd(NSObject.self, "setAccessibilityActivateBlock:", ignoreBlock, "v@:@?")

        // 图标切换动画：直接换图
        let setSym: @convention(block) (UIImageView, UIImage?, AnyObject?) -> Void = { iv, img, _ in iv.image = img }
        let setSymOpt: @convention(block) (UIImageView, UIImage?, AnyObject?, AnyObject?) -> Void = { iv, img, _, _ in iv.image = img }
        compatAdd(UIImageView.self, "setSymbolImage:withContentTransition:", setSym, "v@:@@")
        compatAdd(UIImageView.self, "setSymbolImage:withContentTransition:options:", setSymOpt, "v@:@@@")

        // VPN 排除项（iOS 16.4 / 17）：16.3 及以下没有这些开关，忽略设置、读取为 NO
        let setBool: @convention(block) (NSObject, Bool) -> Void = { _, _ in }
        let getBool: @convention(block) (NSObject) -> Bool = { _ in false }
        for name in ["ExcludeAPNs", "ExcludeCellularServices", "ExcludeDeviceCommunication"] {
            compatAdd(NEVPNProtocol.self, "set\(name):", setBool, "v@:B")
            compatAdd(NEVPNProtocol.self, name.prefix(1).lowercased() + name.dropFirst(), getBool, "B@:")
        }

        // 网页后台调度策略（iOS 17.4）：忽略
        let setLong: @convention(block) (NSObject, Int) -> Void = { _, _ in }
        let getLong: @convention(block) (NSObject) -> Int = { _ in 0 }
        compatAdd(WKPreferences.self, "setInactiveSchedulingPolicy:", setLong, "v@:q")
        compatAdd(WKPreferences.self, "inactiveSchedulingPolicy", getLong, "q@:")
    }
}
