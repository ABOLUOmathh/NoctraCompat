// iOS 17 StoreKit：Transaction.storefront。
// iOS 15/16 的交易没有这个属性；系统 Storefront 没有公开构造方法，这里返回当前 App Store 地区（与交易发生地区在绝大多数情况下一致）。
import Foundation
import StoreKit

private final class CompatStorefrontCache: @unchecked Sendable {
    static let shared = CompatStorefrontCache()
    private let lock = NSLock()
    private var value: Storefront?
    private var started = false

    func get() -> Storefront? {
        lock.lock(); let v = value; let s = started; started = true; lock.unlock()
        if let v { return v }
        if !s { refresh() }
        // 首次读取：最多等 3 秒拿到当前地区
        let sem = DispatchSemaphore(value: 0)
        Task.detached { _ = await Storefront.current.map { self.set($0) }; sem.signal() }
        _ = sem.wait(timeout: .now() + 3)
        lock.lock(); defer { lock.unlock() }
        return value
    }

    private func set(_ s: Storefront) { lock.lock(); value = s; lock.unlock() }

    private func refresh() {
        Task.detached { for await s in Storefront.updates { self.set(s) } }
    }
}

extension Transaction {
    public var _c_storefront: Storefront {
        guard let s = CompatStorefrontCache.shared.get() else {
            fatalError("[iOS15Compat] Transaction.storefront：当前无法取得 App Store 地区")
        }
        return s
    }
}
