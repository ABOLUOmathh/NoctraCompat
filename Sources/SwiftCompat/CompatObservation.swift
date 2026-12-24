import Foundation
import UIKit

// ============================================================================
// libswiftObservation.dylib 兼容实现（iOS 17+ -> iOS 16.0+）
// 覆盖全部 8 个符号：
//   - Observation.Observable (Mp)
//   - Observation.ObservationRegistrar (Mn, Ma, init, access, willSet, didSet, withMutation)
// ============================================================================

// 观察变更：更新中自我写入不通知自己，并对同一属性的高频通知节流（见 CompatChangeStorm）
public protocol CompatObservable {}

// 仅测试版（标识以 local. 开头）记录读取与变更，用于排查界面不刷新
@_silgen_name("ios16compat_note") private func compatNote(_ text: UnsafePointer<CChar>)
private enum CompatObservationTrace {
    static let enabled = CFBundleGetIdentifier(CFBundleGetMainBundle()).map { ($0 as String).hasPrefix("local.") } ?? false
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [String: Int] = [:]

    static func log(_ text: @autoclosure () -> String) {
        guard enabled else { return }
        let line = text()
        lock.lock()
        let n = (seen[line] ?? 0) + 1
        seen[line] = n
        let total = seen.count
        lock.unlock()
        if n == 1 && total < 900 { compatNote("obs " + line) }
    }

    nonisolated(unsafe) private static var ordered = 0
    /// 根界面相关模型：按发生顺序完整记录
    static func sequence(_ subject: Any.Type, _ text: @autoclosure () -> String) {
        guard enabled else { return }
        let name = String(describing: subject)
        guard name == "RootViewModel" || name == "LoggedInViewModel" || name == "ChatGPTAppReadiness" || name == "root" else { return }
        lock.lock()
        ordered += 1
        let n = ordered
        lock.unlock()
        if n < 400 { compatNote("seq \(n) \(name) " + text()) }
    }
    static func long(_ text: @autoclosure () -> String) {
        guard enabled else { return }
        var rest = Substring(text())
        while !rest.isEmpty { compatNote("typ " + rest.prefix(380)); rest = rest.dropFirst(380) }
    }
}
private enum root {
    typealias ValueState = @convention(c) (UInt32) -> UInt8
    typealias Valid = @convention(c) (UnsafeRawPointer?) -> Bool
    static func probe(_ weak: UInt64, _ api: CompatGraphAPI, _ when: String) {
        let ag = dlopen("/System/Library/PrivateFrameworks/AttributeGraph.framework/AttributeGraph", RTLD_LAZY)
        let attribute = api.getWeak(weak)
        guard attribute != CompatGraphAPI.none, let input = api.input else {
            CompatObservationTrace.sequence(root.self, "probe \(when) gone"); return
        }
        var text = "probe \(when) #\(attribute)"
        if let f = dlsym(ag, "AGGraphGetValueState") {
            let state = unsafeBitCast(f, to: ValueState.self)
            text += " state=\(state(attribute))"
            if let slot = input.inputSlot(of: attribute) { text += " input#\(slot.pointee)=\(state(slot.pointee))" }
        }
        if let f = dlsym(ag, "AGSubgraphIsValid") {
            text += " subgraphValid=\(unsafeBitCast(f, to: Valid.self)(input.getSubgraph(attribute)))"
        }
        CompatObservationTrace.sequence(root.self, text)
    }
    static func follow(_ weak: UInt64, _ api: CompatGraphAPI) {
        guard CompatObservationTrace.enabled else { return }
        probe(weak, api, "now")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { probe(weak, api, "1s") }
    }
}

struct CompatStormKey: Hashable {
    let object: ObjectIdentifier
    let keyPath: AnyKeyPath
}

/// 刷新风暴检测：同一属性 1 秒内变更通知超过 60 次时记录一次（模型类型 + 属性路径），用于定位界面死循环
private enum CompatChangeStorm {
    private static let lock = NSLock()
    /// SenPlayer：按“对象 + 属性”分别计数（列表里许多行各自更新同一属性不算风暴）
    nonisolated(unsafe) private static var window: [AnyHashable: (start: TimeInterval, n: Int, lastPass: TimeInterval)] = [:]
    nonisolated(unsafe) private static var trailing = Set<AnyHashable>()

