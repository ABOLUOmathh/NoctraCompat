import Foundation

// MARK: iOS 16.0 没有 ActivityKit（16.1 才加入）时的替身
// ChatGPT 强链接 ActivityKit，iOS 16.0.x 上 dyld 找不到这个库，App 一打开就退出。
// 打包时把 ActivityKit 改成弱链接；系统没有 ActivityKit（或版本低于 16.2、缺少 App 用到的接口）时，
// runtime_activitykit.c 把 App 里所有 ActivityKit 符号的绑定改指到这里的替身。
// 替身的行为就是“这台设备不支持实时活动”：未授权、没有任何活动、创建活动直接报错、更新/结束什么也不做、
// 各种更新序列立即结束。系统有完整 ActivityKit（16.2+）时完全不用这里。
// 名字由 make_aliases.py 的 TYPE_MAP 映射到 ActivityKit 的同名符号。

public protocol CompatActivityAttributes: Decodable, Encodable {
    associatedtype ContentState: Decodable, Encodable, Hashable
}

public struct CompatActivityKitUnsupportedError: Error, LocalizedError {
    public init() {}
    public var errorDescription: String? { "此设备的系统版本不支持实时活动" }
}

public enum CompatActivityState: Equatable, Hashable, Codable, Sendable {
    case active
    case ended
    case dismissed
    case stale
    case pending

    public static func == (lhs: CompatActivityState, rhs: CompatActivityState) -> Bool {
        switch (lhs, rhs) {
        case (.active, .active), (.ended, .ended), (.dismissed, .dismissed), (.stale, .stale), (.pending, .pending):
            return true
        default:
            return false
        }
    }
}

public struct CompatActivityContent<State>: Equatable where State: Decodable, State: Encodable, State: Hashable {
    public var state: State
    public var staleDate: Date?
    public var relevanceScore: Double

    public init(state: State, staleDate: Date?, relevanceScore: Double = 0.0) {
        self.state = state
        self.staleDate = staleDate
        self.relevanceScore = relevanceScore
    }
}

public struct CompatActivityUIDismissalPolicy: Hashable, Sendable {
    let kind: Int
    let date: Date?
    public static var `default`: CompatActivityUIDismissalPolicy { CompatActivityUIDismissalPolicy(kind: 0, date: nil) }
    public static var immediate: CompatActivityUIDismissalPolicy { CompatActivityUIDismissalPolicy(kind: 1, date: nil) }
    public static func after(_ date: Date) -> CompatActivityUIDismissalPolicy { CompatActivityUIDismissalPolicy(kind: 2, date: date) }
}

public struct CompatPushType: Equatable, Sendable {
    let raw: Int
    public static var token: CompatPushType { CompatPushType(raw: 0) }
}

public struct CompatAlertConfiguration {
    public struct AlertSound {
        let name: String?
        public static var `default`: AlertSound { AlertSound(name: nil) }
        public static func named(_ name: String) -> AlertSound { AlertSound(name: name) }
    }

    public var title: LocalizedStringResource
    public var body: LocalizedStringResource
    public var sound: AlertSound

    public init(title: LocalizedStringResource, body: LocalizedStringResource, sound: AlertSound) {
        self.title = title
        self.body = body
        self.sound = sound
    }
}

public final class CompatActivityAuthorizationInfo {
    public init() {}

    public var areActivitiesEnabled: Bool { false }
    public var frequentPushesEnabled: Bool { false }

    public struct ActivityEnablementUpdates: AsyncSequence {
        public typealias Element = Bool
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> Bool? { nil }
        }
        public func makeAsyncIterator() -> Iterator { Iterator() }
    }

    public var activityEnablementUpdates: ActivityEnablementUpdates { ActivityEnablementUpdates() }
}

open class CompatActivity<Attributes> where Attributes: CompatActivityAttributes {
    public final let id: String
    public final let attributes: Attributes

    init(attributes: Attributes) {
        self.id = UUID().uuidString
        self.attributes = attributes
    }

    open var activityState: CompatActivityState { .ended }
    open var content: CompatActivityContent<Attributes.ContentState> {
        fatalError("此设备的系统版本不支持实时活动")
    }
    open var pushToken: Data? { nil }

    public struct ContentUpdates: AsyncSequence {
        public typealias Element = CompatActivityContent<Attributes.ContentState>
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> CompatActivityContent<Attributes.ContentState>? { nil }
        }
        public func makeAsyncIterator() -> Iterator { Iterator() }
    }

    public struct ActivityStateUpdates: AsyncSequence {
        public typealias Element = CompatActivityState
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> CompatActivityState? { nil }
        }
        public func makeAsyncIterator() -> Iterator { Iterator() }
    }

    public struct PushTokenUpdates: AsyncSequence {
        public typealias Element = Data
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async -> Data? { nil }
        }
        public func makeAsyncIterator() -> Iterator { Iterator() }
    }

    open var contentUpdates: ContentUpdates { ContentUpdates() }
    open var activityStateUpdates: ActivityStateUpdates { ActivityStateUpdates() }
    open var pushTokenUpdates: PushTokenUpdates { PushTokenUpdates() }

    public static var activities: [CompatActivity<Attributes>] { [] }

    public static func request(attributes: Attributes,
                               content: CompatActivityContent<Attributes.ContentState>,
                               pushType: CompatPushType? = nil) throws -> CompatActivity<Attributes> {
        throw CompatActivityKitUnsupportedError()
    }

    open func update(_ content: CompatActivityContent<Attributes.ContentState>) async {}

    open func update(_ content: CompatActivityContent<Attributes.ContentState>,
                     alertConfiguration: CompatAlertConfiguration?) async {}

    open func end(_ content: CompatActivityContent<Attributes.ContentState>?,
                  dismissalPolicy: CompatActivityUIDismissalPolicy = .default) async {}
}
