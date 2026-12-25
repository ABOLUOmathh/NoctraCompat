import Foundation
import UIKit
import Darwin
import ObjectiveC
import QuartzCore

// ============================================================================
// libswiftObservation.dylib 兼容实现（iOS 17+ -> iOS 15.0+）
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
    typealias CreateWeak = @convention(c) (UInt32) -> UInt64
    typealias GetWeak = @convention(c) (UInt64) -> UInt32
    typealias Invalidate = @convention(c) (UInt32) -> Void

    /// AGAttributeNil
    static let none: UInt32 = 2

    let createWeak: CreateWeak
    let getWeak: GetWeak
    let invalidate: Invalidate
    let input: CompatGraphInputAPI?
    /// 保存“当前更新”线程变量编号的地址，由 AGGraphGetCurrentAttribute 的指令解出。
    let updateKeySlot: UnsafeRawPointer

    /// 正在计算的界面节点，不在界面计算过程中则返回 none。全程只读，不调用系统函数：
    /// - 界面图创建之前线程变量编号为 0，而 0 号位是线程自身的地址，系统函数会误读并崩溃；
    /// - 后台线程可能有更新对象但没有正在计算的节点（帧栈为空），系统函数同样会崩溃；
    /// - 计算 body 时指针最低位带“暂不更新”标记，系统函数会返回空，这里忽略该标记。
    func currentAttribute() -> UInt32 {
        let key = updateKeySlot.load(as: UInt.self)
        guard key != 0, key < 768, let value = pthread_getspecific(pthread_key_t(key)),
              let update = UnsafeRawPointer(bitPattern: UInt(bitPattern: value) & ~UInt(1)) else {
            return CompatGraphAPI.none
        }
        let frames = update.load(fromByteOffset: 0x60, as: UInt.self)
        let count = update.load(fromByteOffset: 0x68, as: UInt.self)
        guard count != 0, let base = UnsafeRawPointer(bitPattern: frames) else { return CompatGraphAPI.none }
        return base.load(fromByteOffset: Int(count - 1) * 8, as: UInt32.self)
    }

    /// 核对 AGGraphGetCurrentAttribute 的指令并解出线程变量编号的地址；任何一条不符就返回 nil（停用通知）。
    private static func decodeKeySlot(_ function: UnsafeMutableRawPointer) -> UnsafeRawPointer? {
        let pc = UInt(bitPattern: function) & ((1 << 39) - 1)
        guard let code = UnsafeRawPointer(bitPattern: pc) else { return nil }
        func word(_ i: Int) -> UInt32 { code.load(fromByteOffset: i * 4, as: UInt32.self) }
        guard word(0) & 0x9F00_001F == 0x9000_0008,   // adrp x8, page
              word(1) & 0xFFC0_03FF == 0x9100_0108,   // add  x8, x8, #off
              word(2) == 0xF940_0108,                 // ldr  x8, [x8]
              word(3) == 0xD53B_D069,                 // mrs  x9, TPIDRRO_EL0
              word(4) == 0xF868_7928,                 // ldr  x8, [x9, x8, lsl #3]
              word(9) == 0xA946_2109,                 // ldp  x9, x8, [x8, #0x60]
              word(10) == 0x8B08_0D28,                // add  x8, x9, x8, lsl #3
              word(11) == 0xB85F_8100 else { return nil } // ldur w0, [x8, #-0x8]
        let adrp = word(0)
        let low = Int((adrp >> 29) & 3)
        var pages = (Int((adrp >> 5) & 0x7FFFF) << 2) | low
        if pages >= 1 << 20 { pages -= 1 << 21 }
        let address = Int(pc & ~UInt(0xFFF)) + (pages << 12) + Int((word(1) >> 10) & 0xFFF)
        return UnsafeRawPointer(bitPattern: address)
    }

    static let shared: CompatGraphAPI? = {
        let path = "/System/Library/PrivateFrameworks/AttributeGraph.framework/AttributeGraph"
        guard let handle = dlopen(path, RTLD_LAZY),
              let current = dlsym(handle, "AGGraphGetCurrentAttribute"),
              let keySlot = decodeKeySlot(current),
              let create = dlsym(handle, "AGCreateWeakAttribute"),
              let get = dlsym(handle, "AGWeakAttributeGetAttribute"),
              let invalidate = dlsym(handle, "AGGraphInvalidateValue") else { return nil }
        return CompatGraphAPI(
            createWeak: unsafeBitCast(create, to: CreateWeak.self),
            getWeak: unsafeBitCast(get, to: GetWeak.self),
            invalidate: unsafeBitCast(invalidate, to: Invalidate.self),
            input: CompatGraphInputAPI(handle: handle),
            updateKeySlot: keySlot)
    }()
}

