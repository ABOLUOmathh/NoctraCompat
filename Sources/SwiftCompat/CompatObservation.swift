import Foundation

// ============================================================================
// libswiftObservation.dylib 兼容实现（iOS 17+ -> iOS 16.0+）
// 覆盖全部 8 个符号：
//   - Observation.Observable (Mp)
//   - Observation.ObservationRegistrar (Mn, Ma, init, access, willSet, didSet, withMutation)
// ============================================================================

public protocol CompatObservable {}

/// 内部可观察变更广播通知名（供需要时驱动 UI 刷新）
public enum CompatObservationEvents {
    public static let didMutateNotification = Notification.Name("NoctraCompat.ObservationDidMutate")
}

/// SwiftUI 依赖图（AttributeGraph）的少量入口。全部按名查找，任何一个缺失就整体停用，退回到不通知的旧行为。
private struct CompatGraphAPI {
    typealias GetCurrent = @convention(c) () -> UInt32
    typealias CreateWeak = @convention(c) (UInt32) -> UInt64
    typealias GetWeak = @convention(c) (UInt64) -> UInt32
    typealias Invalidate = @convention(c) (UInt32) -> Void

    /// AGAttributeNil
    static let none: UInt32 = 2

    let getCurrent: GetCurrent
    let createWeak: CreateWeak
    let getWeak: GetWeak
    let invalidate: Invalidate

    static let shared: CompatGraphAPI? = {
        let path = "/System/Library/PrivateFrameworks/AttributeGraph.framework/AttributeGraph"
        guard let handle = dlopen(path, RTLD_LAZY),
              let current = dlsym(handle, "AGGraphGetCurrentAttribute"),
              let create = dlsym(handle, "AGCreateWeakAttribute"),
              let get = dlsym(handle, "AGWeakAttributeGetAttribute"),
              let invalidate = dlsym(handle, "AGGraphInvalidateValue") else { return nil }
        return CompatGraphAPI(
            getCurrent: unsafeBitCast(current, to: GetCurrent.self),
            createWeak: unsafeBitCast(create, to: CreateWeak.self),
            getWeak: unsafeBitCast(get, to: GetWeak.self),
            invalidate: unsafeBitCast(invalidate, to: Invalidate.self))
    }()
}

/// 记录“哪个界面节点读过哪个属性”。节点用弱引用保存，界面销毁后自动失效。
private final class CompatObservationStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var readers: [AnyKeyPath: Set<UInt64>] = [:]

    func recordRead(_ keyPath: AnyKeyPath) {
        guard let api = CompatGraphAPI.shared else { return }
        let attribute = api.getCurrent()
        // 不在界面计算过程中读取（普通业务代码）时无需记录
        guard attribute != CompatGraphAPI.none else { return }
        let weak = api.createWeak(attribute)
        lock.lock()
        readers[keyPath, default: []].insert(weak)
        lock.unlock()
    }

    func notifyChange(_ keyPath: AnyKeyPath) {
        lock.lock()
        // 取走即清空：界面重新计算时会再次登记
        let pending = readers.removeValue(forKey: keyPath)
        lock.unlock()
        guard let pending = pending, !pending.isEmpty else { return }
        // 依赖图更新过程中不允许改动节点，统一放到主线程下一轮执行
        DispatchQueue.main.async {
            guard let api = CompatGraphAPI.shared else { return }
            for weak in pending {
                let attribute = api.getWeak(weak)
                if attribute != CompatGraphAPI.none { api.invalidate(attribute) }
            }
        }
    }
}

public struct CompatObservationRegistrar: Sendable {
    private let storage: CompatObservationStorage

    public init() {
        self.storage = CompatObservationStorage()
    }

    public func access<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        storage.recordRead(keyPath)
    }

    public func willSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {}

    public func didSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        storage.notifyChange(keyPath)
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
