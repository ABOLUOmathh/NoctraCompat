// iOS 17/18 新增的 ObjC 类：应用按类名直接引用，这里用同名类提供可工作的实现（不再用 NSObject 占位）
import Foundation
import QuartzCore
import UIKit
import AVFoundation
import Accessibility

// MARK: UIUpdateLink（iOS 18 的逐帧更新回调）

@objc(UIUpdateInfo) public final class CompatUpdateInfo: NSObject {
    @objc public var modelTime: TimeInterval = 0
    @objc public var completionDeadlineTime: TimeInterval = 0
    @objc public var estimatedPresentationTime: TimeInterval = 0
    @objc public var isImmediatePresentationExpected: Bool { false }
    @objc public var isLowLatencyEventDispatchConfirmed: Bool { false }
}

@objc(UIUpdateActionPhase) public final class CompatUpdateActionPhase: NSObject {
    let order: Int
    init(_ order: Int) { self.order = order }
    @objc public static let beforeEventDispatch = CompatUpdateActionPhase(0)
    @objc public static let afterEventDispatch = CompatUpdateActionPhase(1)
    @objc public static let beforeCADisplayLinkDispatch = CompatUpdateActionPhase(2)
    @objc public static let afterCADisplayLinkDispatch = CompatUpdateActionPhase(3)
    @objc public static let beforeCATransactionCommit = CompatUpdateActionPhase(4)
    @objc public static let afterCATransactionCommit = CompatUpdateActionPhase(5)
    @objc public static let beforeLowLatencyEventDispatch = CompatUpdateActionPhase(6)
    @objc public static let afterLowLatencyEventDispatch = CompatUpdateActionPhase(7)
    @objc public static let beforeLowLatencyCATransactionCommit = CompatUpdateActionPhase(8)
    @objc public static let afterLowLatencyCATransactionCommit = CompatUpdateActionPhase(9)
    @objc public static let afterUpdateScheduled = CompatUpdateActionPhase(-1)
    @objc public static let afterUpdateComplete = CompatUpdateActionPhase(10)
}

/// CADisplayLink 会强引用目标，用中转对象避免更新链接无法释放
private final class CompatUpdateTarget: NSObject {
    weak var link: CompatUpdateLink?
    @objc func tick(_ display: CADisplayLink) { link?.run(at: display.targetTimestamp) }
}

/// 需要连续更新时按屏幕刷新率回调；否则在主循环每次提交界面之前回调
@objc(UIUpdateLink) public final class CompatUpdateLink: NSObject {
    public typealias Handler = @convention(block) (CompatUpdateLink, CompatUpdateInfo) -> Void
    private var actions: [(order: Int, call: (CompatUpdateLink, CompatUpdateInfo) -> Void)] = []
    private var display: CADisplayLink?
    private var observer: CFRunLoopObserver?
    private let info = CompatUpdateInfo()
    private weak var view: UIView?
    private var tiedToView = false

    @objc(updateLinkForView:) public static func _make(view: UIView) -> CompatUpdateLink {
        let link = CompatUpdateLink()
        link.view = view
        link.tiedToView = true
        return link
    }
    @objc(updateLinkForView:actionHandler:) public static func _make(view: UIView, handler: @escaping Handler) -> CompatUpdateLink {
        let link = _make(view: view)
        link._add(handler)
        return link
    }
    @objc(updateLinkForWindowScene:) public static func _make(scene: UIWindowScene) -> CompatUpdateLink { CompatUpdateLink() }
    @objc(updateLinkForWindowScene:actionHandler:) public static func _make(scene: UIWindowScene, handler: @escaping Handler) -> CompatUpdateLink {
        let link = CompatUpdateLink()
        link._add(handler)
        return link
    }

    @objc(addActionToPhase:handler:) public func _add(phase: CompatUpdateActionPhase, _ handler: @escaping Handler) {
        let at = actions.firstIndex { $0.order > phase.order } ?? actions.count
        actions.insert((order: phase.order, call: { handler($0, $1) }), at: at)
    }
    @objc(addActionWithHandler:) public func _add(_ handler: @escaping Handler) { _add(phase: .beforeCADisplayLinkDispatch, handler) }
    @objc(addActionToPhase:target:selector:) public func _add(phase: CompatUpdateActionPhase, target: NSObject, selector: Selector) {
        _add(phase: phase) { [weak target] link, info in _ = target?.perform(selector, with: link, with: info) }
    }
    @objc(addActionWithTarget:selector:) public func _add(target: NSObject, selector: Selector) {
        _add(phase: .beforeCADisplayLinkDispatch, target: target, selector: selector)
    }

    private var enabled = false
    @objc public var isEnabled: Bool {
        @objc(isEnabled) get { enabled }
        @objc(setEnabled:) set { if enabled != newValue { enabled = newValue; refresh() } }
    }
    @objc public var requiresContinuousUpdates = false { didSet { if oldValue != requiresContinuousUpdates { refresh() } } }
    @objc public var wantsLowLatencyEventDispatch = false
    @objc public var wantsImmediatePresentation = false
    @objc public var preferredFrameRateRange: CAFrameRateRange = .default { didSet { display?.preferredFrameRateRange = preferredFrameRateRange } }
    @objc public var currentUpdateInfo: CompatUpdateInfo { info }

