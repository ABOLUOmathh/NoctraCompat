import Foundation
import SwiftUI
import NaturalLanguage
import UIKit

// ============================================================================
// Apple Translation.framework & _Translation_SwiftUI (iOS 18.0+) iOS 16+ 兼容层
// 通过 NLLanguageRecognizer 本地识别 + 多引擎容灾在线翻译，完整兼容 Rex 字幕翻译流水线
// ============================================================================

public enum CompatTranslationError: LocalizedError, Sendable {
    case emptyText
    case unsupportedLanguagePair
    case allProvidersFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            return "Translation input text is empty."
        case .unsupportedLanguagePair:
            return "Unsupported translation language pair."
        case .allProvidersFailed(let detail):
            return "All translation providers failed: \(detail)"
        }
    }
}

private let _compatSupportedCodes: [String] = [
    "en", "zh-Hans", "zh-Hant", "ja", "ko",
    "fr", "de", "it", "es", "pt", "ru", "ar",
    "th", "vi", "id", "ms", "hi", "tr", "nl", "pl",
    "uk", "sv", "da", "fi", "nb", "cs", "el", "he"
]

private func _compatCanonicalLanguageCode(_ lang: Locale.Language) -> String {
    let raw = lang.minimalIdentifier.replacingOccurrences(of: "_", with: "-").lowercased()
    let base = (lang.languageCode?.identifier ?? raw).lowercased()
    if base == "zh" || base == "yue" || raw.hasPrefix("zh-") || raw.hasPrefix("yue-") {
        if base == "yue" || raw.hasPrefix("yue-") || raw.contains("hant") || raw.contains("-tw") || raw.contains("-hk") || raw.contains("-mo") {
            return "zh-Hant"
        }
        return "zh-Hans"
    }
    switch base {
    case "iw", "he": return "he"
    case "in", "id": return "id"
    case "no", "nb": return "nb"
    case "en", "ja", "ko", "fr", "de", "it", "es", "pt", "ru", "ar",
         "th", "vi", "ms", "hi", "tr", "nl", "pl", "uk", "sv", "da",
         "fi", "cs", "el":
        return base
    default:
        return base.isEmpty ? raw : base
    }
}

private func _compatLanguageFromNLLanguage(_ nl: NLLanguage) -> Locale.Language? {
    switch nl {
    case .simplifiedChinese: return Locale.Language(identifier: "zh-Hans")
    case .traditionalChinese: return Locale.Language(identifier: "zh-Hant")
    default:
        let id = nl.rawValue
        guard id != NLLanguage.undetermined.rawValue, !id.isEmpty else { return nil }
        let canon = _compatCanonicalLanguageCode(Locale.Language(identifier: id))
        return Locale.Language(identifier: canon.isEmpty ? id : canon)
    }
}

private func _compatDetectLanguage(for text: String) -> Locale.Language? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(trimmed)
    guard let dom = recognizer.dominantLanguage, dom != .undetermined else { return nil }
    return _compatLanguageFromNLLanguage(dom)
}

private func _compatDefaultTargetLanguage() -> Locale.Language {
    for pref in Locale.preferredLanguages {
        let lang = Locale.Language(identifier: pref)
        let canon = _compatCanonicalLanguageCode(lang)
        if !canon.isEmpty {
            return Locale.Language(identifier: canon)
        }
    }
    return Locale.Language(identifier: "zh-Hans")
}

// ----------------------------------------------------------------------------
// 1. Translation.LanguageAvailability
// ----------------------------------------------------------------------------
open class CompatLanguageAvailability: @unchecked Sendable {
    public enum Status: Equatable, Hashable, Sendable {
        case installed
        case supported
        case unsupported

        public static func == (lhs: Status, rhs: Status) -> Bool {
            switch (lhs, rhs) {
            case (.installed, .installed), (.supported, .supported), (.unsupported, .unsupported):
                return true
            default:
                return false
            }
        }

        public func hash(into hasher: inout Hasher) {
            switch self {
            case .installed: hasher.combine(0)
            case .supported: hasher.combine(1)
            case .unsupported: hasher.combine(2)
            }
        }
    }

    public init() {}