    /// 被限流的变更：0.26 秒后补发一次，保证界面最终显示最新值（同一对象同一属性只排一个）
    static func scheduleTrailing(_ key: AnyHashable, _ action: @escaping () -> Void) {
        lock.lock()
        let first = trailing.insert(key).inserted
        lock.unlock()
        guard first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            lock.lock()
            trailing.remove(key)
            window[key]?.lastPass = ProcessInfo.processInfo.systemUptime
            lock.unlock()
            action()
        }
    }
    nonisolated(unsafe) private static var reported = Set<AnyKeyPath>()
    nonisolated(unsafe) private static var tally: [AnyKeyPath: Int] = [:]
    nonisolated(unsafe) private static var tallyStart: TimeInterval = 0

    /// 返回 true 表示这次通知应当放行；风暴期间每 250 毫秒最多放行一次
    static func count(_ key: AnyHashable, _ keyPath: AnyKeyPath, _ subject: @autoclosure () -> String) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        // 诊断：每 3 秒汇总一次各属性的变更次数（总数较多时才记录）
        tally[keyPath, default: 0] += 1
        if now - tallyStart > 3 {
            let total = tally.values.reduce(0, +)
            if total > 90 {
                let top = tally.sorted { $0.value > $1.value }.prefix(8).map { "\($0.value) \(String(describing: $0.key).replacingOccurrences(of: "Swift.ReferenceWritableKeyPath", with: "KP"))" }
                compatNote("obs-rate \(total)/3s " + top.joined(separator: " | "))
            }
            tally.removeAll(keepingCapacity: true)
            tallyStart = now
        }
        var w = window[key] ?? (now, 0, 0)
        if now - w.start > 1 { w = (now, 0, w.lastPass) }
        w.n += 1
        var pass = true
        if w.n > 60 {
            pass = now - w.lastPass >= 0.25
        }
        if pass { w.lastPass = now }
        window[key] = w
        if window.count > 4096 { window = window.filter { now - $0.value.start < 2 } }
        let fire = w.n == 60 && !reported.contains(keyPath)
        if fire { reported.insert(keyPath); if window.count > 2048 { window.removeAll() } }
        lock.unlock()
        if fire {
            compatNote("obs-storm \(subject()) \(keyPath)")
            // 记录写入方调用栈（只含模块名与偏移），用于定位反复写入的界面代码
            for line in Thread.callStackSymbols.prefix(28) {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true).dropFirst()
                compatNote("obs-storm-stack " + parts.prefix(6).joined(separator: " "))
            }
        }
        return pass
    }
}

/// 比较写入前后值时读取属性：此期间的读取不登记为界面依赖
/// （只比较类对象上的属性；值类型主体或超过 256 字节的属性仍按原逻辑通知）
private enum CompatQuietRead {
    private static let key: pthread_key_t = {
        var k = pthread_key_t()
        pthread_key_create(&k, nil)
        return k
    }()
    static var active: Bool { pthread_getspecific(key) != nil }

    /// 只读取对象（类）上的属性；值类型的主体不做比较（返回 nil 表示按原逻辑直接通知）
    static func read<Subject, Member>(_ subject: Subject, _ keyPath: KeyPath<Subject, Member>) -> Member? {
        guard type(of: subject as Any) is AnyClass, MemoryLayout<Member>.size <= 256 else { return nil }
        let was = pthread_getspecific(key)
        pthread_setspecific(key, UnsafeRawPointer(bitPattern: 1))
        defer { pthread_setspecific(key, was) }
        return subject[keyPath: keyPath]
    }