    private func refresh() {
        display?.invalidate()
        display = nil
        if let o = observer { CFRunLoopObserverInvalidate(o); observer = nil }
        guard enabled else { return }
        if requiresContinuousUpdates {
            let target = CompatUpdateTarget()
            target.link = self
            let d = CADisplayLink(target: target, selector: #selector(CompatUpdateTarget.tick(_:)))
            d.preferredFrameRateRange = preferredFrameRateRange
            d.add(to: .main, forMode: .common)
            display = d
        } else {
            // 系统在 2000000 处提交界面，排在它之前
            let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_990_000) { [weak self] _, _ in
                self?.run(at: CACurrentMediaTime() + 1.0 / 60)
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
            observer = o
        }
    }

    fileprivate func run(at time: TimeInterval) {
        if tiedToView, view?.window == nil { return }
        info.modelTime = time
        info.completionDeadlineTime = time
        info.estimatedPresentationTime = time
        for a in actions where enabled { a.call(self, info) }
    }

    deinit {
        display?.invalidate()
        if let o = observer { CFRunLoopObserverInvalidate(o) }
    }
}

// MARK: AVAudioApplication（iOS 17 的麦克风权限与静音状态）

@objc(AVAudioApplication) public final class CompatAudioApplication: NSObject {
    private static let instance = CompatAudioApplication()
    @objc(sharedInstance) public static func _shared() -> CompatAudioApplication { instance }
    // 取值与 AVAudioSession.RecordPermission 相同
    @objc public var recordPermission: Int { Int(AVAudioSession.sharedInstance().recordPermission.rawValue) }
    @objc(requestRecordPermissionWithCompletionHandler:)
    public static func _request(_ done: @escaping @convention(block) (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { done($0) }
    }
    private var muted = false
    @objc public var isInputMuted: Bool { muted }
    @objc(setInputMuted:error:) public func _setMuted(_ value: Bool, error: UnsafeMutableRawPointer?) -> Bool {
        muted = value
        return true
    }
    @objc(setInputMuteStateChangeHandler:error:)
    public func _setHandler(_ handler: AnyObject?, error: UnsafeMutableRawPointer?) -> Bool { true }
}

// MARK: UIStandardTextCursorView（iOS 17 的标准文本光标视图）
// 以前由构建脚本生成继承 NSObject 的占位类，ChatGPT 在听写时布局文本视图会 alloc + initWithFrame:
// → 无法识别的方法 → 闪退。这里给出真正的 UIView：tintColor 填充的竖条，可闪烁。

@objc(UIStandardTextCursorView) open class CompatStandardTextCursorView: UIView {
    private static let blinkKey = "compat.cursor.blink"

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = tintColor
        layer.cornerRadius = 1
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        isUserInteractionEnabled = false
    }

    open override func tintColorDidChange() {
        super.tintColorDidChange()
        backgroundColor = tintColor
    }

    // ObjC 名称与系统一致：@property (getter=isBlinking) BOOL blinking → isBlinking / setBlinking:
    private var _blinking = false
    @objc open var isBlinking: Bool {
        @objc(isBlinking) get { _blinking }
        @objc(setBlinking:) set {
            let changed = newValue != _blinking
            _blinking = newValue
            if changed { resetBlinkAnimation() }
        }
    }

    @objc open func resetBlinkAnimation() {
        layer.removeAnimation(forKey: Self.blinkKey)
        layer.opacity = 1
        guard _blinking else { return }
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = [1, 1, 0, 0, 1]
        a.keyTimes = [0, 0.45, 0.5, 0.95, 1]
        a.duration = 1.0
        a.repeatCount = .infinity
        a.beginTime = CACurrentMediaTime() + 0.5   // 系统光标在移动后先常亮一会再闪
        layer.add(a, forKey: Self.blinkKey)
    }

    open override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, _blinking { resetBlinkAnimation() }
    }
}

// MARK: UITextSelectionDisplayInteraction（iOS 17 的选区/光标显示交互）
// 与 UIStandardTextCursorView 配套；以前也是 NSObject 占位，initWithTextInput:delegate: 会闪退。
// iOS 16 上文本控件自己绘制光标和选区，这里只提供可安装、可调用的交互对象，不额外绘制。

@objc(UITextSelectionDisplayInteraction) public final class CompatTextSelectionDisplayInteraction: NSObject, UIInteraction {
    @objc public private(set) weak var view: UIView?
    @objc public private(set) weak var textInput: AnyObject?
    @objc public private(set) weak var delegate: AnyObject?
    // @property (getter=isActivated) BOOL activated → isActivated / setActivated:
    private var _activated = false
    @objc public var isActivated: Bool {
        @objc(isActivated) get { _activated }
        @objc(setActivated:) set { _activated = newValue }
    }
    @objc public var cursorView: UIView = CompatStandardTextCursorView(frame: .zero)
    @objc public var highlightView: UIView = UIView(frame: .zero)
    @objc public var handleViews: [UIView] = []