    /// iOS 26：按翻译策略查询（兼容层只有一种引擎）
    public init(preferredStrategy: CompatTranslationSession.Strategy) {}

    open var supportedLanguages: [Locale.Language] {
        get async {
            Task.detached(priority: .utility) {
                await CompatTranslationEngine.shared.prewarm()
            }
            return _compatSupportedCodes.map { Locale.Language(identifier: $0) }
        }
    }

    open func status(from source: Locale.Language, to target: Locale.Language? = nil) async -> Status {
        let dst = target ?? _compatDefaultTargetLanguage()
        let srcCode = _compatCanonicalLanguageCode(source)
        let dstCode = _compatCanonicalLanguageCode(dst)
        if srcCode == dstCode {
            return .unsupported
        }
        return .installed
    }

    open func status(for text: String, to target: Locale.Language? = nil) async throws -> Status {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .unsupported
        }
        guard let detected = _compatDetectLanguage(for: trimmed) else {
            return .installed
        }
        return await status(from: detected, to: target)
    }
}

// ----------------------------------------------------------------------------
// 2. Translation.TranslationSession
// ----------------------------------------------------------------------------
open class CompatTranslationSession: @unchecked Sendable {
    public struct Configuration: Equatable, Hashable, @unchecked Sendable {
        public var source: Locale.Language?
        public var target: Locale.Language?
        internal var _revision: UInt64 = 0

        public init(source: Locale.Language? = nil, target: Locale.Language? = nil) {
            self.source = source
            self.target = target
        }

        public mutating func invalidate() {
            _revision &+= 1
        }

        public static func == (lhs: Configuration, rhs: Configuration) -> Bool {
            lhs._revision == rhs._revision &&
            lhs.source == rhs.source &&
            lhs.target == rhs.target
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(_revision)
            hasher.combine(source)
            hasher.combine(target)
        }
    }

    public struct Response: @unchecked Sendable {
        public let sourceLanguage: Locale.Language
        public let targetLanguage: Locale.Language
        public let sourceText: String
        public let targetText: String
        public let clientIdentifier: String?

        internal init(
            sourceLanguage: Locale.Language,
            targetLanguage: Locale.Language,
            sourceText: String,
            targetText: String,
            clientIdentifier: String? = nil
        ) {
            self.sourceLanguage = sourceLanguage
            self.targetLanguage = targetLanguage
            self.sourceText = sourceText
            self.targetText = targetText
            self.clientIdentifier = clientIdentifier
        }
    }

    public let sourceLanguage: Locale.Language?
    public let targetLanguage: Locale.Language?

    internal init(source: Locale.Language?, target: Locale.Language?) {
        self.sourceLanguage = source
        self.targetLanguage = target
    }

    /// cancel() 之后的翻译请求一律抛出 alreadyCancelled（与系统行为一致）
    private var _cancelled = false

    open func translate(_ string: String) async throws -> Response {
        if _cancelled { throw CompatTranslationErrorStruct.alreadyCancelled }
        return try await CompatTranslationEngine.shared.translate(
            string,
            source: sourceLanguage,
            target: targetLanguage ?? _compatDefaultTargetLanguage()
        )
    }

    /// iOS 18：批量翻译。逐条调用单句翻译，保留每条的 clientIdentifier 以便调用方对应回原文
    open func translations(from batch: [Request]) async throws -> [Response] {
        var out: [Response] = []
        out.reserveCapacity(batch.count)
        for req in batch {
            if _cancelled { throw CompatTranslationErrorStruct.alreadyCancelled }
            let r = try await translate(req.sourceText)
            out.append(Response(sourceLanguage: r.sourceLanguage, targetLanguage: r.targetLanguage,
                                sourceText: r.sourceText, targetText: r.targetText,
                                clientIdentifier: req.clientIdentifier))
        }
        return out
    }

    /// iOS 18：预先下载语言包。兼容层走在线引擎，无需下载，只做预热
    open func prepareTranslation() async throws {
        if _cancelled { throw CompatTranslationErrorStruct.alreadyCancelled }
        await CompatTranslationEngine.shared.prewarm()
    }

    /// iOS 18：取消会话
    open func cancel() { _cancelled = true }
}

