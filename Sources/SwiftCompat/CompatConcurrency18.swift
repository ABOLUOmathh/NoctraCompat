import Foundation
import Dispatch
import ObjectiveC

// ============================================================================
// Swift 6 标准库 / 并发库中带 isolation 参数的接口（iOS 18+ -> iOS 16.0+）
// 直接以系统符号名导出（异步函数指针 ...Tu 由编译器随之生成）。
// ============================================================================

// MARK: 异步序列

extension AsyncStream.Iterator {
    @_silgen_name("$sScS8IteratorV4next9isolationxSgScA_pSgYi_tYaF")
    public mutating func _compatNext(isolation actor: isolated (any Actor)?) async -> Element? {
        await self.next()
    }
}

extension AsyncThrowingStream.Iterator {
    @_silgen_name("$sScs8IteratorV4next9isolationxSgScA_pSgYi_tYaq_YKF")
    public mutating func _compatNext(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do {
            return try await self.next()
        } catch {
            throw error as! Failure
        }
    }
}

/// 协议默认实现：iOS 16 没有 Failure 关联类型，运行时查询由 runtime.c 统一回答为 any Error。
@available(iOS 18.0, *)
extension AsyncIteratorProtocol {
    @_silgen_name("$sScIsE4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKF")
    public mutating func _compatDefaultNext(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do {
            return try await self.next()
        } catch {
            throw error as! Failure
        }
    }

    @_silgen_name("$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTj")
    public mutating func _compatThunkNext(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do {
            return try await self.next()
        } catch {
            throw error as! Failure
        }
    }
}

// MARK: 任务组

extension TaskGroup {
    @_silgen_name("$sScG4next9isolationxSgScA_pSgYi_tYaF")
    public mutating func _compatNext(isolation actor: isolated (any Actor)?) async -> ChildTaskResult? {
        await self.next()
    }

    @_silgen_name("$sScG22awaitAllRemainingTasks9isolationyScA_pSgYi_tYaF")
    public mutating func _compatAwaitAll(isolation actor: isolated (any Actor)?) async {
        while let _ = await self.next() {}
    }
}

extension TaskGroup.Iterator {
    @_silgen_name("$sScG8IteratorV4next9isolationxSgScA_pSgYi_tYaF")
    public mutating func _compatNext(isolation actor: isolated (any Actor)?) async -> ChildTaskResult? {
        await self.next()
    }
}

extension ThrowingTaskGroup {
    @_silgen_name("$sScg4next9isolationxSgScA_pSgYi_tYaKF")
    public mutating func _compatNext(isolation actor: isolated (any Actor)?) async throws -> ChildTaskResult? {
        try await self.next()
    }
}

extension ThrowingTaskGroup.Iterator {
    @_silgen_name("$sScg8IteratorV4next9isolationxSgScA_pSgYi_tYaq_YKF")
    public mutating func _compatNext(isolation actor: isolated (any Actor)?) async throws(Failure) -> ChildTaskResult? {
        do {
            return try await self.next()
        } catch {
            throw error as! Failure
        }
    }
}

@_silgen_name("$ss13withTaskGroup2of9returning9isolation4bodyq_xm_q_mScA_pSgYiq_ScGyxGzYaXEtYas8SendableRzr0_lF")
public func _compatWithTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type,
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult
) async -> GroupResult {
    await withTaskGroup(of: childTaskResultType, returning: returnType, isolation: isolation, body: body)
}

@_silgen_name("$ss21withThrowingTaskGroup2of9returning9isolation4bodyq_xm_q_mScA_pSgYiq_Scgyxs5Error_pGzYaKXEtYaKs8SendableRzr0_lF")
public func _compatWithThrowingTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type,
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout ThrowingTaskGroup<ChildTaskResult, any Error>) async throws -> GroupResult
) async throws -> GroupResult {
    try await withThrowingTaskGroup(of: childTaskResultType, returning: returnType, isolation: isolation, body: body)
}