    static func same<Member>(_ a: Member, _ b: Member?) -> Bool {
        guard let b = b else { return false }
        if let ea = a as? any Equatable { return equal(ea, b) }
        var x = a, y = b
        return withUnsafeBytes(of: &x) { px in withUnsafeBytes(of: &y) { py in px.elementsEqual(py) } }
    }
    private static func equal<E: Equatable>(_ a: E, _ b: Any) -> Bool {
        guard let b = b as? E else { return false }
        return a == b
    }
}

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

/// 仅测试版崩溃时使用：记录当前线程正在计算的界面节点，由内到外
@_cdecl("ios16compat_dump_updates")
public func _compatDumpUpdates() {
    guard CompatObservationTrace.enabled, let api = CompatGraphAPI.shared, let input = api.input else { return }
    let key = api.updateKeySlot.load(as: UInt.self)
    guard key != 0, key < 768, let value = pthread_getspecific(pthread_key_t(key)) else { return }
    var update = UnsafeRawPointer(bitPattern: UInt(bitPattern: value) & ~UInt(1))
    var depth = 0
    var innermost = CompatGraphAPI.none
    while let u = update, depth < 60 {
        let frames = u.load(fromByteOffset: 0x60, as: UInt.self)
        let count = Int(u.load(fromByteOffset: 0x68, as: UInt.self))
        if count > 0, count < 512, let base = UnsafeRawPointer(bitPattern: frames) {
            for i in stride(from: count - 1, through: 0, by: -1) {
                let attribute = base.load(fromByteOffset: i * 8, as: UInt32.self)
                compatNote("upd \(depth) #\(attribute) " + String(input.kind(of: attribute, limit: 330)))
                if depth == 0 { innermost = attribute }
                depth += 1
            }
        }
        // 外层计算：在结构开头找指向更高栈地址、且属于同一张图的记录
        let graph = u.load(as: UInt.self)
        var outer: UnsafeRawPointer?
        for offset in stride(from: 8, to: 0x60, by: 8) {
            let word = u.load(fromByteOffset: offset, as: UInt.self) & ~UInt(1)
            if word > UInt(bitPattern: u), word < UInt(bitPattern: u) + 0x100000, word & 7 == 0,
               let candidate = UnsafeRawPointer(bitPattern: word), candidate.load(as: UInt.self) == graph {
                outer = candidate
                break
            }
        }
        update = outer
    }
    // 最内层节点的各个来源，逐级向上
    typealias GetValue = @convention(c) (UInt32, UInt32, UnsafeRawPointer?) -> NSRange
    typealias GetState = @convention(c) (UInt32) -> UInt8
    typealias GetSource = @convention(c) (UInt32) -> UInt32
    let ag = dlopen("/System/Library/PrivateFrameworks/AttributeGraph.framework/AttributeGraph", RTLD_LAZY)
    guard let getValue = dlsym(ag, "AGGraphGetValue").map({ unsafeBitCast($0, to: GetValue.self) }),
          let getState = dlsym(ag, "AGGraphGetValueState").map({ unsafeBitCast($0, to: GetState.self) }),
          let getSource = dlsym(ag, "AGGraphGetIndirectAttribute").map({ unsafeBitCast($0, to: GetSource.self) }) else { return }
    var pending: [(UInt32, Int)] = [(innermost, 0)]
    var visited: Set<UInt32> = []
    while !pending.isEmpty, visited.count < 24 {
        var (attribute, level) = pending.removeFirst()
        guard visited.insert(attribute).inserted else { continue }
        var hops = 0
        while attribute & 3 == 1, hops < 8 {
            let source = getSource(attribute)
            compatNote("src \(level) indirect #\(attribute) -> #\(source)")
            attribute = source
            hops += 1
        }
        guard attribute & 3 == 0, attribute > 64 else { continue }
        let info = input.getInfo(attribute)
        guard let type = UnsafeRawPointer(bitPattern: info.location) else { continue }
        let state = getState(attribute)
        compatNote("src \(level) #\(attribute) state=\(state) " + String(input.kind(of: attribute, limit: 170)) + " => " + String(input.value(of: attribute).prefix(170)))
        if level > 0, state & 7 == 0 {
            let value = getValue(attribute, 0, type.load(fromByteOffset: 8, as: UnsafeRawPointer?.self))
            if let p = UnsafeRawPointer(bitPattern: value.location) {
                compatNote("src   value " + (0..<6).map { String(p.load(fromByteOffset: $0 * 8, as: UInt.self), radix: 16) }.joined(separator: " "))
            }
        }
        guard level < 4, let body = UnsafeRawPointer(bitPattern: info.length) else { continue }
        let words = (0..<4).map { body.load(fromByteOffset: $0 * 4, as: UInt32.self) }
        compatNote("src   body " + words.map { String($0) }.joined(separator: " "))
        for raw in words where raw > 64 && raw & 3 < 2 && raw < innermost + 0x20000 { pending.append((raw, level + 1)) }
    }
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

    /// 节点输出值的完整类型（仅用于记录）
    func value(of attribute: UInt32) -> String {
        guard let type = UnsafeRawPointer(bitPattern: getInfo(attribute).location),
              let metadata = type.load(fromByteOffset: 8, as: UnsafeRawPointer?.self) else { return "?" }
        return String(describing: unsafeBitCast(metadata, to: Any.Type.self))
    }

    /// 节点的类型名（仅用于记录）
    func kind(of attribute: UInt32, limit: Int = 110) -> String {
        guard let type = UnsafeRawPointer(bitPattern: getInfo(attribute).location),
              let metadata = type.load(as: UnsafeRawPointer?.self) else { return "?" }
        return String(String(describing: unsafeBitCast(metadata, to: Any.Type.self)).prefix(limit))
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
        guard strcmp(name.assumingMemoryBound(to: CChar.self), "DynamicBody") == 0 else { return nil }
        // 字段依次为 accessor(0x30) container(0x34) phase(0x38) links(0x3c) resetSeed(0x40)
        let offset = Int(metadata.load(fromByteOffset: 0x34, as: UInt32.self))
        guard offset < 64, offset % 4 == 0 else { return nil }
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
        guard let input = api.input, let slot = input.inputSlot(of: attribute) else {
            CompatObservationTrace.log("direct \(api.input?.kind(of: attribute) ?? "no-input-api")")
            return
        }
        CompatObservationTrace.log("switch \(input.kind(of: attribute))")
        CompatObservationTrace.sequence(root.self, "switch #\(attribute) again=\(entries[weak] != nil) slot=\(slot.pointee) \(input.kind(of: attribute).prefix(70))")
        if entries[weak] == nil { CompatObservationTrace.long("#\(attribute) " + input.value(of: attribute)) }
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

/// 节点标脏后系统不一定会安排宿主视图刷新，这里由节点找到所属界面图的宿主视图并请求布局。只在主线程使用。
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

    static func host(of attribute: UInt32) -> UnsafeRawPointer? {
        guard let (getGraph, getContext) = entry, let graph = getGraph(attribute) else { return nil }
        return getContext(graph)
    }

    static func requestLayout(host: UnsafeRawPointer) {
        if let known = views[host]?.view {
            known.setNeedsLayout()
            return
        }
        // 找不到的图（宿主视图尚未进入窗口，或属于应用主体）短时间内不重复查找；视图进入窗口时自然会布局
        let now = ProcessInfo.processInfo.systemUptime
        if let last = missed[host], now - last < 0.5 { return }
        guard let view = findView(holding: host) else {
            if missed.count > 256 { missed.removeAll() }
            missed[host] = now
            return
        }
        CompatObservationTrace.log("host found \(String(describing: type(of: view)).prefix(60))")
        missed[host] = nil
        views = views.filter { $0.value.view != nil }
        views[host] = WeakView(view: view)
        view.setNeedsLayout()
    }

    private static var missed: [UnsafeRawPointer: TimeInterval] = [:]

    /// 在各窗口的 SwiftUI 宿主视图中，找出对象内部持有指定界面图指针的那一个
    private static func findView(holding host: UnsafeRawPointer) -> UIView? {
        var queue: [UIView] = UIApplication.shared.connectedScenes.flatMap { ($0 as? UIWindowScene)?.windows ?? [] }
        var next = 0
        while next < queue.count {
            let view = queue[next]
            next += 1
            if isHostingView(type(of: view)) {
                let base = UnsafeRawPointer(Unmanaged.passUnretained(view).toOpaque())
                let words = min(malloc_size(base), 4096) / 8
                for i in 1..<max(words, 1) where base.load(fromByteOffset: i * 8, as: UInt.self) == UInt(bitPattern: host) {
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

/// 诊断：界面计算中读取可观察属性过于频繁（>600 次/2 秒）时，记录读取最多的视图类型与属性（最多 12 次）
private enum CompatReadRate {
    nonisolated(unsafe) private static var start: TimeInterval = 0
    nonisolated(unsafe) private static var total = 0
    nonisolated(unsafe) private static var kinds: [String: Int] = [:]
    nonisolated(unsafe) private static var paths: [AnyKeyPath: Int] = [:]
    nonisolated(unsafe) private static var logged = 0

    static func read(_ keyPath: AnyKeyPath, _ attribute: UInt32, _ api: CompatGraphAPI) {
        guard Thread.isMainThread, logged < 12 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - start > 2 {
            if total > 600 {
                logged += 1
                let k = kinds.sorted { $0.value > $1.value }.prefix(5).map { "\($0.value)×\($0.key)" }.joined(separator: " | ")
                let p = paths.sorted { $0.value > $1.value }.prefix(5).map { "\($0.value)×\(String(describing: $0.key).replacingOccurrences(of: "Swift.ReferenceWritableKeyPath", with: "KP"))" }.joined(separator: " | ")
                compatNote("obs-read \(total)/2s 视图: \(k)")
                for (kind, n) in kinds.sorted(by: { $0.value > $1.value }).prefix(4) {
                    var rest = Substring(kind)
                    compatNote("obs-read-kind \(n)")
                    while !rest.isEmpty { compatNote("  " + rest.prefix(300)); rest = rest.dropFirst(300) }
                }
                compatNote("obs-read 属性: \(p)")
            }
            start = now; total = 0; kinds.removeAll(); paths.removeAll()
        }
        total += 1
        paths[keyPath, default: 0] += 1
        if total % 25 == 0, let input = api.input { kinds[input.kind(of: attribute, limit: 1200), default: 0] += 1 }
    }
}

/// 合并同一轮主线程循环内的界面失效：节点去重，每个宿主视图只请求一次布局
private enum CompatInvalidationBatch {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var pending = Set<UInt64>()
    nonisolated(unsafe) private static var scheduled = false
    nonisolated(unsafe) private static var noted = Set<AnyKeyPath>()

    nonisolated(unsafe) private static var sources: [UInt64: AnyKeyPath] = [:]
    nonisolated(unsafe) private static var tallyStart: TimeInterval = 0
    nonisolated(unsafe) private static var tally: [String: Int] = [:]
    nonisolated(unsafe) private static var tallyTotal = 0
    nonisolated(unsafe) private static var tallyLogged = 0

    static func add(_ weaks: Set<UInt64>, _ keyPath: AnyKeyPath) {
        lock.lock()
        pending.formUnion(weaks)
        if tallyLogged < 12 { for w in weaks { sources[w] = keyPath } }
        let schedule = !scheduled
        scheduled = true
        lock.unlock()
        if schedule { DispatchQueue.main.async { flush() } }
    }

    static func noteLarge(_ keyPath: AnyKeyPath, _ count: Int) {
        lock.lock()
        let first = noted.insert(keyPath).inserted
        lock.unlock()
        if first { compatNote("obs-wide \(count) 个界面节点读取 \(keyPath)") }
    }

    private static func flush() {
        lock.lock()
        let batch = pending
        let from = sources
        pending.removeAll(keepingCapacity: true)
        sources.removeAll(keepingCapacity: true)
        scheduled = false
        lock.unlock()
        guard let api = CompatGraphAPI.shared else { return }
        var hosts = Set<UnsafeRawPointer>()
        // 诊断：每 2 秒汇总“哪个属性的变化 → 让哪种视图失效”（失效超过 200 次时记录，最多 12 次）
        let now = ProcessInfo.processInfo.systemUptime
        if now - tallyStart > 2 {
            if tallyTotal > 200, tallyLogged < 12 {
                tallyLogged += 1
                let top = tally.sorted { $0.value > $1.value }.prefix(6).map { "\($0.value)×\($0.key)" }.joined(separator: " || ")
                compatNote("obs-inval \(tallyTotal)/2s " + top)
            }
            tallyStart = now; tallyTotal = 0; tally.removeAll()
        }
        for weak in batch {
            let attribute = api.getWeak(weak)
            guard attribute != CompatGraphAPI.none else { continue }
            if tallyLogged < 12, let input = api.input {
                tallyTotal += 1
                let kp = from[weak].map { String(describing: $0).replacingOccurrences(of: "Swift.ReferenceWritableKeyPath", with: "KP").prefix(110) } ?? "?"
                tally["\(input.kind(of: attribute, limit: 90)) <- \(kp)", default: 0] += 1
            }
            CompatInputSwitch.markInputChanged(attribute, weak: weak, api: api)
            api.invalidate(attribute)
            if let host = CompatGraphHosts.host(of: attribute) { hosts.insert(host) }
            if CompatObservationTrace.enabled, api.input?.kind(of: attribute).contains("RootView>") == true { root.follow(weak, api) }
        }
        for host in hosts { CompatGraphHosts.requestLayout(host: host) }
    }
}

/// 记录“哪个界面节点读过哪个属性”。节点用弱引用保存，界面销毁后自动失效。
private final class CompatObservationStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var readers: [AnyKeyPath: Set<UInt64>] = [:]
    private var trackings: [AnyKeyPath: [CompatTracking]] = [:]

    func addTracking(_ keyPath: AnyKeyPath, _ tracking: CompatTracking) {
        lock.lock()
        var list = trackings[keyPath] ?? []
        if list.count >= 32 { list.removeAll { !$0.isLive } }
        if list.last !== tracking { list.append(tracking) }
        trackings[keyPath] = list
        lock.unlock()
    }

    func willChange(_ keyPath: AnyKeyPath) {
        lock.lock()
        let pending = trackings.removeValue(forKey: keyPath)
        lock.unlock()
        pending?.forEach { $0.trigger() }
    }

    func recordRead(_ keyPath: AnyKeyPath) -> String {
        guard let api = CompatGraphAPI.shared else { return "no-api" }
        let attribute = api.currentAttribute()
        // 不在界面计算过程中读取（普通业务代码）时无需记录
        guard attribute != CompatGraphAPI.none else { return CompatAccessList.current == nil ? "outside" : "tracking" }
        CompatReadRate.read(keyPath, attribute, api)
        let weak = api.createWeak(attribute)
        lock.lock()
        readers[keyPath, default: []].insert(weak)
        lock.unlock()
        return CompatObservationTrace.enabled ? "node " + (api.input?.kind(of: attribute) ?? "") : "node"
    }

    @discardableResult
    func notifyChange(_ keyPath: AnyKeyPath) -> Int {
        lock.lock()
        // 取走即清空：界面重新计算时会再次登记
        var pending = readers.removeValue(forKey: keyPath)
        lock.unlock()
        // 界面更新过程中由节点自己写入：不再通知它自己（原生 SwiftUI 同样不会因自我写入重算），避免无限刷新
        if var set = pending, let api = CompatGraphAPI.shared {
            let current = api.currentAttribute()
            if current != CompatGraphAPI.none {
                let mine = set.filter { api.getWeak($0) == current }
                if !mine.isEmpty {
                    set.subtract(mine)
                    lock.lock()
                    readers[keyPath, default: []].formUnion(mine)
                    lock.unlock()
                    pending = set
                }
            }
        }
        guard let pending = pending, !pending.isEmpty else { return 0 }
        if pending.count > 500 { CompatInvalidationBatch.noteLarge(keyPath, pending.count) }
        // 依赖图更新过程中不允许改动节点，统一放到主线程下一轮执行；同一轮内的所有通知合并去重
        CompatInvalidationBatch.add(pending, keyPath)
        return pending.count
    }
}

/// 一次 withObservationTracking 的登记：首个被读属性变化前触发一次回调，随后全部失效。
private final class CompatTracking: @unchecked Sendable {
    private let lock = NSLock()
    private var fire: (@Sendable () -> Void)?
    init(_ fire: @escaping @Sendable () -> Void) { self.fire = fire }
    func trigger() {
        lock.lock()
        let f = fire
        fire = nil
        lock.unlock()
        f?()
    }
    var isLive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fire != nil
    }
}

/// 当前线程正在收集的读取记录
private final class CompatAccessList {
    var reads: [(CompatObservationStorage, AnyKeyPath)] = []

    private static let key: pthread_key_t = {
        var k = pthread_key_t()
        pthread_key_create(&k, nil)
        return k
    }()

    static var current: CompatAccessList? {
        get { pthread_getspecific(key).map { Unmanaged<CompatAccessList>.fromOpaque($0).takeUnretainedValue() } }
        set { pthread_setspecific(key, newValue.map { UnsafeRawPointer(Unmanaged.passUnretained($0).toOpaque()) }) }
    }
}

@_silgen_name("$s11Observation04withA8Tracking_8onChangexxyXE_yyYbcyXKtlF")
public func _compatWithObservationTracking<T>(
    _ apply: () -> T,
    onChange: @autoclosure () -> @Sendable () -> Void
) -> T {
    let outer = CompatAccessList.current
    let list = CompatAccessList()
    CompatAccessList.current = list
    let result = withExtendedLifetime(list) { apply() }
    CompatAccessList.current = outer
    outer?.reads.append(contentsOf: list.reads)
    if !list.reads.isEmpty {
        let tracking = CompatTracking(onChange())
        for (storage, keyPath) in list.reads { storage.addTracking(keyPath, tracking) }
    }
    return result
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
        if CompatQuietRead.active { return }
        CompatAccessList.current?.reads.append((storage, keyPath))
        let tracked = storage.recordRead(keyPath)
        CompatObservationTrace.sequence(Subject.self, "read \(type(of: keyPath)) \(tracked)")
        CompatObservationTrace.log("read \(Subject.self) \(tracked) \(Thread.isMainThread ? "main" : "bg")")
    }

    public func willSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        storage.willChange(keyPath)
    }

    public func didSet<Subject: CompatObservable, Member>(
        _ subject: Subject,
        keyPath: KeyPath<Subject, Member>
    ) {
        let stormKey = CompatStormKey(object: ObjectIdentifier(storage), keyPath: keyPath)
        guard CompatChangeStorm.count(stormKey, keyPath, "\(Subject.self)") else {
            let storage = self.storage
            CompatChangeStorm.scheduleTrailing(stormKey) { _ = storage.notifyChange(keyPath) }
            return
        }
        let n = storage.notifyChange(keyPath)
        CompatObservationTrace.sequence(Subject.self, "change \(type(of: keyPath)) readers=\(n)")
        CompatObservationTrace.log("change \(Subject.self) readers=\(n)")
    }

    public func withMutation<Subject: CompatObservable, Member, T>(
        of subject: Subject,
        keyPath: KeyPath<Subject, Member>,
        _ mutation: () throws -> T
    ) rethrows -> T {
        // 写入前后值完全相同（可比较类型按 ==，其余按内存逐字节）时不发通知，避免界面反复写回同值造成无限刷新
        let before = CompatQuietRead.read(subject, keyPath)
        var notified = false
        if before == nil {
            willSet(subject, keyPath: keyPath)
            notified = true
        }
        defer {
            if notified {
                didSet(subject, keyPath: keyPath)
            } else if let before = before, !CompatQuietRead.same(before, CompatQuietRead.read(subject, keyPath)) {
                willSet(subject, keyPath: keyPath)
                didSet(subject, keyPath: keyPath)
            }
        }
        return try mutation()
    }
}