extension CompatTranslationSession {
    /// iOS 18：批量翻译的单条请求
    public struct Request: Sendable, Hashable {
        public var sourceText: String
        public var clientIdentifier: String?
        public init(sourceText: String, clientIdentifier: String? = nil) {
            self.sourceText = sourceText
            self.clientIdentifier = clientIdentifier
        }
    }

    /// iOS 26：翻译策略（兼容层只有一种引擎，策略仅作记录）
    public struct Strategy: Sendable, Hashable {
        let raw: Int
        public static var highFidelity: Strategy { Strategy(raw: 0) }
        public static var lowLatency: Strategy { Strategy(raw: 1) }
    }

    /// iOS 26：使用已安装语言创建会话
    public convenience init(installedSource: Locale.Language, target: Locale.Language? = nil) {
        self.init(source: installedSource, target: target)
    }

    public convenience init(installedSource: Locale.Language, target: Locale.Language? = nil, preferredStrategy: Strategy) {
        self.init(source: installedSource, target: target)
    }
}

extension CompatTranslationSession.Configuration {
    /// iOS 26：带翻译策略的配置
    public init(source: Locale.Language? = nil, target: Locale.Language? = nil, preferredStrategy: CompatTranslationSession.Strategy) {
        self.init(source: source, target: target)
    }
}

/// iOS 18 Translation.TranslationError（结构体，按静态成员与 ~= 匹配）
public struct CompatTranslationErrorStruct: Error, LocalizedError, CustomStringConvertible, Sendable, Equatable {
    let code: Int
    public static var unsupportedSourceLanguage: Self { Self(code: 1) }
    public static var unsupportedTargetLanguage: Self { Self(code: 2) }
    public static var unsupportedLanguagePairing: Self { Self(code: 3) }
    public static var unableToIdentifyLanguage: Self { Self(code: 4) }
    public static var internalError: Self { Self(code: 5) }
    public static var nothingToTranslate: Self { Self(code: 6) }
    public static var alreadyCancelled: Self { Self(code: 7) }
    public static var notInstalled: Self { Self(code: 8) }

    public static func ~= (lhs: Self, rhs: any Error) -> Bool {
        (rhs as? Self)?.code == lhs.code
    }

    public var description: String {
        ["", "unsupportedSourceLanguage", "unsupportedTargetLanguage", "unsupportedLanguagePairing",
         "unableToIdentifyLanguage", "internalError", "nothingToTranslate", "alreadyCancelled", "notInstalled"][max(0, min(code, 8))]
    }
    public var errorDescription: String? { "TranslationError." + description }
}

// ----------------------------------------------------------------------------
// 3. _Translation_SwiftUI: View.translationTask(_:action:)
// ----------------------------------------------------------------------------
private final class _CompatTranslationActionBox: @unchecked Sendable {
    let action: (CompatTranslationSession) async -> Void
    init(_ action: @escaping (CompatTranslationSession) async -> Void) {
        self.action = action
    }
}

public struct _CompatTranslationTaskModifier: ViewModifier {
    public let configuration: CompatTranslationSession.Configuration?
    fileprivate let actionBox: _CompatTranslationActionBox

    public func body(content: Content) -> some View {
        content.task(id: configuration) {
            guard let cfg = configuration else { return }
            Task.detached(priority: .utility) {
                await CompatTranslationEngine.shared.prewarm()
            }
            let session = CompatTranslationSession(source: cfg.source, target: cfg.target)
            await actionBox.action(session)
        }
    }
}

extension View {
    public func _c_translationTask(
        _ configuration: CompatTranslationSession.Configuration?,
        action: @escaping (CompatTranslationSession) async -> Void
    ) -> some View {
        self.modifier(_CompatTranslationTaskModifier(
            configuration: configuration,
            actionBox: _CompatTranslationActionBox(action)
        ))
    }
}

// ----------------------------------------------------------------------------
// 4. 多引擎容灾 + 令牌复用 + 并发限流 + 内存缓存引擎
// ----------------------------------------------------------------------------
private let _compatFormUnreserved = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
)

