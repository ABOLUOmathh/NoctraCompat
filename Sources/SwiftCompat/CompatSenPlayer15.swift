// SenPlayer 6.4.99 在 iOS 15 上缺的 iOS 16/17 接口。实现按 iOS 15 自身能力做：做不到的如实返回“不支持”，让应用走自己的退路。
import Foundation
import SwiftUI
import UIKit
import AVFoundation

// MARK: Transition.animation（iOS 17）

public struct CompatAnimatedTransition<Base: CompatTransition>: CompatTransition {
    let base: Base
    let anim: Animation?
    public func _c_toAnyTransition() -> AnyTransition { base._c_toAnyTransition().animation(anim) }
}

extension CompatTransition {
    public func animation(_ animation: Animation?) -> some CompatTransition {
        CompatAnimatedTransition(base: self, anim: animation)
    }
}

// MARK: 环境中的 @Observable 对象（iOS 17）

struct CompatObjectID<T: AnyObject>: Hashable {}

private struct CompatObjectKey<T: AnyObject>: EnvironmentKey {
    static var defaultValue: T? { nil }
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs === rhs }
}

extension EnvironmentValues {
    subscript<T: AnyObject>(compatObject id: CompatObjectID<T>) -> T? {
        get { self[CompatObjectKey<T>.self] }
        set { self[CompatObjectKey<T>.self] = newValue }
    }

    subscript<T: AnyObject>(compatRequired id: CompatObjectID<T>) -> T {
        guard let value = self[CompatObjectKey<T>.self] else {
            fatalError("No Observable object of type \(T.self) found. A View.environment(_:) for \(T.self) may be missing as an ancestor of this view.")
        }
        return value
    }
}

extension Environment {
    @_silgen_name("$s7SwiftUI11EnvironmentVyACyxGxmcRlzC11Observation10ObservableRzlufC")
    public static func _compatRequired(_ type: Value.Type) -> Environment<Value> where Value: AnyObject, Value: CompatObservable {
        Environment(\EnvironmentValues.[compatRequired: CompatObjectID<Value>()])
    }

    @_silgen_name("$s7SwiftUI11EnvironmentVyACyqd__SgGqd__mcADRszRld__C11Observation10ObservableRd__lufC")
    public static func _compatOptional<T: AnyObject>(_ type: T.Type) -> Environment<T?> where Value == T?, T: CompatObservable {
        Environment<T?>(\EnvironmentValues.[compatObject: CompatObjectID<T>()])
    }
}

extension View {
    public func _c_environment<T: AnyObject>(_ object: T?) -> some View where T: CompatObservable {
        self.environment(\EnvironmentValues.[compatObject: CompatObjectID<T>()], object)
    }
}

// MARK: 半屏弹窗（iOS 16 PresentationDetent）→ iOS 15 UISheetPresentationController（只有中等 / 全屏两档）

public struct CompatPresentationDetent: Hashable, Sendable {
    let kind: Int
    let value: CGFloat
    public static var large: CompatPresentationDetent { .init(kind: 0, value: 0) }
    public static var medium: CompatPresentationDetent { .init(kind: 1, value: 0) }
    public static func height(_ height: CGFloat) -> CompatPresentationDetent { .init(kind: 2, value: height) }
    public static func fraction(_ fraction: CGFloat) -> CompatPresentationDetent { .init(kind: 3, value: fraction) }

    /// 自定义高度按占屏比例就近映射到中等或全屏
    var isMediumLike: Bool {
        switch kind {
        case 1: return true
        case 2: return value <= UIScreen.main.bounds.height * 0.6
        case 3: return value <= 0.6
        default: return false
        }
    }
}

public struct CompatPresentationContentInteraction: Equatable, Sendable {
    let raw: Int
    public static var automatic: Self { .init(raw: 0) }
    public static var resizes: Self { .init(raw: 1) }
    public static var scrolls: Self { .init(raw: 2) }
}

