import UIKit
import ObjectiveC

// ============================================================================
// 点击兜底（ChatGPT 专用；开关 compat_off_tapfallback / tabgroup / iconrow）
//
// 现象：iOS 16 的 SwiftUI 在“横向滚动条嵌在竖向滚动页里”的结构中（图像 / 资料库页的标签栏、
// 模板详情的关闭按钮等），把内容的点击位置在竖直方向少算了一段（约 28pt），手指点在按钮上时
// SwiftUI 的手势识别器直接判定失败，按钮没反应；UIKit 层的触点位置和无障碍元素的位置都是对的。
//
// 做法：跟踪单指轻点（位移 < 10pt、时长 < 0.6 秒）。触点所在页面（最近的 _UIHostingView）的
// SwiftUI 手势识别器判定失败、且整个过程中没有任何手势识别器开始/识别时，在该页面的无障碍元素里
// 找包含触点、可用、带按钮特征、面积最小的元素并激活它（与 VoiceOver 双击同一路径）。
// 正常能点的按钮 SwiftUI 不会判定失败，因此不受影响。
//
// 文稿目录存在 compat_off_tapfallback.flag 时不安装（A/B 对比用）。
// 被遮挡判断（compat_off_tapocclusion 关闭）：按钮属于宿主里的 UIKit 子视图、但触摸没落进该子视图时不激活。
// ============================================================================

@_silgen_name("ios16compat_note") private func compatTapNote(_ text: UnsafePointer<CChar>)

private final class CompatTapTracker {
    weak var touch: UITouch?
    weak var host: UIView?
    weak var hitView: UIView?   // 实际接住这次触摸的视图（hitTest 结果）
    var start = CGPoint.zero
    var startTime: TimeInterval = 0
    var swiftUIFailed = false
    var recognized = false
    var tracking = false   // 从按下到延迟检查结束，期间记录识别器状态
    var pendingTab: NSObject?
    var inScroll = false
    var inSheet = false    // 触点视图链里有 UIDropShadowView（以 sheet 方式弹出的页面）   // 触点到宿主视图之间有 SwiftUI 横向滚动条（标签栏所在结构）
    var notes = 0
}

private let compatTapTracker = CompatTapTracker()
private var compatOrigSendEvent: IMP?

private func compatIsSwiftUIRecognizer(_ g: UIGestureRecognizer) -> Bool {
    NSStringFromClass(type(of: g)) == "SwiftUI.UIKitGestureRecognizer"
}

private func compatIsHostingView(_ v: UIView) -> Bool {
    NSStringFromClass(type(of: v)).hasPrefix("_TtGC7SwiftUI14_UIHostingView")
}

private func compatNearestHostingView(_ v: UIView?) -> UIView? {
    var cur = v
    while let c = cur {
        if compatIsHostingView(c) { return c }
        cur = c.superview
    }
    return nil
}

/// 触点视图链里有 UIKit 列表单元格或控件时不兜底：它们靠 touchesEnded 处理点击（不经手势识别器），
/// 这时 SwiftUI 识别器“失败”且无识别器接手是正常的，兜底会造成重复操作（实测侧栏行会被再激活一次）
private func compatHandledByUIKit(_ v: UIView?) -> Bool {
    var cur = v
    while let c = cur {
        if c is UITableViewCell || c is UICollectionViewCell || c is UIControl { return true }
        cur = c.superview
    }
    return false
}

/// 识别器状态变化（替换 -[UIGestureRecognizer setState:]）：只在跟踪中的单指触摸期间记录。
/// 不能在事件前后轮询 touch.gestureRecognizers：UIKit 会把已失败的识别器从触摸上摘掉，轮询永远看不到“失败”。
private var compatOrigSetState: IMP?
private func compatTapStateChanged(_ g: UIGestureRecognizer, _ state: Int) {
    let t = compatTapTracker
    guard t.tracking else { return }
    switch state {
    case UIGestureRecognizer.State.began.rawValue, UIGestureRecognizer.State.ended.rawValue:
        t.recognized = true
    case UIGestureRecognizer.State.failed.rawValue:
        if compatIsSwiftUIRecognizer(g) { t.swiftUIFailed = true }
    default:
        break
    }
}