/// 让“动态界面”（带 @State、@Environment 等属性的 View）重算所需的入口。
///
/// iOS 16 的 DynamicBody 只有在输入值或动态属性变化时才执行 body，单独把节点标记失效会被跳过。
/// 这里在节点与其输入之间插入一个系统自带的“可替换间接节点”：每次替换来源都会把下游的输入标记为已变化，
/// 而读到的值不变，@State 等状态也不受影响。
private struct CompatGraphInputAPI {
    // C 侧返回 {type, body} 两个指针；NSRange 同为两个 64 位整数的 C 结构体，返回方式相同
    typealias GetInfo = @convention(c) (UInt32) -> NSRange
    typealias GetSubgraph = @convention(c) (UInt32) -> UnsafeRawPointer?
    typealias CurrentSubgraph = @convention(c) () -> UnsafeRawPointer?
    typealias SetSubgraph = @convention(c) (UnsafeRawPointer?) -> Void
    typealias CreateIndirect = @convention(c) (UInt32) -> UInt32
    typealias CreateOffset = @convention(c) (UInt32, UInt32) -> UInt32
    typealias SetIndirect = @convention(c) (UInt32, UInt32) -> Void

    let getInfo: GetInfo
    let getSubgraph: GetSubgraph
    let currentSubgraph: CurrentSubgraph
    let setSubgraph: SetSubgraph
    let createIndirect: CreateIndirect
    let createOffset: CreateOffset
    let setIndirect: SetIndirect

    init?(handle: UnsafeMutableRawPointer) {
        guard let info = dlsym(handle, "AGGraphGetAttributeInfo"),
              let subgraph = dlsym(handle, "AGGraphGetAttributeSubgraph"),
              let current = dlsym(handle, "AGSubgraphGetCurrent"),
              let set = dlsym(handle, "AGSubgraphSetCurrent"),
              let indirect = dlsym(handle, "AGGraphCreateIndirectAttribute"),
              let offset = dlsym(handle, "AGGraphCreateOffsetAttribute"),
              let setSource = dlsym(handle, "AGGraphSetIndirectAttribute") else { return nil }
        getInfo = unsafeBitCast(info, to: GetInfo.self)
        getSubgraph = unsafeBitCast(subgraph, to: GetSubgraph.self)
        currentSubgraph = unsafeBitCast(current, to: CurrentSubgraph.self)
        setSubgraph = unsafeBitCast(set, to: SetSubgraph.self)
        createIndirect = unsafeBitCast(indirect, to: CreateIndirect.self)
        createOffset = unsafeBitCast(offset, to: CreateOffset.self)
        setIndirect = unsafeBitCast(setSource, to: SetIndirect.self)
    }

    /// DynamicBody 节点中保存输入编号的位置；不是 DynamicBody 或结构与预期不符时返回 nil。
    ///
    /// iOS 15 的内部结构没有真机核对过，因此不写死偏移：从类型描述符查出名为 container 的字段，
    /// 再取它的偏移。所有读取都经内核校验地址，读不到就放弃，不会崩溃。
    func inputSlot(of attribute: UInt32) -> UnsafeMutablePointer<UInt32>? {
        let info = getInfo(attribute)
        guard info.location != 0, info.length != 0,
              let metadata: UInt = compatSafeRead(UInt(bitPattern: info.location)), metadata != 0 else { return nil }
        let offset: Int
        if let known = CompatInputLayout.offsets[metadata] {
            offset = known
        } else {
            offset = CompatInputLayout.containerOffset(metadata) ?? -1
            CompatInputLayout.offsets[metadata] = offset
        }
        guard offset >= 0, let body = UnsafeMutableRawPointer(bitPattern: info.length) else { return nil }
        return (body + offset).assumingMemoryBound(to: UInt32.self)
    }
}

