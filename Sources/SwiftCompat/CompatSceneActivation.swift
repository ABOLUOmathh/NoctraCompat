import UIKit

@_silgen_name("ios16compat_note") private func sceneNote(_ text: UnsafePointer<CChar>)

// ============================================================================
// UISceneSessionActivationRequest / UIApplication.activateSceneSession（iOS 17+）
// Muse 退出登录后用它重新激活当前场景；iOS 16 上原来只有占位符号，调用即跳到空地址闪退。
// iOS 16 用 requestSceneSessionActivation(_:userActivity:options:errorHandler:) 完成同样的事。
// 映射：make_aliases.py 把 CompatUISceneSessionActivationRequest 对应到 UIKit.UISceneSessionActivationRequest。
// ============================================================================

public struct CompatUISceneSessionActivationRequest {
    public var role: UISceneSession.Role
    public var session: UISceneSession?
    public var userActivity: NSUserActivity?
    public var options: UIScene.ActivationRequestOptions?

    public init(session: UISceneSession, userActivity: NSUserActivity? = nil, options: UIScene.ActivationRequestOptions? = nil) {
        self.role = session.role
        self.session = session
        self.userActivity = userActivity
        self.options = options
    }

    public init(role: UISceneSession.Role = .windowApplication, userActivity: NSUserActivity? = nil, options: UIScene.ActivationRequestOptions? = nil) {
        self.role = role
        self.session = nil
        self.userActivity = userActivity
        self.options = options
    }
}

extension UIApplication {
    public func activateSceneSession(for request: CompatUISceneSessionActivationRequest, errorHandler: ((Error) -> Void)? = nil) {
        sceneNote("[iOS16Compat] activateSceneSession → requestSceneSessionActivation（已有会话=\(request.session != nil)）")
        requestSceneSessionActivation(request.session, userActivity: request.userActivity, options: request.options, errorHandler: errorHandler)
    }
}