private struct CompatSheetConfigurator: UIViewControllerRepresentable {
    let detents: Set<CompatPresentationDetent>?
    let grabber: Visibility?

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ vc: Controller, context: Context) {
        vc.detents = detents
        vc.grabber = grabber
        vc.apply()
    }

    final class Controller: UIViewController {
        var detents: Set<CompatPresentationDetent>?
        var grabber: Visibility?
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); apply() }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); apply() }

        func apply() {
            var top: UIViewController = self
            while let p = top.parent { top = p }
            guard top.presentingViewController != nil, let sheet = top.sheetPresentationController else { return }
            let detents = self.detents
            let grabber = self.grabber
            sheet.animateChanges {
                if let detents = detents, !detents.isEmpty {
                    var list: [UISheetPresentationController.Detent] = []
                    if detents.contains(where: { $0.isMediumLike }) { list.append(.medium()) }
                    if detents.contains(where: { !$0.isMediumLike }) { list.append(.large()) }
                    sheet.detents = list
                }
                if let grabber = grabber { sheet.prefersGrabberVisible = grabber == .visible }
            }
        }
    }
}

// MARK: 其他 iOS 16/17 静态值与修饰器

public struct CompatIsSelectionEnabledTraitKey: _ViewTraitKey {
    public static var defaultValue: Bool { true }
}

public struct CompatMenuOrder: Equatable, Hashable, Sendable {
    let raw: Int
    public static var automatic: CompatMenuOrder { .init(raw: 0) }
    public static var priority: CompatMenuOrder { .init(raw: 1) }
    public static var fixed: CompatMenuOrder { .init(raw: 2) }
}

extension ButtonBorderShape {
    /// iOS 17 圆形：正方形按钮上的胶囊形即圆形
    public static var _c_circle: ButtonBorderShape { .capsule }
}

extension HorizontalAlignment {
    public static var _c_listRowSeparatorLeading: HorizontalAlignment { .leading }
}

extension View {
    public func _c_presentationDetents(_ detents: Set<CompatPresentationDetent>) -> some View {
        background(CompatSheetConfigurator(detents: detents, grabber: nil).frame(width: 0, height: 0))
    }
    public func _c_presentationDragIndicator(_ visibility: Visibility) -> some View {
        background(CompatSheetConfigurator(detents: nil, grabber: visibility).frame(width: 0, height: 0))
    }
    public func _c_presentationContentInteraction(_ behavior: CompatPresentationContentInteraction) -> some View { self }
    public func _c_searchable(text: Binding<String>, isPresented: Binding<Bool>, placement: SearchFieldPlacement, prompt: Text?) -> some View {
        self.searchable(text: text, placement: placement, prompt: prompt)
    }
    /// iOS 16 navigationDestination(isPresented:)：iOS 15 的 NavigationView 里用隐藏的 NavigationLink 实现
    public func _c_navigationDestination<V: View>(isPresented: Binding<Bool>, destination: () -> V) -> some View {
        let page = destination()
        return background(NavigationLink(isActive: isPresented, destination: { page }, label: { EmptyView() }).hidden())
    }
    /// iOS 16 View.bold(_:)：在当前字体上加粗
    public func _c_bold(_ isActive: Bool = true) -> some View {
        transformEnvironment(\.font) { f in if isActive { f = (f ?? .body).bold() } }
    }
    public func _c_menuOrder(_ order: CompatMenuOrder) -> some View { self }
}

// MARK: MetalFX（iOS 16）：iOS 15 没有，如实报告不支持，应用退回普通缩放

@objc(MTLFXSpatialScalerDescriptor) public final class CompatMTLFXSpatialScalerDescriptor: NSObject {
    @objc public var colorTextureFormat: UInt = 0
    @objc public var outputTextureFormat: UInt = 0
    @objc public var inputWidth: Int = 0
    @objc public var inputHeight: Int = 0
    @objc public var outputWidth: Int = 0
    @objc public var outputHeight: Int = 0
    @objc public var colorProcessingMode: Int = 0
    @objc(supportsDevice:) public class func supportsDevice(_ device: AnyObject?) -> Bool { false }
    @objc(newSpatialScalerWithDevice:) public func newSpatialScaler(device: AnyObject?) -> AnyObject? { nil }
}

// MARK: 相机水平角度（iOS 17）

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

