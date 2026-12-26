import Foundation
import os

// ============================================================================
// Swift Stdlib / Concurrency / Foundation / Regex / os iOS 16.0 新增 API 兼容层
// ============================================================================

// ----------------------------------------------------------------------------
// 1. Swift.Duration (@frozen 精确布局: _low: UInt64, _high: Int64，128 位有符号阿秒)
// ----------------------------------------------------------------------------
@frozen
public struct CompatDuration: Sendable, Equatable, Comparable {
    public var _low: UInt64
    public var _high: Int64

    public init(_high: Int64, low: UInt64) {
        self._low = low
        self._high = _high
    }

    private static let attosecondsPerSecond: UInt64 = 1_000_000_000_000_000_000

    private static func _fromComponents(seconds: Int64, attoseconds: Int64) -> CompatDuration {
        let (uHi, uLo) = seconds.magnitude.multipliedFullWidth(by: attosecondsPerSecond)
        let sHi: Int64
        let sLo: UInt64
        if seconds >= 0 {
            sHi = Int64(bitPattern: uHi)
            sLo = uLo
        } else {
            let (negLo, borrow) = (0 as UInt64).subtractingReportingOverflow(uLo)
            let negHi = (~uHi) &+ (borrow ? 0 : 1)
            sHi = Int64(bitPattern: negHi)
            sLo = negLo
        }
        let aHi: Int64 = attoseconds < 0 ? -1 : 0
        let aLo: UInt64 = UInt64(bitPattern: attoseconds)
        let (low, carry) = sLo.addingReportingOverflow(aLo)
        let high = sHi &+ aHi &+ (carry ? 1 : 0)
        return CompatDuration(_high: high, low: low)
    }

    public var components: (seconds: Int64, attoseconds: Int64) {
        let isNeg = _high < 0
        let uHigh: UInt64
        let uLow: UInt64
        if isNeg {
            let (negLo, borrow) = (0 as UInt64).subtractingReportingOverflow(_low)
            uHigh = UInt64(bitPattern: ~_high) &+ (borrow ? 0 : 1)
            uLow = negLo
        } else {
            uHigh = UInt64(bitPattern: _high)
            uLow = _low
        }
        let d = Self.attosecondsPerSecond
        let qHigh = uHigh / d
        let rHigh = uHigh % d
        let (qLow, rem) = d.dividingFullWidth((high: rHigh, low: uLow))
        let secsAbs: Int64 = (qHigh > 0 || qLow > UInt64(Int64.max)) ? Int64.max : Int64(qLow)
        let attosAbs = Int64(rem)
        return isNeg ? (-secsAbs, -attosAbs) : (secsAbs, attosAbs)
    }

    private func _toSecondsDouble() -> Double {
        let c = components
        return Double(c.seconds) + Double(c.attoseconds) / 1_000_000_000_000_000_000.0
    }

    public static var zero: CompatDuration { CompatDuration(_high: 0, low: 0) }

    public static func seconds(_ seconds: Double) -> CompatDuration {
        if !seconds.isFinite {
            return seconds.sign == .minus
                ? _fromComponents(seconds: -9_000_000_000, attoseconds: 0)
                : _fromComponents(seconds: 9_000_000_000, attoseconds: 0)
        }
        let whole = seconds.rounded(.towardZero)
        let frac = seconds - whole
        let secInt: Int64
        if whole >= Double(Int64.max) {
            secInt = Int64.max
        } else if whole <= Double(Int64.min) {
            secInt = Int64.min
        } else {
            secInt = Int64(whole)
        }
        let attoInt = Int64((frac * 1_000_000_000_000_000_000.0).rounded())
        return _fromComponents(seconds: secInt, attoseconds: attoInt)
    }

    public static func == (lhs: CompatDuration, rhs: CompatDuration) -> Bool {
        lhs._high == rhs._high && lhs._low == rhs._low
    }

    public static func < (lhs: CompatDuration, rhs: CompatDuration) -> Bool {
        if lhs._high != rhs._high { return lhs._high < rhs._high }
        return lhs._low < rhs._low
    }

    public static func - (lhs: CompatDuration, rhs: CompatDuration) -> CompatDuration {
        let (low, borrow) = lhs._low.subtractingReportingOverflow(rhs._low)
        let high = lhs._high &- rhs._high &- (borrow ? 1 : 0)
        return CompatDuration(_high: high, low: low)
    }

    public static func / (lhs: CompatDuration, rhs: CompatDuration) -> Double {
        let denom = rhs._toSecondsDouble()
        return denom == 0 ? 0 : lhs._toSecondsDouble() / denom
    }