private func _compatFormURLEncode(_ pairs: [(String, String)]) -> Data {
    let encoded = pairs.map { k, v in
        let ek = k.addingPercentEncoding(withAllowedCharacters: _compatFormUnreserved) ?? k
        let ev = v.addingPercentEncoding(withAllowedCharacters: _compatFormUnreserved) ?? v
        return "\(ek)=\(ev)"
    }.joined(separator: "&")
    return Data(encoded.utf8)
}

private func _compatBingLangCode(_ canon: String?) -> String {
    guard let c = canon, !c.isEmpty else { return "auto-detect" }
    switch c {
    case "zh-Hans": return "zh-Hans"
    case "zh-Hant": return "zh-Hant"
    case "nb", "no": return "nb"
    case "he", "iw": return "he"
    default: return c
    }
}

private func _compatUnescapeHTML(_ text: String) -> String {
    var out = text
    out = out.replacingOccurrences(of: "&quot;", with: "\"")
    out = out.replacingOccurrences(of: "&#39;", with: "'")
    out = out.replacingOccurrences(of: "&apos;", with: "'")
    out = out.replacingOccurrences(of: "&lt;", with: "<")
    out = out.replacingOccurrences(of: "&gt;", with: ">")
    out = out.replacingOccurrences(of: "&amp;", with: "&")
    return out
}

private func _compatGoogleLangCode(_ canon: String?) -> String {
    guard let c = canon, !c.isEmpty else { return "auto" }
    switch c {
    case "zh-Hans": return "zh-CN"
    case "zh-Hant": return "zh-TW"
    default: return c
    }
}

private func _compatDeepLLangCode(_ canon: String?) -> String {
    guard let c = canon, !c.isEmpty else { return "auto" }
    switch c {
    case "zh-Hans": return "ZH"
    case "zh-Hant": return "ZH"
    default: return c.uppercased()
    }
}