/// 经内核读取：地址无效时返回 nil 而不是崩溃。
private func compatSafeRead<T>(_ address: UInt) -> T? {
    let buffer = UnsafeMutablePointer<T>.allocate(capacity: 1)
    defer { buffer.deallocate() }
    var count: vm_size_t = 0
    let size = vm_size_t(MemoryLayout<T>.size)
    guard vm_read_overwrite(mach_task_self_, vm_address_t(address), size,
                            vm_address_t(UInt(bitPattern: buffer)), &count) == KERN_SUCCESS,
          count == size else { return nil }
    return buffer.pointee
}

/// 按类型缓存 container 字段的偏移，-1 表示不适用。只在主线程使用。
private enum CompatInputLayout {
    static var offsets: [UInt: Int] = [:]

    /// 相对指针：字段地址加上其中保存的 32 位偏移
    static func relative(_ field: UInt) -> UInt? {
        guard let delta: Int32 = compatSafeRead(field), delta != 0 else { return nil }
        return UInt(bitPattern: Int(bitPattern: field) + Int(delta))
    }

    static func matches(_ address: UInt, _ text: String) -> Bool {
        for (index, byte) in (Array(text.utf8) + [0]).enumerated() {
            guard let value: UInt8 = compatSafeRead(address + UInt(index)), value == byte else { return false }
        }
        return true
    }

    static func containerOffset(_ metadata: UInt) -> Int? {
        guard let kind: UInt = compatSafeRead(metadata), kind == 0x200, // struct 元数据
              let descriptor: UInt = compatSafeRead(metadata + 8), descriptor != 0,
              let name = relative(descriptor + 8), matches(name, "DynamicBody"),
              let fields = relative(descriptor + 16),
              let fieldCount: UInt32 = compatSafeRead(descriptor + 20), fieldCount > 0, fieldCount < 16,
              let vector: UInt32 = compatSafeRead(descriptor + 24), vector > 1, vector < 32,
              let recordSize: UInt16 = compatSafeRead(fields + 10), recordSize == 12,
              let recordCount: UInt32 = compatSafeRead(fields + 12), recordCount == fieldCount else { return nil }
        for index in 0 ..< UInt(fieldCount) {
            guard let field = relative(fields + 16 + index * 12 + 8) else { return nil }
            guard matches(field, "_container") || matches(field, "container") else { continue }
            guard let offset: UInt32 = compatSafeRead(metadata + UInt(vector) * 8 + index * 4),
                  offset < 64, offset % 4 == 0 else { return nil }
            return Int(offset)
        }
        return nil
    }
}

/// 已插入的间接节点，按界面节点的弱引用保存（弱引用带序号，节点编号被复用也不会混淆）。只在主线程使用。
private enum CompatInputSwitch {
    struct Entry {
        let indirect: UInt32
        let source: UInt32
        let alternate: UInt32
    }
    static var entries: [UInt64: Entry] = [:]
    static var cleanupLimit = 512

    static func markInputChanged(_ attribute: UInt32, weak: UInt64, api: CompatGraphAPI) {
        guard let input = api.input, let slot = input.inputSlot(of: attribute) else { return }
        if let entry = entries[weak], slot.pointee == entry.indirect {
            // 先换到别的位置再换回来：值不变，但下游输入被标记为已变化
            input.setIndirect(entry.indirect, entry.alternate)
            input.setIndirect(entry.indirect, entry.source)
            return
        }
        guard let subgraph = input.getSubgraph(attribute) else { return }
        let source = slot.pointee
        guard source != CompatGraphAPI.none, source != 0 else { return }
        let previous = input.currentSubgraph()
        input.setSubgraph(subgraph)
        let alternate = input.createOffset(source, 1)
        let indirect = input.createIndirect(source)
        input.setSubgraph(previous)
        if entries.count >= cleanupLimit {
            entries = entries.filter { api.getWeak($0.key) != CompatGraphAPI.none }
            cleanupLimit = max(512, entries.count * 2)
        }
        entries[weak] = Entry(indirect: indirect, source: source, alternate: alternate)
        // 新接入的输入在下一次更新时视为已变化
        slot.pointee = indirect
    }
}