    @objc(initWithTextInput:delegate:)
    public init(textInput: AnyObject, delegate: AnyObject) {
        self.textInput = textInput
        self.delegate = delegate
        super.init()
    }

    public func willMove(to view: UIView?) {}
    public func didMove(to view: UIView?) { self.view = view }
    @objc public func setNeedsSelectionUpdate() {}
    @objc public func layoutManagedSubviews() {}
}

// MARK: ASWebAuthenticationSession 的回调描述（iOS 17.4）

@objc(ASWebAuthenticationSessionCallback) public final class CompatWebAuthCallback: NSObject {
    @objc public private(set) var compatScheme: String?
    private var host: String?
    private var path: String?
    @objc(callbackWithCustomScheme:) public static func _scheme(_ scheme: String) -> CompatWebAuthCallback {
        let c = CompatWebAuthCallback()
        c.compatScheme = scheme
        return c
    }
    @objc(callbackWithHTTPSHost:path:) public static func _https(_ host: String, path: String) -> CompatWebAuthCallback {
        let c = CompatWebAuthCallback()
        c.host = host
        c.path = path
        return c
    }
    @objc(matchesURL:) public func _matches(_ url: URL) -> Bool {
        if let s = compatScheme { return url.scheme?.caseInsensitiveCompare(s) == .orderedSame }
        return url.scheme == "https" && url.host == host && url.path == path
    }
}

// MARK: 缩放转场（iOS 18）。iOS 16 使用系统默认转场

@objc(UIZoomTransitionOptions) public final class CompatZoomTransitionOptions: NSObject {
    @objc public var interactiveDismissShouldBegin: AnyObject?
    @objc public var dimmingColor: UIColor?
    @objc public var dimmingVisualEffect: UIVisualEffect?

    @_silgen_name("$sSo23UIZoomTransitionOptionsC5UIKitE21alignmentRectProviderSo6CGRectVSgSo0ab9AlignmentF7ContextCcSgvs")
    public func _compatSetAlignment(_ provider: __owned ((AnyObject) -> CGRect?)?) {}
}

@objc(UIViewControllerTransition) public final class CompatViewControllerTransition: NSObject {
    @_silgen_name("$sSo26UIViewControllerTransitionC5UIKitE4zoom7options18sourceViewProviderABXDSo06UIZoomC7OptionsCSg_So0A0CSgSo0jc6SourcehI7ContextCctFZ")
    public static func _zoom(options: CompatZoomTransitionOptions?, source: @escaping (AnyObject) -> UIView?) -> CompatViewControllerTransition {
        CompatViewControllerTransition()
    }
}

// MARK: 无障碍播报优先级（iOS 17）

public enum CompatAnnouncementPriorityAttribute: AttributedStringKey {
    public enum AnnouncementPriority: Hashable, Sendable { case `default`, low, high }
    public typealias Value = AnnouncementPriority
    public static let name = "UIAccessibilitySpeechAttributeAnnouncementPriority"
}

// MARK: 相机水平角度（iOS 17）。按设备方向给出角度，方向改变时通知观察者

@objc(AVCaptureDeviceRotationCoordinator) public final class CompatRotationCoordinator: NSObject {
    @objc public private(set) weak var device: AVCaptureDevice?
    @objc public private(set) weak var previewLayer: CALayer?
    @objc public private(set) dynamic var videoRotationAngleForHorizonLevelPreview: CGFloat = 90
    @objc public private(set) dynamic var videoRotationAngleForHorizonLevelCapture: CGFloat = 90
    private var token: NSObjectProtocol?

    @objc(initWithDevice:previewLayer:) public init(device: AVCaptureDevice, layer: CALayer?) {
        self.device = device
        previewLayer = layer
        super.init()
        DispatchQueue.main.async { [weak self] in
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            self?.refresh()
        }
        token = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    deinit { if let token { NotificationCenter.default.removeObserver(token) } }

    private func refresh() {
        let front = device?.position == .front
        let angle: CGFloat
        switch UIDevice.current.orientation {
        case .portrait: angle = 90
        case .portraitUpsideDown: angle = 270
        case .landscapeLeft: angle = front ? 180 : 0
        case .landscapeRight: angle = front ? 0 : 180
        default: return
        }
        if videoRotationAngleForHorizonLevelCapture != angle { videoRotationAngleForHorizonLevelCapture = angle }
        // 预览跟随界面方向
        let interface = (previewLayer?.delegate as? UIView)?.window?.windowScene?.interfaceOrientation
            ?? UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }.first
        let preview: CGFloat
        switch interface {
        case .landscapeRight?: preview = front ? 180 : 0
        case .landscapeLeft?: preview = front ? 0 : 180
        case .portraitUpsideDown?: preview = 270
        default: preview = 90
        }
        if videoRotationAngleForHorizonLevelPreview != preview { videoRotationAngleForHorizonLevelPreview = preview }
    }
}
