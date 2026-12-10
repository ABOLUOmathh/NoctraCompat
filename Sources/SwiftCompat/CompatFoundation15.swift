import Foundation
import os

// ============================================================================
// Swift Stdlib / Concurrency / Foundation / Regex / os iOS 16.0 新增 API 兼容层
// ============================================================================

// ----------------------------------------------------------------------------
// 1. Swift.Duration (@frozen 精确布局: _low: UInt64, _high: Int64)
// ----------------------------------------------------------------------------
@frozen
public struct CompatDuration: Sendable, Equatable, Comparable {
    public var _low: UInt64
    public var _high: Int64

    public init(_high: Int64, low: UInt64) {
        self._low = low
        self._high = _high
    }

    public var components: (seconds: Int64, attoseconds: Int64) {
        let total = _toSecondsDouble()
        let secs = Int64(total)
        let attos = Int64((total - Double(secs)) * 1_000_000_000_000_000_000.0)
        return (secs, attos)
    }

    private func _toSecondsDouble() -> Double {
        Double(_high) + Double(_low) / 1_000_000_000.0
    }

    public static var zero: CompatDuration { CompatDuration(_high: 0, low: 0) }

    public static func seconds(_ seconds: Double) -> CompatDuration {
        let secInt = Int64(seconds)
        let frac = seconds - Double(secInt)
        let ns = UInt64(max(0.0, frac) * 1_000_000_000.0)
        return CompatDuration(_high: secInt, low: ns)
    }

    public static func < (lhs: CompatDuration, rhs: CompatDuration) -> Bool {
        if lhs._high != rhs._high { return lhs._high < rhs._high }
        return lhs._low < rhs._low
    }

    public static func - (lhs: CompatDuration, rhs: CompatDuration) -> CompatDuration {
        CompatDuration.seconds(lhs._toSecondsDouble() - rhs._toSecondsDouble())
    }

    public static func / (lhs: CompatDuration, rhs: CompatDuration) -> Double {
        let denom = rhs._toSecondsDouble()
        return denom == 0 ? 0 : lhs._toSecondsDouble() / denom
    }

    public static func += (lhs: inout CompatDuration, rhs: CompatDuration) {
        lhs = CompatDuration.seconds(lhs._toSecondsDouble() + rhs._toSecondsDouble())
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
            let delta = Int64(c.seconds) * 1_000_000_000 + c.attoseconds / 1_000_000_000
            let next = Int64(nanoseconds) + delta
            return Instant(nanoseconds: UInt64(max(0, next)))
        }

        public func duration(to other: Instant) -> CompatDuration {
            let diff = Int64(other.nanoseconds) - Int64(nanoseconds)
            return CompatDuration.seconds(Double(diff) / 1_000_000_000.0)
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
    }

    public struct CompatRegion: Equatable, Hashable {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
    }

    public struct CompatScript: Equatable, Hashable {
        public let identifier: String
        public init(_ identifier: String) { self.identifier = identifier }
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
    }

    public struct CompatComponents {
        public let identifier: String
        public init(identifier: String) { self.identifier = identifier }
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
    }

    private let pattern: String
    private let nsRegex: NSRegularExpression?

    public init(_c__regexString pattern: String, version: Int) {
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
        return Match(range: swiftRange)
    }

    public func wholeMatch(in string: String) throws -> Match? {
        guard let r = nsRegex else { return nil }
        let full = NSRange(string.startIndex..<string.endIndex, in: string)
        guard let m = r.firstMatch(in: string, options: .anchored, range: full), m.range == full else {
            return nil
        }
        guard let swiftRange = Range(m.range, in: string) else { return nil }
        return Match(range: swiftRange)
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
