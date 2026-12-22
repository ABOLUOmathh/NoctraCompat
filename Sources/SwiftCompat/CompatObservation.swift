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

/// 诊断日志（临时）：写到应用 Documents/iOS16Compat.log，每次启动最多 3000 行。
enum CompatObservationDiag {
    private static let lock = NSLock()
    private static var lines = 0
    private static var handle: FileHandle? = {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = dir.appendingPathComponent("iOS16Compat.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let h = try? FileHandle(forWritingTo: url)
        h?.seekToEndOfFile()
        return h
    }()

    static func log(_ text: @autoclosure () -> String) {
        lock.lock(); defer { lock.unlock() }
        guard lines < 3000, let h = handle else { return }
        lines += 1
        let line = "[obs] \(Date().timeIntervalSince1970) \(Thread.isMainThread ? "M" : "B") \(text())\n"
        h.write(line.data(using: .utf8)!)
    }
}

/// SwiftUI 依赖图（AttributeGraph）的少量入口。全部按名查找，任何一个缺失就整体停用，退回到不通知的旧行为。
private struct CompatGraphAPI {
    typealias GetCurrent = @convention(c) () -> UInt32
    typealias CreateWeak = @convention(c) (UInt32) -> UInt64
    typealias GetWeak = @convention(c) (UInt64) -> UInt32
    typealias Invalidate = @convention(c) (UInt32) -> Void
    typealias ClearUpdate = @convention(c) () -> UnsafeRawPointer?
    typealias SetUpdate = @convention(c) (UnsafeRawPointer?) -> Void

    /// AGAttributeNil
    static let none: UInt32 = 2

    let getCurrent: GetCurrent
    let createWeak: CreateWeak
    let getWeak: GetWeak
    let invalidate: Invalidate
    let input: CompatGraphInputAPI?
    let clearUpdate: ClearUpdate?
    let setUpdate: SetUpdate?

    /// 正在计算的界面节点。SwiftUI 计算 body 时会把当前更新标记为“暂不更新”（指针最低位置 1），
    /// 此时 AGGraphGetCurrentAttribute 返回空；这里临时去掉标记读取，再原样恢复。
    func currentAttribute() -> UInt32 {
        let direct = getCurrent()
        guard direct == CompatGraphAPI.none, let clear = clearUpdate, let set = setUpdate else { return direct }
        guard let saved = clear() else { return direct }
        let bits = UInt(bitPattern: saved)
        guard bits & 1 == 1 else {
            set(saved)
            return direct
        }
        set(UnsafeRawPointer(bitPattern: bits & ~UInt(1)))
        let attribute = getCurrent()
        set(saved)
        return attribute
    }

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
            invalidate: unsafeBitCast(invalidate, to: Invalidate.self),
            input: CompatGraphInputAPI(handle: handle),
            clearUpdate: dlsym(handle, "AGGraphClearUpdate").map { unsafeBitCast($0, to: ClearUpdate.self) },
            setUpdate: dlsym(handle, "AGGraphSetUpdate").map { unsafeBitCast($0, to: SetUpdate.self) })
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
    func inputSlot(of attribute: UInt32) -> UnsafeMutablePointer<UInt32>? {
        let info = getInfo(attribute)
        guard let type = UnsafeRawPointer(bitPattern: info.location),
              let body = UnsafeMutableRawPointer(bitPattern: info.length),
              let metadata = type.load(as: UnsafeRawPointer?.self),
              metadata.load(as: UInt.self) == 0x200, // struct 元数据
              let descriptor = metadata.load(fromByteOffset: 8, as: UnsafeRawPointer?.self)
        else { return nil }
        let nameField = descriptor + 8
        let name = nameField + Int(nameField.load(as: Int32.self))
        let typeName = String(cString: name.assumingMemoryBound(to: CChar.self))
        guard typeName == "DynamicBody" else {
            CompatObservationDiag.log("slot attr=\(attribute) type=\(typeName) 非 DynamicBody")
            return nil
        }
        // 字段依次为 accessor(0x30) container(0x34) phase(0x38) links(0x3c) resetSeed(0x40)
        let offset = Int(metadata.load(fromByteOffset: 0x34, as: UInt32.self))
        guard offset < 64, offset % 4 == 0 else {
            CompatObservationDiag.log("slot attr=\(attribute) offset=\(offset) 异常")
            return nil
        }
        return (body + offset).assumingMemoryBound(to: UInt32.self)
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
        guard let input = api.input else { CompatObservationDiag.log("input 接口缺失"); return }
        guard let slot = input.inputSlot(of: attribute) else { return }
        if let entry = entries[weak], slot.pointee == entry.indirect {
            CompatObservationDiag.log("toggle attr=\(attribute) ind=\(entry.indirect)")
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
        CompatObservationDiag.log("insert attr=\(attribute) src=\(source) ind=\(indirect) alt=\(alternate)")
        // 新接入的输入在下一次更新时视为已变化
        slot.pointee = indirect
    }
}

/// 记录“哪个界面节点读过哪个属性”。节点用弱引用保存，界面销毁后自动失效。
private final class CompatObservationStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var readers: [AnyKeyPath: Set<UInt64>] = [:]

    func recordRead(_ keyPath: AnyKeyPath, _ label: @autoclosure () -> String) {
        guard let api = CompatGraphAPI.shared else { CompatObservationDiag.log("AttributeGraph 接口缺失"); return }
        let attribute = api.currentAttribute()
        // 不在界面计算过程中读取（普通业务代码）时无需记录
        guard attribute != CompatGraphAPI.none else {
            CompatObservationDiag.log("read-outside \(label())")
            return
        }
        CompatObservationDiag.log("read attr=\(attribute) \(label())")
        let weak = api.createWeak(attribute)
        lock.lock()
        readers[keyPath, default: []].insert(weak)
        lock.unlock()
    }

    func notifyChange(_ keyPath: AnyKeyPath, _ label: @autoclosure () -> String) {
        lock.lock()
        // 取走即清空：界面重新计算时会再次登记
        let pending = readers.removeValue(forKey: keyPath)
        lock.unlock()
        CompatObservationDiag.log("change readers=\(pending?.count ?? 0) \(label())")
        guard let pending = pending, !pending.isEmpty else { return }
        // 依赖图更新过程中不允许改动节点，统一放到主线程下一轮执行
        DispatchQueue.main.async {
            guard let api = CompatGraphAPI.shared else { return }
            for weak in pending {
                let attribute = api.getWeak(weak)
                guard attribute != CompatGraphAPI.none else {
                    CompatObservationDiag.log("reader 已失效")
                    continue
                }
                CompatInputSwitch.markInputChanged(attribute, weak: weak, api: api)
                api.invalidate(attribute)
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
        storage.recordRead(keyPath, "\(Subject.self) \(keyPath)")
    }

    public func willSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {}

    public func didSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        storage.notifyChange(keyPath, "\(Subject.self) \(keyPath)")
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