    public static func += (lhs: inout CompatDuration, rhs: CompatDuration) {
        let (low, carry) = lhs._low.addingReportingOverflow(rhs._low)
        let high = lhs._high &+ rhs._high &+ (carry ? 1 : 0)
        lhs = CompatDuration(_high: high, low: low)
    }
}

// ----------------------------------------------------------------------------
// 2. InstantProtocol / Clock / ContinuousClock / Task.sleep(until:tolerance:clock:)
// ----------------------------------------------------------------------------
public protocol CompatInstantProtocol: Comparable, Sendable {
    associatedtype Duration: Comparable & Sendable
    func advanced(by duration: Duration) -> Self
    func duration(to other: Self) -> Duration
}

public protocol CompatClock<Duration>: Sendable {
    associatedtype Duration
    associatedtype Instant: CompatInstantProtocol where Instant.Duration == Self.Duration
    var now: Instant { get }
    func sleep(until deadline: Instant, tolerance: Duration?) async throws
}

extension CompatClock where Self == CompatContinuousClock {
    public static var continuous: CompatContinuousClock { CompatContinuousClock() }
}

public struct CompatContinuousClock: CompatClock {
    public typealias Duration = CompatDuration
    public struct Instant: Codable, Sendable, Equatable, Comparable, CompatInstantProtocol {
        public typealias Duration = CompatDuration
        public var nanoseconds: UInt64

        public init(nanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds) {
            self.nanoseconds = nanoseconds
        }

        public static var now: Instant { Instant() }

        public func advanced(by duration: CompatDuration) -> Instant {
            let c = duration.components
            let maxSafeSecs: Int64 = 9_000_000_000
            let clampedSecs = max(-maxSafeSecs, min(maxSafeSecs, c.seconds))
            let deltaNs = clampedSecs &* 1_000_000_000 &+ (c.attoseconds / 1_000_000_000)
            if deltaNs >= 0 {
                let (res, ovf) = nanoseconds.addingReportingOverflow(UInt64(deltaNs))
                return Instant(nanoseconds: ovf ? UInt64.max : res)
            } else {
                let sub = UInt64(deltaNs.magnitude)
                return Instant(nanoseconds: nanoseconds > sub ? (nanoseconds - sub) : 0)
            }
        }

        public func duration(to other: Instant) -> CompatDuration {
            if other.nanoseconds >= nanoseconds {
                let diffNs = other.nanoseconds - nanoseconds
                let (hi, lo) = diffNs.multipliedFullWidth(by: 1_000_000_000)
                return CompatDuration(_high: Int64(bitPattern: hi), low: lo)
            } else {
                let diffNs = nanoseconds - other.nanoseconds
                let (hi, lo) = diffNs.multipliedFullWidth(by: 1_000_000_000)
                let (negLo, borrow) = (0 as UInt64).subtractingReportingOverflow(lo)
                let negHi = (~hi) &+ (borrow ? 0 : 1)
                return CompatDuration(_high: Int64(bitPattern: negHi), low: negLo)
            }
        }

        public static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.nanoseconds < rhs.nanoseconds
        }

        public static func == (lhs: Instant, rhs: Instant) -> Bool {
            lhs.nanoseconds == rhs.nanoseconds
        }
    }

    public static func _c_forceInstantConformances(_ a: Instant, _ b: Instant) -> Bool {
        a == b && a < b
    }

    public init() {}
    public var now: Instant { Instant.now }
    public static var now: Instant { Instant.now }

    public func sleep(until deadline: Instant, tolerance: CompatDuration? = nil) async throws {
        let cur = DispatchTime.now().uptimeNanoseconds
        if deadline.nanoseconds > cur {
            try await Task.sleep(nanoseconds: deadline.nanoseconds - cur)
        }
    }
}

extension Task where Success == Never, Failure == Never {
    public static func _c_sleep<C: CompatClock>(
        until deadline: C.Instant,
        tolerance: C.Duration? = nil,
        clock: C
    ) async throws {
        try await clock.sleep(until: deadline, tolerance: tolerance)
    }
}

// ----------------------------------------------------------------------------
// 3. Foundation.URL iOS 16.0 新增方法 (path/host/append/appending)
// ----------------------------------------------------------------------------
extension URL {
    public enum CompatDirectoryHint {
        case inferFromPath
        case isDirectory
        case notDirectory
    }

    public func _c_host(percentEncoded: Bool = true) -> String? {
        guard let h = self.host else { return nil }
        return percentEncoded ? h : (h.removingPercentEncoding ?? h)
    }

    public func _c_path(percentEncoded: Bool = true) -> String {
        if !percentEncoded {
            return self.path
        }
        return self.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? self.path
    }