/// iOS 16 运行时没有“丢弃结果”的任务组：用普通任务组承载，结束前统一回收。
@available(iOS 17.0, *)
@_silgen_name("$ss23withDiscardingTaskGroup9returning9isolation4bodyxxm_ScA_pSgYixs0bcD0VzYaXEtYalF")
public func _compatWithDiscardingTaskGroup<GroupResult>(
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout DiscardingTaskGroup) async -> GroupResult
) async -> GroupResult {
    await withTaskGroup(of: Void.self, returning: returnType, isolation: isolation) { group in
        var discarding = unsafeBitCast(group, to: DiscardingTaskGroup.self)
        let result = await body(&discarding)
        while let _ = await group.next() {}
        return result
    }
}

@available(iOS 17.0, *)
@_silgen_name("$ss31withThrowingDiscardingTaskGroup9returning9isolation4bodyxxm_ScA_pSgYixs0bcdE0Vys5Error_pGzYaKXEtYaKlF")
public func _compatWithThrowingDiscardingTaskGroup<GroupResult>(
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout ThrowingDiscardingTaskGroup<any Error>) async throws -> GroupResult
) async throws -> GroupResult {
    try await withThrowingTaskGroup(of: Void.self, returning: returnType, isolation: isolation) { group in
        var discarding = unsafeBitCast(group, to: ThrowingDiscardingTaskGroup<any Error>.self)
        let result: GroupResult
        do {
            result = try await body(&discarding)
        } catch {
            group.cancelAll()
            while let _ = await group.nextResult() {}
            throw error
        }
        var firstError: (any Error)?
        while let item = await group.nextResult() {
            if case .failure(let error) = item, firstError == nil {
                firstError = error
                group.cancelAll()
            }
        }
        if let firstError { throw firstError }
        return result
    }
}

@available(iOS 17.0, *)
extension ThrowingDiscardingTaskGroup {
    @_silgen_name("$ss27ThrowingDiscardingTaskGroupV9cancelAllyyF")
    public func _compatCancelAll() {
        unsafeBitCast(self, to: TaskGroup<Void>.self).cancelAll()
    }
}

@_silgen_name("$ss27withTaskCancellationHandler9operation8onCancel9isolationxxyYaKXE_yyYbXEScA_pSgYitYaKlF")
public func _compatWithTaskCancellationHandler<T>(
    operation: () async throws -> T,
    onCancel handler: @Sendable () -> Void,
    isolation: isolated (any Actor)?
) async rethrows -> T {
    try await withTaskCancellationHandler(operation: operation, onCancel: handler, isolation: isolation)
}

extension TaskLocal {
    @_silgen_name("$ss9TaskLocalC9withValue_9operation9isolation4file4lineqd__x_qd__yYaKXEScA_pSgYiSSSutYaKlF")
    public func _compatWithValue<R>(
        _ valueDuringOperation: Value,
        operation: () async throws -> R,
        isolation: isolated (any Actor)?,
        file: String,
        line: UInt
    ) async rethrows -> R {
        try await withValue(valueDuringOperation, operation: operation, isolation: isolation, file: file, line: line)
    }
}

// MARK: 隔离检查（只在调试断言中使用）

extension SerialExecutor {
    @_silgen_name("$sScfsE13checkIsolatedyyF")
    public func _compatCheckIsolated() {}
}

extension GlobalActor {
    @_silgen_name("$ss11GlobalActorPsE14assertIsolated_4file4lineySSyXK_s12StaticStringVSutFZ")
    public static func _compatAssertIsolated(_ message: @autoclosure () -> String, file: StaticString, line: UInt) {}
}

// MARK: 互斥锁（Synchronization）

/// 与系统 `_Cell` 布局一致：只包含一个值。
public struct CompatSyncCell<Value> {
    var value: Value
}

/// 与系统 `Mutex` 布局一致：4 字节 os_unfair_lock + 值。加锁代码由调用方内联，这里只提供类型信息。
public struct CompatMutex<Value> {
    var lock: UInt32
    var value: Value
}

// MARK: 串行队列（DispatchSerialQueue）

public struct CompatSerialQueueAttributes: OptionSet, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public static let initiallyInactive = CompatSerialQueueAttributes(rawValue: 1)
}