/// 收集页面里所有可用、带按钮特征的无障碍元素（屏幕坐标），面积超过屏幕 1/4 的不要
private func compatCollectButtons(in root: NSObject) -> [(NSObject, CGRect, UIAccessibilityTraits)] {
    var out: [(NSObject, CGRect, UIAccessibilityTraits)] = []
    var visited = 0
    let screen = UIScreen.main.bounds
    let maxArea = screen.width * screen.height * 0.25
    func walk(_ o: NSObject, _ depth: Int) {
        guard depth < 60, visited < 3000 else { return }
        visited += 1
        if o.isAccessibilityElement {
            let f = o.accessibilityFrame
            let traits = o.accessibilityTraits
            if traits.contains(.button), !traits.contains(.notEnabled), f.width * f.height > 0, f.width * f.height < maxArea {
                out.append((o, f, traits))
            }
            return
        }
        if let els = o.accessibilityElements, !els.isEmpty {
            for e in els { if let e = e as? NSObject { walk(e, depth + 1) } }
            return
        }
        let n = o.accessibilityElementCount()
        if n > 0, n != NSNotFound, n < 100_000 {
            for i in 0..<n { if let e = o.accessibilityElement(at: i) as? NSObject { walk(e, depth + 1) } }
            return
        }
        if let v = o as? UIView {
            if v.isHidden || v.alpha < 0.01 { return }
            for s in v.subviews { walk(s, depth + 1) }
        }
    }
    walk(root, 0)
    return out
}

/// 包含触点、面积最小的按钮
private func compatButtonAt(_ p: CGPoint, in buttons: [(NSObject, CGRect, UIAccessibilityTraits)]) -> (NSObject, CGRect, UIAccessibilityTraits)? {
    buttons.filter { $0.1.contains(p) }.min { $0.1.width * $0.1.height < $1.1.width * $1.1.height }
}

private func compatTapNoteLine(_ kind: String, _ point: CGPoint, _ el: NSObject, _ ok: Bool) {
    let t = compatTapTracker
    guard t.notes < 30 else { return }
    t.notes += 1
    let label = (el.accessibilityLabel ?? "").prefix(30)
    let line = "[iOS16Compat] 点击兜底（\(kind)）：(\(Int(point.x)),\(Int(point.y)))，激活按钮「\(label)」结果=\(ok)"
    line.withCString { compatTapNote($0) }
}

/// 标签组：触点所在按钮与同一排（中心高度差 < 6pt、高度差 < 10pt）的某个按钮带“已选中”特征（可以是它自己）。
/// iOS 16 上横向滚动条（嵌在竖向页面里）内容的 SwiftUI 点击区域整体上移约 28pt：点标签的显示位置时，
/// SwiftUI 要么判定失败，要么经模糊匹配把点击判给附近的其他按钮（图像页实测会打开下方第一张模板卡片）。
private func compatTabAt(host: UIView, screenPoint sp: CGPoint) -> NSObject? {
    let buttons = compatCollectButtons(in: host)
    guard let (el, f, _) = compatButtonAt(sp, in: buttons) else { return nil }
    let isTabGroup = buttons.contains { other in
        other.2.contains(.selected) && abs(other.1.midY - f.midY) < 6 && abs(other.1.height - f.height) < 10
    }
    return isTabGroup ? el : nil
}

/// 图标按钮行（只在 sheet 内用）：触点明确落在一个小按钮内（≤ 60×60，离边缘 ≥ 4pt），同一行 80pt 内还有大小相近的按钮。
/// 模板详情页右上角“分享 / ×”：iOS 16 上 × 不可命中，SwiftUI 按模糊半径（约 45pt）把点 × 判给分享。
private func compatIconRowButtonAt(host: UIView, screenPoint sp: CGPoint) -> NSObject? {
    let buttons = compatCollectButtons(in: host)
    guard let (el, f, _) = compatButtonAt(sp, in: buttons), f.width <= 60, f.height <= 60,
          f.insetBy(dx: 4, dy: 4).contains(sp) else { return nil }
    let hasNeighbor = buttons.contains { other in
        other.0 !== el && abs(other.1.midY - f.midY) < 4 && abs(other.1.width - f.width) < 6
            && abs(other.1.height - f.height) < 6 && abs(other.1.midX - f.midX) < 80
    }
    return hasNeighbor ? el : nil
}

