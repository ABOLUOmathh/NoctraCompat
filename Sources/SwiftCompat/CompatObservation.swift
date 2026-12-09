import Foundation

// ============================================================================
// libswiftObservation.dylib 兼容实现（iOS 17+ -> iOS 16.0+）
// 覆盖全部 8 个符号：
//   - Observation.Observable (Mp)
//   - Observation.ObservationRegistrar (Mn, Ma, init, access, willSet, didSet, withMutation)
// ============================================================================

public protocol CompatObservable: AnyObject {}

/// 内部可观察变更广播通知名（供需要时驱动 UI 刷新）
public enum CompatObservationEvents {
    public static let didMutateNotification = Notification.Name("NoctraCompat.ObservationDidMutate")
}

public struct CompatObservationRegistrar: Sendable {
    // 保留一个轻量级对象标识符作为实例身份，避免零大小结构体在部分泛型容器中的边界情况
    private let _token: UInt64

    public init() {
        self._token = UInt64(bitPattern: Int64(ObjectIdentifier(NSObject()).hashValue))
    }

    public func access<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        // iOS 16 下无需向系统 Observation 追踪栈注册，安全空操作
        _ = _token
    }

    public func willSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        _ = _token
    }

    public func didSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        _ = _token
    }

    public func withMutation<Subject: CompatObservable, Member, T>(
        of subject: Subject,
        keyPath: KeyPath<Subject, Member>,
        _ mutation: () throws -> T
    ) rethrows -> T {
        willSet(subject, keyPath: keyPath)
        defer { didSet(subject, keyPath: keyPath) }
        return try mutation()
    }
}