@_silgen_name("$sSo24OS_dispatch_queue_serialC8DispatchE5label3qos10attributes20autoreleaseFrequency6targetABSS_AC0E3QoSVAbCE10AttributesVSo0a1_b1_C0CACE011AutoreleaseJ0OANSgtcfC")
public func _compatMakeSerialQueue(
    label: String,
    qos: DispatchQoS,
    attributes: CompatSerialQueueAttributes,
    autoreleaseFrequency: DispatchQueue.AutoreleaseFrequency,
    target: DispatchQueue?
) -> DispatchQueue {
    DispatchQueue(
        label: label,
        qos: qos,
        attributes: attributes.contains(.initiallyInactive) ? .initiallyInactive : [],
        autoreleaseFrequency: autoreleaseFrequency,
        target: target)
}

/// 把 actor 的任务投递到指定串行队列。由队列持有，与队列同寿命。
private final class CompatQueueExecutor: SerialExecutor, @unchecked Sendable {
    unowned let queue: DispatchQueue
    init(_ queue: DispatchQueue) { self.queue = queue }

    func enqueue(_ job: UnownedJob) {
        queue.async { job._runSynchronously(on: self.asUnownedSerialExecutor()) }
    }

    func asUnownedSerialExecutor() -> UnownedSerialExecutor {
        UnownedSerialExecutor(ordinary: self)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var key: UInt8 = 0

    static func of(_ queue: DispatchQueue) -> CompatQueueExecutor {
        lock.lock()
        defer { lock.unlock() }
        if let existing = objc_getAssociatedObject(queue, &key) as? CompatQueueExecutor { return existing }
        let created = CompatQueueExecutor(queue)
        objc_setAssociatedObject(queue, &key, created, .OBJC_ASSOCIATION_RETAIN)
        return created
    }
}

extension DispatchQueue {
    @_silgen_name("$sSo33OS_dispatch_queue_serial_executorC8DispatchE23asUnownedSerialExecutorSceyF")
    public func _compatAsUnownedSerialExecutor() -> UnownedSerialExecutor {
        CompatQueueExecutor.of(self).asUnownedSerialExecutor()
    }
}

// MARK: 字符串校验

extension String {
    @_silgen_name("$sSS9_validate_2asSSSgSRy8CodeUnitQzG_xmts16_UnicodeEncodingRzlFZ")
    public static func _compatValidate<Encoding: _UnicodeEncoding>(
        _ input: UnsafeBufferPointer<Encoding.CodeUnit>, as encoding: Encoding.Type
    ) -> String? {
        if Encoding.self == UTF8.self {
            let raw = UnsafeRawBufferPointer(input)
            let text = String(decoding: raw, as: UTF8.self)
            // 出现非法字节时会被替换成其他内容，字节就不再相同
            return text.utf8.elementsEqual(raw) ? text : nil
        }
        var parser = Encoding.ForwardParser()
        var units = input.makeIterator()
        var out = String.UnicodeScalarView()
        while true {
            switch parser.parseScalar(from: &units) {
            case .valid(let scalar): out.append(Encoding.decode(scalar))
            case .emptyInput: return String(out)
            case .error: return nil
            }
        }
    }
}

// MARK: ContiguousArray<AnyObject> / _ArrayBuffer<AnyObject> 特化

extension ContiguousArray where Element == AnyObject {
    @_silgen_name("$ss15ContiguousArrayV20_reserveCapacityImpl07minimumD013growForAppendySi_SbtFyXl_Ts5")
    public mutating func _compatReserveCapacityImpl(minimumCapacity: Int, growForAppend: Bool) {
        let target = growForAppend && minimumCapacity > capacity
            ? Swift.max(minimumCapacity, capacity * 2) : minimumCapacity
        reserveCapacity(target)
    }
}

extension _ArrayBuffer where Element == AnyObject {
    @_silgen_name("$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tFyXl_Ts5")
    public __consuming func _compatCopyContents(
        initializing buffer: UnsafeMutableBufferPointer<AnyObject>
    ) -> (IndexingIterator<_ArrayBuffer<AnyObject>>, Int) {
        var iterator = makeIterator()
        guard let base = buffer.baseAddress else { return (iterator, 0) }
        var n = 0
        while n < buffer.count, let element = iterator.next() {
            (base + n).initialize(to: element)
            n += 1
        }
        return (iterator, n)
    }
}

// MARK: 供 runtime.c 使用的类型信息

@_cdecl("ios16compat_error_metadata")
public func ios16compat_error_metadata() -> UnsafeRawPointer {
    unsafeBitCast((any Error).self as Any.Type, to: UnsafeRawPointer.self)
}