/// 无障碍元素所属的 UIView：元素本身是视图就是它，否则沿 accessibilityContainer 往上找
private func compatOwningView(_ el: NSObject) -> UIView? {
    var cur: Any? = el
    for _ in 0..<40 {
        if let v = cur as? UIView { return v }
        guard let o = cur as? NSObject else { return nil }
        if let e = o as? UIAccessibilityElement { cur = e.accessibilityContainer; continue }
        if o.responds(to: NSSelectorFromString("accessibilityContainer")) {
            cur = o.value(forKey: "accessibilityContainer"); continue
        }
        return nil
    }
    return nil
}

/// 按钮被宿主自己的 SwiftUI 内容盖住：按钮属于宿主里面的某个 UIKit 子视图（导航栏、列表等），
/// 而这次触摸被宿主（或其他子视图）接住、没有落进那个子视图。实测 ChatGPT 语音模式整页黑色背景盖住导航栏，
/// 点左上角空白处会把看不见的“菜单”激活、打开侧栏；点语音球会激活它背后的任务行。
private func compatOccluded(_ el: NSObject, host: UIView, hitView: UIView?) -> Bool {
    guard let hit = hitView, let owner = compatOwningView(el), owner !== host,
          owner.isDescendant(of: host) else { return false }
    return !hit.isDescendant(of: owner)
}

private func compatTapFallbackFire(host: UIView, window: UIWindow, point: CGPoint, hitView: UIView?) {
    let sp = window.convert(point, to: nil)
    // 只在触点所属的宿主视图里找：搜整个窗口会找到被模态页遮住的下层按钮（实测误找到详情页背后的卡片）
    guard let (el, _, _) = compatButtonAt(sp, in: compatCollectButtons(in: host)) else { return }
    if !CompatSwitch.off("tapocclusion"), compatOccluded(el, host: host, hitView: hitView) {
        compatTapNoteSkip(point, el)
        return
    }
    compatTapNoteLine("未响应", point, el, el.accessibilityActivate())
}

private func compatTapNoteSkip(_ point: CGPoint, _ el: NSObject) {
    let t = compatTapTracker
    guard t.notes < 30 else { return }
    t.notes += 1
    let label = (el.accessibilityLabel ?? "").prefix(30)
    let line = "[iOS16Compat] 点击兜底：(\(Int(point.x)),\(Int(point.y)))「\(label)」被页面内容遮挡，不激活"
    line.withCString { compatTapNote($0) }
}

