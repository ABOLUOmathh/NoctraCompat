import UIKit
import ObjectiveC

// ============================================================================
// 点击兜底（ChatGPT 专用）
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
// ============================================================================

@_silgen_name("ios16compat_note") private func compatTapNote(_ text: UnsafePointer<CChar>)

private final class CompatTapTracker {
    weak var touch: UITouch?
    weak var host: UIView?
    var start = CGPoint.zero
    var startTime: TimeInterval = 0
    var swiftUIFailed = false
    var recognized = false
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

/// 记录本次触摸过程中：所在页面的 SwiftUI 识别器是否失败、是否有任何识别器开始/识别
private func compatTapObserve(_ touch: UITouch) {
    let t = compatTapTracker
    guard let grs = touch.gestureRecognizers else { return }
    for g in grs {
        switch g.state {
        case .began, .changed, .ended:
            t.recognized = true
        case .failed:
            if compatIsSwiftUIRecognizer(g), let host = t.host, g.view === host { t.swiftUIFailed = true }
        default:
            break
        }
    }
}

/// 在页面的无障碍元素里找包含触点（屏幕坐标）、可用、带按钮特征、面积最小的元素
private func compatFindButton(in root: NSObject, at p: CGPoint) -> NSObject? {
    var best: NSObject?
    var bestArea = CGFloat.greatestFiniteMagnitude
    var visited = 0
    let screen = UIScreen.main.bounds
    let maxArea = screen.width * screen.height * 0.25
    func walk(_ o: NSObject, _ depth: Int) {
        guard depth < 60, visited < 3000 else { return }
        visited += 1
        if o.isAccessibilityElement {
            let f = o.accessibilityFrame
            let traits = o.accessibilityTraits
            if traits.contains(.button), !traits.contains(.notEnabled), f.contains(p) {
                let area = f.width * f.height
                if area > 0, area < maxArea, area < bestArea { best = o; bestArea = area }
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
    return best
}

private func compatTapFallbackFire(host: UIView, window: UIWindow, point: CGPoint) {
    let screenPoint = window.convert(point, to: nil)
    guard let el = compatFindButton(in: host, at: screenPoint) else { return }
    let ok = el.accessibilityActivate()
    let t = compatTapTracker
    if t.notes < 20 {
        t.notes += 1
        let label = (el.accessibilityLabel ?? "").prefix(30)
        let line = "[iOS16Compat] 点击兜底：SwiftUI 未响应 (\(Int(point.x)),\(Int(point.y)))，激活按钮「\(label)」结果=\(ok)"
        line.withCString { compatTapNote($0) }
    }
}

private func compatTapHandle(_ window: UIWindow, _ event: UIEvent, before: Bool) {
    guard event.type == .touches, let touches = event.allTouches else { return }
    let t = compatTapTracker
    guard touches.count == 1, let touch = touches.first else {
        t.touch = nil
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
            t.host = compatNearestHostingView(touch.view)
        } else if t.touch === touch {
            compatTapObserve(touch)
        }
    case .moved, .stationary:
        if !before, t.touch === touch { compatTapObserve(touch) }
    case .ended:
        guard t.touch === touch else { return }
        if before {
            compatTapObserve(touch)
            return
        }
        compatTapObserve(touch)  // 轻点类识别器在抬起时才识别，抬起处理后再看一次
        t.touch = nil
        let p = touch.location(in: window)
        let moved = hypot(p.x - t.start.x, p.y - t.start.y)
        let duration = touch.timestamp - t.startTime
        guard t.swiftUIFailed, !t.recognized, moved < 10, duration < 0.6, let host = t.host else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak host, weak window] in
            guard let host, let window, host.window === window else { return }
            compatTapFallbackFire(host: host, window: window, point: p)
        }
    case .cancelled:
        if t.touch === touch { t.touch = nil }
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
}