private actor CompatTranslationEngine {
    static let shared = CompatTranslationEngine()

    private struct UserConfig: Decodable {
        var providers: [String]?
        var libretranslate_url: String?
        var libretranslate_api_key: String?
        var deeplx_url: String?
    }

    private struct BingToken {
        let host: String
        let ig: String
        let key: String
        let token: String
        let expiresAt: Date
    }

    private struct CacheKey: Hashable {
        let src: String
        let dst: String
        let text: String
    }

    private struct ProviderHealth {
        var failCount: Int = 0
        var cooldownUntil: Date?
    }

    private let session: URLSession
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.3 Mobile/15E148 Safari/604.1"
    private let defaultProviders = ["bing_cn", "google_gtx", "google_chrome", "mymemory"]

    private var bingToken: BingToken?
    private var inFlightBingTask: Task<BingToken, Error>?

    private var cache: [CacheKey: CompatTranslationSession.Response] = [:]
    private var cacheOrder: [CacheKey] = []
    private let maxCacheEntries = 4000

    private var inFlightTranslations: [CacheKey: Task<CompatTranslationSession.Response, Error>] = [:]
    private var health: [String: ProviderHealth] = [:]

    private var activeRequests = 0
    private let maxConcurrentRequests = 6
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private var cachedUserConfig: UserConfig?
    private var lastConfigCheck: Date = .distantPast
    private var lastConfigMTime: Date?

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6.0
        cfg.timeoutIntervalForResource = 12.0
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.waitsForConnectivity = false
        self.session = URLSession(configuration: cfg)
    }

    private func acquireSlot() async {
        while activeRequests >= maxConcurrentRequests {
            await withCheckedContinuation { cont in
                waiters.append(cont)
            }
        }
        activeRequests += 1
    }

    private func releaseSlot() {
        if activeRequests > 0 {
            activeRequests -= 1
        }
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        }
    }

    private func storeCache(_ key: CacheKey, _ resp: CompatTranslationSession.Response) {
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = resp
        if cacheOrder.count > maxCacheEntries {
            let evictCount = cacheOrder.count - maxCacheEntries
            for _ in 0..<evictCount {
                let oldest = cacheOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
    }

    private func loadUserConfigIfNeeded() -> UserConfig? {
        let now = Date()
        if now.timeIntervalSince(lastConfigCheck) < 5.0 {
            return cachedUserConfig
        }
        lastConfigCheck = now
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            cachedUserConfig = nil
            return nil
        }
        let url = docs.appendingPathComponent("CompatTranslation.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            cachedUserConfig = nil
            lastConfigMTime = nil
            return nil
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let mtime = attrs?[.modificationDate] as? Date
        if let mtime, mtime == lastConfigMTime, cachedUserConfig != nil {
            return cachedUserConfig
        }
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(UserConfig.self, from: data) {
            cachedUserConfig = decoded
            lastConfigMTime = mtime
        }
        return cachedUserConfig
    }

    func translate(
        _ string: String,
        source: Locale.Language?,
        target: Locale.Language
    ) async throws -> CompatTranslationSession.Response {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let dstCode = _compatCanonicalLanguageCode(target)
        let srcCodeOpt = source.map(_compatCanonicalLanguageCode)

        if trimmed.isEmpty {
            return CompatTranslationSession.Response(
                sourceLanguage: source ?? _compatDetectLanguage(for: "en") ?? Locale.Language(identifier: "en"),
                targetLanguage: Locale.Language(identifier: dstCode),
                sourceText: string,
                targetText: string
            )
        }

        if let s = srcCodeOpt, s == dstCode {
            return CompatTranslationSession.Response(
                sourceLanguage: Locale.Language(identifier: s),
                targetLanguage: Locale.Language(identifier: dstCode),
                sourceText: string,
                targetText: string
            )
        }

        let key = CacheKey(src: srcCodeOpt ?? "auto", dst: dstCode, text: trimmed)
        if let hit = cache[key] {
            return CompatTranslationSession.Response(
                sourceLanguage: hit.sourceLanguage,
                targetLanguage: hit.targetLanguage,
                sourceText: string,
                targetText: hit.targetText
            )
        }

        if let ongoing = inFlightTranslations[key] {
            let res = try await ongoing.value
            return CompatTranslationSession.Response(
                sourceLanguage: res.sourceLanguage,
                targetLanguage: res.targetLanguage,
                sourceText: string,
                targetText: res.targetText
            )
        }

        let task = Task<CompatTranslationSession.Response, Error> {
            try await self.performFailoverTranslate(text: trimmed, srcCode: srcCodeOpt, dstCode: dstCode)
        }
        inFlightTranslations[key] = task
        do {
            let res = try await task.value
            inFlightTranslations.removeValue(forKey: key)
            storeCache(key, res)
            return CompatTranslationSession.Response(
                sourceLanguage: res.sourceLanguage,
                targetLanguage: res.targetLanguage,
                sourceText: string,
                targetText: res.targetText
            )
        } catch {
            inFlightTranslations.removeValue(forKey: key)
            throw error
        }
    }

    func prewarm() async {
        let cfg = loadUserConfigIfNeeded()
        let providers = orderedProviders(config: cfg)
        guard let first = providers.first, first == "bing_cn" || first == "bing" else {
            return
        }
        if let tok = bingToken, tok.expiresAt.timeIntervalSinceNow > 300 {
            return
        }
        _ = try? await getBingToken(forceRefresh: false)
    }

    private func recordSuccess(_ provider: String) {
        health[provider] = ProviderHealth(failCount: 0, cooldownUntil: nil)
    }

    private func recordFailure(_ provider: String) {
        var h = health[provider] ?? ProviderHealth()
        h.failCount += 1
        if h.failCount >= 2 {
            h.cooldownUntil = Date().addingTimeInterval(120)
        }
        health[provider] = h
    }

    private func orderedProviders(config: UserConfig?) -> [String] {
        var base = config?.providers ?? []
        if base.isEmpty {
            if let u = config?.libretranslate_url, !u.isEmpty { base.append("libretranslate") }
            if let d = config?.deeplx_url, !d.isEmpty { base.append("deeplx") }
            base.append(contentsOf: defaultProviders)
        }
        let now = Date()
        var ready: [String] = []
        var cooling: [String] = []
        for p in base where !ready.contains(p) && !cooling.contains(p) {
            if let cd = health[p]?.cooldownUntil, cd > now {
                cooling.append(p)
            } else {
                ready.append(p)
            }
        }
        // 优先尝试健康后端；若全部处于冷却则重置并兜底重试
        return ready.isEmpty ? base : (ready + cooling)
    }

    private func performFailoverTranslate(
        text: String,
        srcCode: String?,
        dstCode: String
    ) async throws -> CompatTranslationSession.Response {
        let cfg = loadUserConfigIfNeeded()
        let providers = orderedProviders(config: cfg)
        var errors: [String] = []

        for provider in providers {
            try Task.checkCancellation()
            await acquireSlot()
            defer { releaseSlot() }
            do {
                let (translated, detectedCode) = try await callProvider(
                    provider,
                    text: text,
                    srcCode: srcCode,
                    dstCode: dstCode,
                    config: cfg
                )
                let cleaned = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else {
                    throw CompatTranslationError.allProvidersFailed("\(provider): empty output")
                }
                recordSuccess(provider)
                let srcResolved = detectedCode ?? srcCode ?? (_compatDetectLanguage(for: text).map(_compatCanonicalLanguageCode) ?? "en")
                return CompatTranslationSession.Response(
                    sourceLanguage: Locale.Language(identifier: srcResolved),
                    targetLanguage: Locale.Language(identifier: dstCode),
                    sourceText: text,
                    targetText: cleaned
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                recordFailure(provider)
                errors.append("\(provider): \(error.localizedDescription)")
            }
        }
        throw CompatTranslationError.allProvidersFailed(errors.joined(separator: " | "))
    }

    private func callProvider(
        _ provider: String,
        text: String,
        srcCode: String?,
        dstCode: String,
        config: UserConfig?
    ) async throws -> (String, String?) {
        switch provider {
        case "bing_cn", "bing":
            return try await translateWithBing(text: text, srcCode: srcCode, dstCode: dstCode)
        case "google_gtx":
            return try await translateWithGoogleGTX(text: text, srcCode: srcCode, dstCode: dstCode)
        case "google_chrome":
            return try await translateWithGoogleChrome(text: text, srcCode: srcCode, dstCode: dstCode)
        case "mymemory":
            return try await translateWithMyMemory(text: text, srcCode: srcCode, dstCode: dstCode)
        case "libretranslate":
            return try await translateWithLibreTranslate(text: text, srcCode: srcCode, dstCode: dstCode, config: config)
        case "deeplx":
            return try await translateWithDeepLX(text: text, srcCode: srcCode, dstCode: dstCode, config: config)
        default:
            throw CompatTranslationError.allProvidersFailed("unknown provider \(provider)")
        }
    }

    // ------------------------------------------------------------------------
    // Bing Web Translator v3 (国内直连友好，自动抓取并缓存 IG/Token)
    // ------------------------------------------------------------------------
    private func getBingToken(forceRefresh: Bool = false) async throws -> BingToken {
        let now = Date()
        if !forceRefresh, let tok = bingToken, tok.expiresAt > now {
            return tok
        }
        if !forceRefresh, let existing = inFlightBingTask {
            return try await existing.value
        }
        let task = Task<BingToken, Error> {
            try await self.fetchBingTokenFromNetwork()
        }
        inFlightBingTask = task
        do {
            let tok = try await task.value
            inFlightBingTask = nil
            bingToken = tok
            return tok
        } catch {
            inFlightBingTask = nil
            throw error
        }
    }

    private func fetchBingTokenFromNetwork() async throws -> BingToken {
        let igRegex = try NSRegularExpression(pattern: "IG:\"([A-Za-z0-9]+)\"", options: [])
        let apRegex = try NSRegularExpression(pattern: "params_AbusePreventionHelper\\s*=\\s*\\[([0-9]+),\"([^\"]+)\"", options: [])

        var lastErr = "unreachable"
        for host in ["https://cn.bing.com", "https://www.bing.com"] {
            guard let url = URL(string: "\(host)/translator") else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5.5)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let html = String(data: data, encoding: .utf8) else {
                    lastErr = "\(host) HTTP invalid"
                    continue
                }
                let ns = html as NSString
                let full = NSRange(location: 0, length: ns.length)
                guard let mIG = igRegex.firstMatch(in: html, options: [], range: full),
                      let mAP = apRegex.firstMatch(in: html, options: [], range: full) else {
                    lastErr = "\(host) token not matched"
                    continue
                }
                let ig = ns.substring(with: mIG.range(at: 1))
                let key = ns.substring(with: mAP.range(at: 1))
                let tok = ns.substring(with: mAP.range(at: 2))
                return BingToken(
                    host: host,
                    ig: ig,
                    key: key,
                    token: tok,
                    expiresAt: Date().addingTimeInterval(40 * 60)
                )
            } catch {
                lastErr = error.localizedDescription
            }
        }
        throw CompatTranslationError.allProvidersFailed("bing token: \(lastErr)")
    }

    private func translateWithBing(text: String, srcCode: String?, dstCode: String) async throws -> (String, String?) {
        for attempt in 0..<2 {
            let tok = try await getBingToken(forceRefresh: attempt > 0)
            guard let url = URL(string: "\(tok.host)/ttranslatev3?isVertical=1&IG=\(tok.ig)&IID=translator.5024.1") else {
                continue
            }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5.5)
            req.httpMethod = "POST"
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue("\(tok.host)/translator", forHTTPHeaderField: "Referer")
            req.httpBody = _compatFormURLEncode([
                ("fromLang", _compatBingLangCode(srcCode)),
                ("to", _compatBingLangCode(dstCode)),
                ("text", text),
                ("token", tok.token),
                ("key", tok.key),
            ])

            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                bingToken = nil
                continue
            }
            if http.statusCode != 200 {
                bingToken = nil
                if attempt == 0 { continue }
                throw CompatTranslationError.allProvidersFailed("HTTP \(http.statusCode)")
            }
            if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               let first = arr.first,
               let translations = first["translations"] as? [[String: Any]],
               let firstTrans = translations.first,
               let outText = firstTrans["text"] as? String {
                let detected = (first["detectedLanguage"] as? [String: Any])?["language"] as? String
                return (outText, detected)
            }
            bingToken = nil
        }
        throw CompatTranslationError.allProvidersFailed("bing invalid json")
    }

    // ------------------------------------------------------------------------
    // Google Translate GTX (代理环境下极快、高准确率)
    // ------------------------------------------------------------------------
    private func translateWithGoogleGTX(text: String, srcCode: String?, dstCode: String) async throws -> (String, String?) {
        let sl = _compatGoogleLangCode(srcCode)
        let tl = _compatGoogleLangCode(dstCode)
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/single?client=gtx&sl=\(sl)&tl=\(tl)&dt=t") else {
            throw CompatTranslationError.allProvidersFailed("bad google_gtx url")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = _compatFormURLEncode([("q", text)])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw CompatTranslationError.allProvidersFailed("google_gtx bad status")
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw CompatTranslationError.allProvidersFailed("google_gtx invalid json")
        }
        var out = ""
        for item in segments {
            if let tuple = item as? [Any], let piece = tuple.first as? String {
                out += piece
            }
        }
        let detected = root.count > 2 ? (root[2] as? String) : nil
        return (out, detected)
    }

    // ------------------------------------------------------------------------
    // Google Translate Dict-Chrome 节点
    // ------------------------------------------------------------------------
    private func translateWithGoogleChrome(text: String, srcCode: String?, dstCode: String) async throws -> (String, String?) {
        let sl = _compatGoogleLangCode(srcCode)
        let tl = _compatGoogleLangCode(dstCode)
        guard let url = URL(string: "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=\(sl)&tl=\(tl)") else {
            throw CompatTranslationError.allProvidersFailed("bad google_chrome url")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = _compatFormURLEncode([("q", text)])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw CompatTranslationError.allProvidersFailed("google_chrome bad status")
        }
        let obj = try JSONSerialization.jsonObject(with: data)
        if let strArr = obj as? [String], let first = strArr.first {
            return (first, srcCode)
        }
        if let nested = obj as? [[Any]], let firstRow = nested.first, let trans = firstRow.first as? String {
            let det = firstRow.count > 1 ? (firstRow[1] as? String) : nil
            return (trans, det)
        }
        throw CompatTranslationError.allProvidersFailed("google_chrome invalid json")
    }

    // ------------------------------------------------------------------------
    // MyMemory REST API (最终兜底；自动补充本地识别的源语言)
    // ------------------------------------------------------------------------
    private func translateWithMyMemory(text: String, srcCode: String?, dstCode: String) async throws -> (String, String?) {
        let detectedLocal = srcCode ?? _compatDetectLanguage(for: text).map(_compatCanonicalLanguageCode) ?? "en"
        let sl = _compatGoogleLangCode(detectedLocal)
        let tl = _compatGoogleLangCode(dstCode)
        if sl == tl {
            return (text, detectedLocal)
        }
        let qEnc = text.addingPercentEncoding(withAllowedCharacters: _compatFormUnreserved) ?? ""
        let pairEnc = "\(sl)|\(tl)".addingPercentEncoding(withAllowedCharacters: _compatFormUnreserved) ?? "\(sl)%7C\(tl)"
        guard let url = URL(string: "https://api.mymemory.translated.net/get?q=\(qEnc)&langpair=\(pairEnc)") else {
            throw CompatTranslationError.allProvidersFailed("bad mymemory url")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.0)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["responseStatus"] as? Int) == 200,
              (json["quotaFinished"] as? Bool) != true,
              let rd = json["responseData"] as? [String: Any],
              let translated = rd["translatedText"] as? String else {
            throw CompatTranslationError.allProvidersFailed("mymemory failed")
        }
        return (_compatUnescapeHTML(translated), detectedLocal)
    }

    // ------------------------------------------------------------------------
    // 可选用户自建后端: LibreTranslate / DeepLX
    // ------------------------------------------------------------------------
    private func translateWithLibreTranslate(
        text: String,
        srcCode: String?,
        dstCode: String,
        config: UserConfig?
    ) async throws -> (String, String?) {
        guard let rawURL = config?.libretranslate_url, let url = URL(string: rawURL) else {
            throw CompatTranslationError.allProvidersFailed("libretranslate not configured")
        }
        var body: [String: Any] = [
            "q": text,
            "source": srcCode ?? "auto",
            "target": dstCode,
            "format": "text"
        ]
        if let apiKey = config?.libretranslate_api_key, !apiKey.isEmpty {
            body["api_key"] = apiKey
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let out = json["translatedText"] as? String else {
            throw CompatTranslationError.allProvidersFailed("libretranslate failed")
        }
        return (out, srcCode)
    }

    private func translateWithDeepLX(
        text: String,
        srcCode: String?,
        dstCode: String,
        config: UserConfig?
    ) async throws -> (String, String?) {
        guard let rawURL = config?.deeplx_url, let url = URL(string: rawURL) else {
            throw CompatTranslationError.allProvidersFailed("deeplx not configured")
        }
        let body: [String: Any] = [
            "text": text,
            "source_lang": _compatDeepLLangCode(srcCode),
            "target_lang": _compatDeepLLangCode(dstCode)
        ]
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let out = json["data"] as? String else {
            throw CompatTranslationError.allProvidersFailed("deeplx failed")
        }
        return (out, srcCode)
    }
}