/// 记录“哪个界面节点读过哪个属性”。节点用弱引用保存，界面销毁后自动失效。
/// withObservationTracking 的一次登记：首个被读属性将要变化时回调一次，随后失效。
final class CompatTrackingRecord: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    private let onChange: @Sendable () -> Void
    init(_ onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }
    func fire() {
        lock.lock()
        let first = !fired
        fired = true
        lock.unlock()
        if first { onChange() }
    }
    /// 当前线程上正在进行的跟踪（可嵌套）
    static var current: [CompatTrackingRecord] {
        get { (Thread.current.threadDictionary["NoctraCompat.tracking"] as? [CompatTrackingRecord]) ?? [] }
        set { Thread.current.threadDictionary["NoctraCompat.tracking"] = newValue }
    }
}

/// Observation.withObservationTracking(_:onChange:)
public func withObservationTracking<T>(_ apply: () -> T, onChange: @autoclosure () -> @Sendable () -> Void) -> T {
    let record = CompatTrackingRecord(onChange())
    CompatTrackingRecord.current.append(record)
    defer { CompatTrackingRecord.current.removeLast() }
    return apply()
}

private final class CompatObservationStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var readers: [AnyKeyPath: Set<UInt64>] = [:]
    /// 布尔属性上一次通知过的界面：重新读取若发生在界面计算之外就登记不上（SenPlayer 解锁 PRO 页的绑定），
    /// 下一次变化时没有任何界面响应，弹出页关不掉。没有新登记时沿用这一组（已销毁的节点会被跳过）。
    private var lastBoolReaders: [AnyKeyPath: Set<UInt64>] = [:]
    private var trackers: [AnyKeyPath: [CompatTrackingRecord]] = [:]

    func recordTracking(_ keyPath: AnyKeyPath) {
        let records = CompatTrackingRecord.current
        guard !records.isEmpty else { return }
        lock.lock()
        trackers[keyPath, default: []].append(contentsOf: records)
        lock.unlock()
    }

    func fireTrackers(_ keyPath: AnyKeyPath) {
        lock.lock()
        let pending = trackers.removeValue(forKey: keyPath)
        lock.unlock()
        pending?.forEach { $0.fire() }
    }

    func recordRead(_ keyPath: AnyKeyPath) {
        recordTracking(keyPath)
        guard let api = CompatGraphAPI.shared else { return }
        let attribute = api.currentAttribute()
        // 不在界面计算过程中读取（普通业务代码）时无需记录
        guard attribute != CompatGraphAPI.none else { return }
        let weak = api.createWeak(attribute)
        lock.lock()
        readers[keyPath, default: []].insert(weak)
        lock.unlock()
    }

    @discardableResult
    func notifyChange(_ keyPath: AnyKeyPath) -> Int {
        lock.lock()
        // 取走即清空：界面重新计算时会再次登记
        var pending = readers.removeValue(forKey: keyPath)
        let isBool = type(of: keyPath).valueType == Bool.self
        var reused = false
        if isBool {
            if let p = pending, !p.isEmpty {
                lastBoolReaders[keyPath] = p
            } else if let last = lastBoolReaders[keyPath], !last.isEmpty {
                pending = last
                reused = true
            }
        }
        lock.unlock()
        if isBool { CompatLog15.write("[iOS15Compat] 观察变化 \(CompatLog15.name(keyPath)) 登记界面=\(pending?.count ?? 0)\(reused ? "（沿用上次）" : "")") }
        guard let pending = pending, !pending.isEmpty else { return 0 }
        // 依赖图更新过程中不允许改动节点，统一放到主线程下一轮执行
        DispatchQueue.main.async {
            guard let api = CompatGraphAPI.shared else { return }
            var hosts = Set<UnsafeRawPointer>()
            for weak in pending {
                let attribute = api.getWeak(weak)
                guard attribute != CompatGraphAPI.none else { continue }
                CompatInputSwitch.markInputChanged(attribute, weak: weak, api: api)
                api.invalidate(attribute)
                if let host = CompatGraphHosts.host(of: attribute) { hosts.insert(host) }
            }
            // 仅让节点失效不会安排下一次界面更新（要等触摸等事件才重画，表现为启动白屏、点一下才出首页）：
            // 找到节点所属的 SwiftUI 宿主视图并请求重新布局。移植自 senplayer16。
            for host in hosts { CompatGraphHosts.requestLayout(host: host) }
            if isBool { CompatLog15.write("[iOS15Compat]   → 失效 \(pending.count) 个界面，刷新宿主 \(hosts.count) 个") }
        }
        return pending.count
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
    ) {
        storage.fireTrackers(keyPath)
    }

    public func didSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        storage.notifyChange(keyPath)
        if Member.self == Bool.self, let value = subject[keyPath: keyPath] as? Bool {
            CompatStuckPresentation.changed(ObjectIdentifier(storage), keyPath, value)
        }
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