private func compatTapHandle(_ window: UIWindow, _ event: UIEvent, before: Bool) {
    guard event.type == .touches, let touches = event.allTouches else { return }
    let t = compatTapTracker
    guard touches.count == 1, let touch = touches.first else {
        t.touch = nil
        t.tracking = false
        return
    }
    switch touch.phase {
    case .began:
        if before {
            t.touch = touch
            t.start = touch.location(in: window)
            t.startTime = touch.timestamp
            t.swiftUIFailed = false
            t.recognized = false
            t.tracking = true
            t.pendingTab = nil
            t.host = compatHandledByUIKit(touch.view) ? nil : compatNearestHostingView(touch.view)
            t.hitView = touch.view
            t.inScroll = false
            t.inSheet = false
            var sv: UIView? = touch.view
            while let c = sv {
                if NSStringFromClass(type(of: c)) == "UIDropShadowView" {
                    // 全屏弹出（如 ChatGPT 主界面）的外框也是 UIDropShadowView，但它不是 sheet：
                    // 若当作 sheet，输入栏的“模型/听写/语音”一排小按钮会被图标行兜底抢走，
                    // 而听写按钮的动作在 SwiftUI 手势里、无障碍激活无效 → 点麦克风没反应。
                    let f = c.convert(c.bounds, to: window)
                    let full = f.minY < 1 && f.height >= window.bounds.height - 1
                    t.inSheet = !full
                    break
                }
                sv = c.superview
            }
            var v = touch.view
            while let c = v, c !== t.host {
                // 只看横向滚动条（标签栏）；竖向的聊天列表等不做标签组检查，避免每次点击都构建无障碍树
                if let sv = c as? UIScrollView, NSStringFromClass(type(of: c)) == "SwiftUI.HostingScrollView",
                   sv.alwaysBounceHorizontal || sv.contentSize.width > sv.bounds.width + 1,
                   sv.contentSize.height <= sv.bounds.height + 1, !sv.alwaysBounceVertical {
                    t.inScroll = true; break
                }
                v = c.superview
            }
        }
    case .ended:
        guard t.touch === touch else { return }
        if before {
            // 横向滚动条里的标签：在 SwiftUI 处理抬手之前取消它对这次触摸的识别，改由无障碍激活该标签
            let p = touch.location(in: window)
            guard t.inScroll || t.inSheet, let host = t.host,
                  hypot(p.x - t.start.x, p.y - t.start.y) < 10, touch.timestamp - t.startTime < 0.6 else { return }
            let sp = window.convert(p, to: nil)
            var target: NSObject?
            if t.inScroll, !CompatSwitch.off("tabgroup") { target = compatTabAt(host: host, screenPoint: sp) }
            if target == nil, t.inSheet, !CompatSwitch.off("iconrow") { target = compatIconRowButtonAt(host: host, screenPoint: sp) }
            guard let tab = target else { return }
            for g in host.gestureRecognizers ?? [] where compatIsSwiftUIRecognizer(g) {
                g.isEnabled = false
                g.isEnabled = true
            }
            t.tracking = false
            t.pendingTab = tab
            return
        }
        if let tab = t.pendingTab {
            t.pendingTab = nil
            t.touch = nil
            let p = touch.location(in: window)
            DispatchQueue.main.async {
                if !tab.accessibilityTraits.contains(.selected) {
                    compatTapNoteLine(t.inScroll ? "标签" : "图标按钮", p, tab, tab.accessibilityActivate())
                }
            }
            return
        }
        t.touch = nil
        let p = touch.location(in: window)
        let moved = hypot(p.x - t.start.x, p.y - t.start.y)
        let duration = touch.timestamp - t.startTime
        guard moved < 10, duration < 0.6, let host = t.host else { t.tracking = false; return }
        // SwiftUI 识别器可能在抬起事件处理完后才判定失败，延迟一点再看
        let hitView = t.hitView
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak host, weak window, weak hitView] in
            let t = compatTapTracker
            guard t.tracking, t.touch == nil else { return }  // 期间已开始新的触摸
            t.tracking = false
            guard let host, let window, host.window === window else { return }
            if t.swiftUIFailed && !t.recognized {
                compatTapFallbackFire(host: host, window: window, point: p, hitView: hitView)
            }
        }
    case .cancelled:
        if t.touch === touch { t.touch = nil; t.tracking = false }
    default:
        break
    }
}

@_cdecl("ios16compat_install_tap_fallback")
public func ios16compat_install_tap_fallback() {
    if CompatSwitch.off("tapfallback") { return }
    let sel = #selector(UIWindow.sendEvent(_:))
    guard compatOrigSendEvent == nil, let m = class_getInstanceMethod(UIWindow.self, sel) else { return }
    typealias SendEvent = @convention(c) (UIWindow, Selector, UIEvent) -> Void
    let block: @convention(block) (UIWindow, UIEvent) -> Void = { window, event in
        compatTapHandle(window, event, before: true)
        if let imp = compatOrigSendEvent { unsafeBitCast(imp, to: SendEvent.self)(window, sel, event) }
        compatTapHandle(window, event, before: false)
    }
    compatOrigSendEvent = method_setImplementation(m, imp_implementationWithBlock(block))

    let stateSel = NSSelectorFromString("setState:")
    guard compatOrigSetState == nil, let ms = class_getInstanceMethod(UIGestureRecognizer.self, stateSel) else { return }
    typealias SetState = @convention(c) (UIGestureRecognizer, Selector, Int) -> Void
    let stateBlock: @convention(block) (UIGestureRecognizer, Int) -> Void = { g, state in
        if let imp = compatOrigSetState { unsafeBitCast(imp, to: SetState.self)(g, stateSel, state) }
        compatTapStateChanged(g, state)
    }
    compatOrigSetState = method_setImplementation(ms, imp_implementationWithBlock(stateBlock))
}
