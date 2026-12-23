import UIKit
import ObjectiveC

// ============================================================================
// iOS 17 外观特征变化登记（registerForTraitChanges）-> iOS 16
// 旧系统只有 traitCollectionDidChange:。在它之后按登记的特征比较新旧值，有变化就回调。
// ============================================================================

final class CompatTraitChangeEntry: NSObject, CompatUITraitChangeRegistration {
    /// 关心的特征的读取方式；为空表示任一特征变化都通知
    let readers: [(UITraitCollection) -> String]
    let fire: (AnyObject, UITraitCollection) -> Void
    init(readers: [(UITraitCollection) -> String], fire: @escaping (AnyObject, UITraitCollection) -> Void) {
        self.readers = readers
        self.fire = fire
    }
    func changed(from old: UITraitCollection?, to new: UITraitCollection) -> Bool {
        guard let old else { return true }
        if readers.isEmpty { return !old.isEqual(new) }
        return readers.contains { $0(old) != $0(new) }
    }
}

private var kCompatTraitEntries: UInt8 = 0

enum CompatTraitChanges {
    private static var hooked = false

    static func entries(_ owner: AnyObject, create: Bool) -> NSMutableArray? {
        if let list = objc_getAssociatedObject(owner, &kCompatTraitEntries) as? NSMutableArray { return list }
        guard create else { return nil }
        let list = NSMutableArray()
        objc_setAssociatedObject(owner, &kCompatTraitEntries, list, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return list
    }

    static func add(_ owner: AnyObject, _ entry: CompatTraitChangeEntry) -> CompatTraitChangeEntry {
        installHooks()
        entries(owner, create: true)?.add(entry)
        return entry
    }

    static func remove(_ owner: AnyObject, _ registration: AnyObject) {
        entries(owner, create: false)?.remove(registration)
    }

    static func notify(_ owner: AnyObject, previous: UITraitCollection?) {
        guard let list = entries(owner, create: false), list.count > 0,
              let env = owner as? UITraitEnvironment else { return }
        let now = env.traitCollection
        let prev = previous ?? UITraitCollection()
        for case let entry as CompatTraitChangeEntry in (list.copy() as? NSArray ?? []) where entry.changed(from: previous, to: now) {
            entry.fire(owner, prev)
        }
    }

    /// 在各类界面对象的 traitCollectionDidChange: 之后追加通知（只装一次）
    static func installHooks() {
        if hooked { return }
        hooked = true
        for name in ["UIView", "UIViewController", "UIPresentationController", "UIWindowScene"] {
            if let cls = NSClassFromString(name) { hook(cls) }
        }
    }

    private static func hook(_ cls: AnyClass) {
        let sel = NSSelectorFromString("traitCollectionDidChange:")
        guard let method = class_getInstanceMethod(cls, sel) else { return }
        typealias Fn = @convention(c) (AnyObject, Selector, UITraitCollection?) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Fn.self)
        let block: @convention(block) (AnyObject, UITraitCollection?) -> Void = { obj, prev in
            original(obj, sel, prev)
            CompatTraitChanges.notify(obj, previous: prev)
        }
        class_replaceMethod(cls, sel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }

    static func reader(_ trait: any CompatUITraitDefinition.Type) -> (UITraitCollection) -> String {
        func open<T: CompatUITraitDefinition>(_ t: T.Type) -> (UITraitCollection) -> String {
            { "\($0[t] as T.Value)" }
        }
        return open(trait)
    }

    /// ObjC 侧传入的特征类（系统没有时是兼容库的 Compat_ 占位类）
    static func reader(objcClass cls: AnyClass) -> ((UITraitCollection) -> String)? {
        var name = NSStringFromClass(cls)
        if name.hasPrefix("Compat_") { name.removeFirst(7) }
        switch name {
        case "UITraitUserInterfaceStyle": return { "\($0.userInterfaceStyle.rawValue)" }
        case "UITraitHorizontalSizeClass": return { "\($0.horizontalSizeClass.rawValue)" }
        case "UITraitVerticalSizeClass": return { "\($0.verticalSizeClass.rawValue)" }
        case "UITraitPreferredContentSizeCategory": return { $0.preferredContentSizeCategory.rawValue }
        case "UITraitUserInterfaceLevel": return { "\($0.userInterfaceLevel.rawValue)" }
        case "UITraitUserInterfaceIdiom": return { "\($0.userInterfaceIdiom.rawValue)" }
        case "UITraitDisplayScale": return { "\($0.displayScale)" }
        case "UITraitDisplayGamut": return { "\($0.displayGamut.rawValue)" }
        case "UITraitLayoutDirection": return { "\($0.layoutDirection.rawValue)" }
        case "UITraitLegibilityWeight": return { "\($0.legibilityWeight.rawValue)" }
        case "UITraitAccessibilityContrast": return { "\($0.accessibilityContrast.rawValue)" }
        case "UITraitActiveAppearance": return { "\($0.activeAppearance.rawValue)" }
        default: return nil
        }
    }

    static func readers(objcTraits traits: NSArray) -> [(UITraitCollection) -> String] {
        var out: [(UITraitCollection) -> String] = []
        for item in traits {
            guard let cls = item as? AnyClass, let r = reader(objcClass: cls) else { return [] }
            out.append(r)
        }
        return out
    }

    /// 目标方法可以不带参数、带一个（特征环境）或两个（特征环境、旧特征）
    static func perform(_ action: Selector, on target: AnyObject, owner: AnyObject, previous: UITraitCollection) {
        guard let obj = target as? NSObject, obj.responds(to: action) else { return }
        switch NSStringFromSelector(action).filter({ $0 == ":" }).count {
        case 0: _ = obj.perform(action)
        case 1: _ = obj.perform(action, with: owner)
        default: _ = obj.perform(action, with: owner, with: previous)
        }
    }
}

func compatRegisterTraits<S>(_ owner: AnyObject, _ traits: [any CompatUITraitDefinition.Type],
                             handler: @escaping (S, UITraitCollection) -> Void) -> any CompatUITraitChangeRegistration {
    let entry = CompatTraitChangeEntry(readers: traits.map { CompatTraitChanges.reader($0) }) { obj, prev in
        if let s = obj as? S { handler(s, prev) }
    }
    return CompatTraitChanges.add(owner, entry)
}

func compatRegisterTraits(_ owner: AnyObject, _ traits: [any CompatUITraitDefinition.Type],
                          action: Selector) -> any CompatUITraitChangeRegistration {
    let entry = CompatTraitChangeEntry(readers: traits.map { CompatTraitChanges.reader($0) }) { obj, prev in
        CompatTraitChanges.perform(action, on: obj, owner: obj, previous: prev)
    }
    return CompatTraitChanges.add(owner, entry)
}

extension UIView {
    public func _c_registerForTraitChanges(_ traits: [any CompatUITraitDefinition.Type], action: Selector) -> any CompatUITraitChangeRegistration {
        compatRegisterTraits(self, traits, action: action)
    }
}

extension UIViewController {
    public func _c_registerForTraitChanges(_ traits: [any CompatUITraitDefinition.Type], action: Selector) -> any CompatUITraitChangeRegistration {
        compatRegisterTraits(self, traits, action: action)
    }
}

extension UIWindowScene {
    public func _c_registerForTraitChanges<SelfType: UITraitEnvironment>(
        _ traits: [any CompatUITraitDefinition.Type],
        handler: @escaping (SelfType, UITraitCollection) -> Void
    ) -> any CompatUITraitChangeRegistration {
        compatRegisterTraits(self, traits, handler: handler)
    }
    public func _c_unregisterForTraitChanges(_ registration: any CompatUITraitChangeRegistration) {
        CompatTraitChanges.remove(self, registration)
    }
}

extension UIPresentationController {
    public func _c_registerForTraitChanges<SelfType: UITraitEnvironment>(
        _ traits: [any CompatUITraitDefinition.Type],
        handler: @escaping (SelfType, UITraitCollection) -> Void
    ) -> any CompatUITraitChangeRegistration {
        compatRegisterTraits(self, traits, handler: handler)
    }
    public func _c_unregisterForTraitChanges(_ registration: any CompatUITraitChangeRegistration) {
        CompatTraitChanges.remove(self, registration)
    }
}

/// ObjC 版 registerForTraitChanges:withHandler: / withAction: / withTarget:action: / unregisterForTraitChanges:
/// 只在系统没有这些方法时添加
@_cdecl("ios16compat_install_trait_change_selectors")
public func _compatInstallTraitChangeSelectors() {
    typealias Handler = @convention(block) (AnyObject, UITraitCollection) -> Void
    let withHandler: @convention(block) (AnyObject, NSArray, Handler?) -> AnyObject = { owner, traits, handler in
        let entry = CompatTraitChangeEntry(readers: CompatTraitChanges.readers(objcTraits: traits)) { obj, prev in handler?(obj, prev) }
        return CompatTraitChanges.add(owner, entry)
    }
    let withAction: @convention(block) (AnyObject, NSArray, Selector) -> AnyObject = { owner, traits, action in
        let entry = CompatTraitChangeEntry(readers: CompatTraitChanges.readers(objcTraits: traits)) { obj, prev in
            CompatTraitChanges.perform(action, on: obj, owner: obj, previous: prev)
        }
        return CompatTraitChanges.add(owner, entry)
    }
    let withTarget: @convention(block) (AnyObject, NSArray, AnyObject, Selector) -> AnyObject = { owner, traits, target, action in
        let entry = CompatTraitChangeEntry(readers: CompatTraitChanges.readers(objcTraits: traits)) { [weak target] obj, prev in
            if let target { CompatTraitChanges.perform(action, on: target, owner: obj, previous: prev) }
        }
        return CompatTraitChanges.add(owner, entry)
    }
    let unregister: @convention(block) (AnyObject, AnyObject) -> Void = { owner, registration in
        CompatTraitChanges.remove(owner, registration)
    }
    let methods: [(String, AnyObject, String)] = [
        ("registerForTraitChanges:withHandler:", withHandler as AnyObject, "@@:@@?"),
        ("registerForTraitChanges:withAction:", withAction as AnyObject, "@@:@:"),
        ("registerForTraitChanges:withTarget:action:", withTarget as AnyObject, "@@:@@:"),
        ("unregisterForTraitChanges:", unregister as AnyObject, "v@:@"),
    ]
    for name in ["UIView", "UIViewController", "UIPresentationController", "UIWindowScene"] {
        guard let cls = NSClassFromString(name) else { continue }
        for (selName, block, types) in methods {
            let sel = NSSelectorFromString(selName)
            if class_respondsToSelector(cls, sel) { continue }
            class_addMethod(cls, sel, imp_implementationWithBlock(block), types)
        }
    }
}

// ============================================================================
// iOS 18 新增的协议一致性：CGSize/CGPoint : Hashable，UIContentSizeCategory : Comparable
// 描述符在 core_shims.S 手工构造；见证表在库加载时从下面布局相同的替身类型复制。
// ============================================================================
public struct SzHashBox: Hashable { var w: CGFloat; var h: CGFloat }
public struct PtHashBox: Hashable { var x: CGFloat; var y: CGFloat }
public struct CscCmpBox: Comparable {
    var raw: UIContentSizeCategory
    /// 系统字号档位从小到大；未指定的排在最前
    static let order: [UIContentSizeCategory] = [
        .unspecified, .extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
        .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
        .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
    ]
    public static func < (a: CscCmpBox, b: CscCmpBox) -> Bool {
        (order.firstIndex(of: a.raw) ?? 0) < (order.firstIndex(of: b.raw) ?? 0)
    }
}

/// out[0..2]：三个替身的见证表；out[3..5]：CGSize、CGPoint、UIContentSizeCategory 的类型描述符
@_cdecl("ios16compat_new_conformances")
public func _compatNewConformances(_ out: UnsafeMutablePointer<UnsafeRawPointer?>) {
    func table<E>(_ e: E) -> UnsafeRawPointer? {
        var e = e
        // 单协议存在容器：3 字值缓冲区 + 类型 + 见证表
        return withUnsafeBytes(of: &e) { $0.load(fromByteOffset: 32, as: UnsafeRawPointer?.self) }
    }
    func descriptor(_ t: Any.Type) -> UnsafeRawPointer? {
        unsafeBitCast(t, to: UnsafeRawPointer.self).load(fromByteOffset: 8, as: UnsafeRawPointer?.self)
    }
    out[0] = table(SzHashBox(w: 0, h: 0) as any Hashable)
    out[1] = table(PtHashBox(x: 0, y: 0) as any Hashable)
    out[2] = table(CscCmpBox(raw: .medium) as any Comparable)
    out[3] = descriptor(CGSize.self)
    out[4] = descriptor(CGPoint.self)
    out[5] = descriptor(UIContentSizeCategory.self)
}