    public func _c_appending(queryItems: [URLQueryItem]) -> URL {
        guard var comp = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return self }
        var existing = comp.queryItems ?? []
        existing.append(contentsOf: queryItems)
        comp.queryItems = existing
        return comp.url ?? self
    }

    public mutating func _c_append(queryItems: [URLQueryItem]) {
        self = _c_appending(queryItems: queryItems)
    }

    public func _c_appending<S: StringProtocol>(
        path: S,
        directoryHint: CompatDirectoryHint = .inferFromPath
    ) -> URL {
        let p = String(path)
        switch directoryHint {
        case .isDirectory:
            return self.appendingPathComponent(p, isDirectory: true)
        case .notDirectory:
            return self.appendingPathComponent(p, isDirectory: false)
        case .inferFromPath:
            return self.appendingPathComponent(p, isDirectory: p.hasSuffix("/"))
        }
    }

    public mutating func _c_append<S: StringProtocol>(
        path: S,
        directoryHint: CompatDirectoryHint = .inferFromPath
    ) {
        self = _c_appending(path: path, directoryHint: directoryHint)
    }
}

// ----------------------------------------------------------------------------
// 4. Foundation.Locale iOS 16.0 新增 Language / Region / Script / Components
// ----------------------------------------------------------------------------
extension Locale {
    public enum CompatIdentifierType {
        case bcp47
        case icu
    }

    public struct CompatLanguageCode: Equatable, Hashable {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }

        public enum CompatIdentifierType: Sendable {
            case alpha2
            case alpha3
        }

        public func identifier(_ type: CompatIdentifierType) -> String? {
            let canonical = Locale.canonicalLanguageIdentifier(from: identifier).lowercased()
            let base = canonical.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? canonical
            switch type {
            case .alpha2:
                return base.count == 2 ? base : nil
            case .alpha3:
                if base.count == 3 { return base }
                return compatISO3Language(base)
            }
        }
    }

    public struct CompatRegion: Equatable, Hashable {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
    }

    public struct CompatScript: Equatable, Hashable, ExpressibleByStringLiteral {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
        public init(stringLiteral value: String) { self.identifier = value }
    }

    public struct CompatLanguage: Equatable {
        public let identifier: String
        public init(identifier: String) { self.identifier = identifier }

        public var languageCode: CompatLanguageCode? {
            let comps = NSLocale.components(fromLocaleIdentifier: identifier)
            return comps[NSLocale.Key.languageCode.rawValue].map { CompatLanguageCode($0) }
        }

        public var region: CompatRegion? {
            let comps = NSLocale.components(fromLocaleIdentifier: identifier)
            return comps[NSLocale.Key.countryCode.rawValue].map { CompatRegion($0) }
        }

        public var script: CompatScript? {
            let comps = NSLocale.components(fromLocaleIdentifier: identifier)
            return comps[NSLocale.Key.scriptCode.rawValue].map { CompatScript($0) }
        }

        public var maximalIdentifier: String {
            NSLocale.canonicalLocaleIdentifier(from: identifier)
        }

        /// Locale.Language.Components（iOS 16）：语言代码、文字、地区三项，可读写
        public struct Components {
            public var languageCode: CompatLanguageCode?
            public var script: CompatScript?
            public var region: CompatRegion?

            public init(identifier: String) {
                let comps = NSLocale.components(fromLocaleIdentifier: identifier)
                languageCode = comps[NSLocale.Key.languageCode.rawValue].map { CompatLanguageCode($0) }
                script = comps[NSLocale.Key.scriptCode.rawValue].map { CompatScript($0) }
                region = comps[NSLocale.Key.countryCode.rawValue].map { CompatRegion($0) }
            }

            /// 合成 ICU 标识，例如 zh_Hans_CN
            var _identifier: String {
                var dict: [String: String] = [:]
                if let v = languageCode?.identifier { dict[NSLocale.Key.languageCode.rawValue] = v }
                if let v = script?.identifier { dict[NSLocale.Key.scriptCode.rawValue] = v }
                if let v = region?.identifier { dict[NSLocale.Key.countryCode.rawValue] = v }
                return NSLocale.localeIdentifier(fromComponents: dict)
            }
        }
    }

    public struct CompatComponents {
        public var identifier: String
        public init(identifier: String) { self.identifier = identifier }

        public var languageComponents: CompatLanguage.Components {
            get { CompatLanguage.Components(identifier: identifier) }
            set {
                var dict = NSLocale.components(fromLocaleIdentifier: identifier)
                for key in [NSLocale.Key.languageCode, .scriptCode, .countryCode] { dict.removeValue(forKey: key.rawValue) }
                if let v = newValue.languageCode?.identifier { dict[NSLocale.Key.languageCode.rawValue] = v }
                if let v = newValue.script?.identifier { dict[NSLocale.Key.scriptCode.rawValue] = v }
                if let v = newValue.region?.identifier { dict[NSLocale.Key.countryCode.rawValue] = v }
                identifier = NSLocale.localeIdentifier(fromComponents: dict)
            }
        }
    }

    public init(_c_components components: CompatComponents) {
        self.init(identifier: components.identifier)
    }

    public func _c_identifier(_ type: CompatIdentifierType) -> String {
        switch type {
        case .bcp47:
            return self.identifier.replacingOccurrences(of: "_", with: "-")
        case .icu:
            return self.identifier
        }
    }

    public var _c_region: CompatRegion? {
        self.regionCode.map { CompatRegion($0) }
    }

    public var _c_language: CompatLanguage {
        CompatLanguage(identifier: self.identifier)
    }
}