// ----------------------------------------------------------------------------
// 界面图 → SwiftUI 宿主视图：节点失效后请宿主重新布局，让 SwiftUI 在本轮就重算（移植自 senplayer16）
// ----------------------------------------------------------------------------
private enum CompatGraphHosts {
    typealias GetGraph = @convention(c) (UInt32) -> UnsafeRawPointer?
    typealias GetContext = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
    private struct WeakView { weak var view: UIView? }

    private static let entry: (GetGraph, GetContext)? = {
        guard let ag = dlopen("/System/Library/PrivateFrameworks/AttributeGraph.framework/AttributeGraph", RTLD_LAZY),
              let graph = dlsym(ag, "AGGraphGetAttributeGraph"),
              let context = dlsym(ag, "AGGraphGetContext") else { return nil }
        return (unsafeBitCast(graph, to: GetGraph.self), unsafeBitCast(context, to: GetContext.self))
    }()
    private static var views: [UnsafeRawPointer: WeakView] = [:]
    private static var missed: [UnsafeRawPointer: TimeInterval] = [:]

    static func host(of attribute: UInt32) -> UnsafeRawPointer? {
        guard let (getGraph, getContext) = entry, let graph = getGraph(attribute) else { return nil }
        return getContext(graph)
    }

    static func requestLayout(host: UnsafeRawPointer) {
        if let known = views[host]?.view {
            known.setNeedsLayout()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = missed[host], now - last < 0.5 { return }
        guard let view = findView(holding: host) else {
            if missed.count > 256 { missed.removeAll() }
            missed[host] = now
            return
        }
        missed[host] = nil
        views = views.filter { $0.value.view != nil }
        views[host] = WeakView(view: view)
        view.setNeedsLayout()
    }

    private static func findView(holding host: UnsafeRawPointer) -> UIView? {
        var queue: [UIView] = UIApplication.shared.connectedScenes.flatMap { ($0 as? UIWindowScene)?.windows ?? [] }
        var next = 0
        while next < queue.count {
            let view = queue[next]
            next += 1
            if isHostingView(type(of: view)) {
                let base = UnsafeRawPointer(Unmanaged.passUnretained(view).toOpaque())
                let words = min(malloc_size(base), 4096) / 8
                for i in 1..<max(words, 2) where base.load(fromByteOffset: i * 8, as: UInt.self) == UInt(bitPattern: host) {
                    return view
                }
            }
            queue.append(contentsOf: view.subviews)
        }
        return nil
    }

    private static var hostingClasses: [ObjectIdentifier: Bool] = [:]
    private static func isHostingView(_ type: UIView.Type) -> Bool {
        if let known = hostingClasses[ObjectIdentifier(type)] { return known }
        var current: AnyClass? = type
        var result = false
        while let c = current, !result {
            result = String(cString: class_getName(c)).contains("_UIHostingView")
            current = class_getSuperclass(c)
        }
        hostingClasses[ObjectIdentifier(type)] = result
        return result
    }
}


// ----------------------------------------------------------------------------
// 弹出页开关的保险（SenPlayer 解锁 PRO 页关不掉）：
// F9 日志显示设置对象的 showPurchaseView 变 true / false 时“登记界面=0”，没有界面跟着重算；
// 页面靠别的途径弹出，但改回 false 后没有任何东西去关它（X 调 presentationMode.dismiss() 只写回开关）。
// 这里只在“无界面读取的布尔属性”上生效：变 true 后 0.8 秒内新弹出的页面记为它的页面；
// 之后它变回 false 且仍无界面响应、0.5 秒后该页面还在，就由 UIKit 关闭这个页面。
// ----------------------------------------------------------------------------
enum CompatStuckPresentation {
    private struct Key: Hashable { let object: ObjectIdentifier; let keyPath: AnyKeyPath }
    private final class WeakVC { weak var vc: UIViewController?; init(_ v: UIViewController) { vc = v } }
    private static var owners: [Key: WeakVC] = [:]