// ----------------------------------------------------------------------------
// 5. 拦截系统“打开系统翻译 App 设置”跳转，提示由 iOS 16 兼容引擎自动翻译
// ----------------------------------------------------------------------------
@MainActor
private final class CompatTranslateAlertState {
    static var lastUptime: TimeInterval = 0
}

@_cdecl("ios16compat_present_translation_settings_alert")
public func ios16compat_present_translation_settings_alert() {
    Task { @MainActor in
        let now = ProcessInfo.processInfo.systemUptime
        if now - CompatTranslateAlertState.lastUptime < 1.0 {
            return
        }
        CompatTranslateAlertState.lastUptime = now

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
        guard let scene = activeScene else { return }

        let win = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first
        guard var topVC = win?.rootViewController else { return }
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        if topVC is UIAlertController {
            return
        }

        let alert = UIAlertController(
            title: "iOS 16 兼容翻译引擎已就绪",
            message: "当前已自动接管系统字幕翻译接口（支持 28 种语言、多引擎容灾实时翻译），无需前往系统「翻译」App 下载离线语言包。\n\n如需自定义翻译源，可在应用「文件」目录放置 CompatTranslation.json。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "知道了", style: .default, handler: nil))
        topVC.present(alert, animated: true, completion: nil)
    }
}