// ----------------------------------------------------------------------------
// 5. _StringProcessing.Regex -> NSRegularExpression 真实兼容实现
// ----------------------------------------------------------------------------
public protocol CompatRegexComponent {
    associatedtype RegexOutput = Substring
    var regex: CompatRegex<RegexOutput> { get }
}

public struct CompatRegex<Output>: CompatRegexComponent {
    public struct Match {
        public let range: Range<String.Index>
        internal let groups: [Substring?]

        /// Output 是 (Substring, Substring, Substring?, ...)；Substring 与 Substring? 等长，可逐格写入
        public subscript<T>(dynamicMember keyPath: KeyPath<Output, T>) -> T {
            let stride = MemoryLayout<Substring?>.stride
            let count = MemoryLayout<Output>.size / stride
            precondition(MemoryLayout<Output>.size == count * stride && count <= groups.count,
                         "Regex.Match 输出类型与捕获组不符")
            let raw = UnsafeMutableRawPointer.allocate(
                byteCount: max(count, 1) * stride, alignment: MemoryLayout<Substring?>.alignment)
            let slots = raw.bindMemory(to: Substring?.self, capacity: max(count, 1))
            for i in 0..<count { (slots + i).initialize(to: groups[i]) }
            defer {
                slots.deinitialize(count: count)
                raw.deallocate()
            }
            return raw.assumingMemoryBound(to: Output.self).pointee[keyPath: keyPath]
        }
    }

    private static func captureGroups(_ m: NSTextCheckingResult, in base: String) -> [Substring?] {
        (0..<m.numberOfRanges).map { i in
            m.range(at: i).location == NSNotFound ? nil : Range(m.range(at: i), in: base).map { base[$0] }
        }
    }

    private let pattern: String
    private let nsRegex: NSRegularExpression?

    public init(_c__regexString pattern: String, version: Int) {
        // 编译器传入的是带分隔符的字面量：/.../ 或 #/.../#
        var pattern = pattern
        let hashes = pattern.prefix(while: { $0 == "#" }).count
        let open = String(repeating: "#", count: hashes) + "/", close = "/" + String(repeating: "#", count: hashes)
        if pattern.count >= open.count + close.count, pattern.hasPrefix(open), pattern.hasSuffix(close) {
            pattern = String(pattern.dropFirst(open.count).dropLast(close.count))
        }
        self.pattern = pattern
        self.nsRegex = try? NSRegularExpression(pattern: pattern, options: [])
    }

    public var regex: CompatRegex<Output> { self }

    public func wholeMatch(in substring: Substring) throws -> Match? {
        guard let r = nsRegex else { return nil }
        let base = substring.base
        let full = NSRange(substring.startIndex..<substring.endIndex, in: base)
        guard let m = r.firstMatch(in: base, options: .anchored, range: full), m.range == full else {
            return nil
        }
        guard let swiftRange = Range(m.range, in: base) else { return nil }
        return Match(range: swiftRange, groups: Self.captureGroups(m, in: base))
    }

    public func wholeMatch(in string: String) throws -> Match? {
        guard let r = nsRegex else { return nil }
        let full = NSRange(string.startIndex..<string.endIndex, in: string)
        guard let m = r.firstMatch(in: string, options: .anchored, range: full), m.range == full else {
            return nil
        }
        guard let swiftRange = Range(m.range, in: string) else { return nil }
        return Match(range: swiftRange, groups: Self.captureGroups(m, in: string))
    }
}

// ----------------------------------------------------------------------------
// 6. os.OSAllocatedUnfairLock (@frozen 单字段精确同构)
// ----------------------------------------------------------------------------
@frozen
public struct CompatOSAllocatedUnfairLock<State>: @unchecked Sendable {
    internal let __lock: ManagedBuffer<State, os_unfair_lock>

    public init(initialState: State) {
        self.__lock = ManagedBuffer<State, os_unfair_lock>.create(minimumCapacity: 1) { buf in
            buf.withUnsafeMutablePointerToElements { ptr in
                ptr.initialize(to: os_unfair_lock())
            }
            return initialState
        }
    }
}