    /// 每个开关的翻转次数：频繁翻转的（加载中、刮削中之类）不是弹出页开关，一律不管
    private static var toggles: [Key: Int] = [:]
    /// 最近变为 true 的无界面开关与时间，用来判断新弹出的页面归谁
    private static var recentTrue: [(key: Key, time: CFTimeInterval)] = []
    private static let maxToggles = 6

    static func changed(_ object: ObjectIdentifier, _ keyPath: AnyKeyPath, _ value: Bool) {
        let key = Key(object: object, keyPath: keyPath)
        // 主线程上当场记下“变化前最上层的弹出页”：应用可能在同一轮里就弹出页面
        let beforeKnown = value && Thread.isMainThread
        let before: UIViewController? = beforeKnown ? topPresented() : nil
        DispatchQueue.main.async {
            let n = (toggles[key] ?? 0) + 1
            toggles[key] = n
            if n > maxToggles { owners[key] = nil; return }
            if value {
                let now = CACurrentMediaTime()
                recentTrue.removeAll { now - $0.time > 1.5 }
                recentTrue.append((key, now))
                let before = beforeKnown ? before : topPresented()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    guard let top = topPresented(), top !== before else {
                        if (toggles[key] ?? 0) <= 2 { CompatLog15.write("[iOS15Compat] 弹出页登记: \(CompatLog15.name(keyPath)) 变 true 后没有新页面") }
                        return
                    }
                    // 同一时间窗口内只有这一个开关变为 true，才把新页面记在它名下
                    let t = CACurrentMediaTime()
                    let others = recentTrue.filter { t - $0.time < 1.5 && $0.key != key }
                    guard others.isEmpty, (toggles[key] ?? 0) <= maxToggles else {
                        CompatLog15.write("[iOS15Compat] 弹出页归属不明确，跳过: \(CompatLog15.name(keyPath)) 同时变化=\(others.count)")
                        return
                    }
                    owners[key] = WeakVC(top)
                    CompatLog15.write("[iOS15Compat] 弹出页登记: \(CompatLog15.name(keyPath)) → \(type(of: top))")
                }
            } else if let vc = owners.removeValue(forKey: key)?.vc {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard let presenter = vc.presentingViewController, !vc.isBeingDismissed, vc.view.window != nil else {
                        CompatLog15.write("[iOS15Compat] 弹出页开关已关，页面已自行关闭: \(CompatLog15.name(keyPath))")
                        return
                    }
                    CompatLog15.write("[iOS15Compat] 弹出页开关已关但页面仍在，改由 UIKit 关闭: \(type(of: vc))")
                    presenter.dismiss(animated: true)
                }
            }
        }
    }

    private static func topPresented() -> UIViewController? {
        var top: UIViewController?
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for window in ws.windows where window.isKeyWindow {
                var vc = window.rootViewController?.presentedViewController
                while let next = vc?.presentedViewController, !next.isBeingDismissed { vc = next }
                top = vc
            }
        }
        return top
    }
}
