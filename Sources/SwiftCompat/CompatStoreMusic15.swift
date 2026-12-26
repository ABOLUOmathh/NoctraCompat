import Foundation
import StoreKit
import UIKit
import MusicKit

// ============================================================================
// StoreKit & MusicKit iOS 16.0 新增 API 兼容层（确保启动与音乐/内购查询不崩溃）
// ============================================================================

// ----------------------------------------------------------------------------
// 1. StoreKit AppTransaction / AppStore.Environment / Product.priceFormatStyle
// ----------------------------------------------------------------------------
public enum CompatAppStore {
    public struct Environment: Equatable {
        public let raw: Int
        public static var production: Environment { .init(raw: 0) }
        public static var sandbox: Environment { .init(raw: 1) }
        public static var xcode: Environment { .init(raw: 2) }
    }

    /// AppStore.requestReview(in:)（iOS 16）：iOS 14 起的 SKStoreReviewController 同名接口
    @MainActor
    public static func requestReview(in scene: UIWindowScene) {
        SKStoreReviewController.requestReview(in: scene)
    }
}

public struct CompatAppTransaction {
    public var environment: CompatAppStore.Environment { .production }

    public static var shared: VerificationResult<CompatAppTransaction> {
        get async throws {
            throw NSError(
                domain: "NoctraCompat.StoreKit",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "AppTransaction unavailable on iOS 15"]
            )
        }
    }
}

// Transaction.environment（iOS 16.0）：iOS 15 上从交易 JSON 的 "environment" 字段读取（Production/Sandbox/Xcode），
// 读不到按正式环境处理（Rex 1.3.1 用它区分测试/正式购买环境）
extension Transaction {
    public var _c_environment: CompatAppStore.Environment {
        if let obj = try? JSONSerialization.jsonObject(with: jsonRepresentation) as? [String: Any],
           let env = obj["environment"] as? String {
            switch env.lowercased() {
            case "sandbox": return .sandbox
            case "xcode": return .xcode
            default: return .production
            }
        }
        return .production
    }
}

extension Product {
    public var _c_priceFormatStyle: Decimal.FormatStyle.Currency {
        Decimal.FormatStyle.Currency(code: Locale.current.currencyCode ?? "USD")
    }
}

// ----------------------------------------------------------------------------
// 2. MusicKit iOS 16.0 新增请求/响应类型与协议遵循
// ----------------------------------------------------------------------------
public protocol CompatMusicCatalogChartRequestable: MusicItem {}
public protocol CompatMusicRecentlyPlayedRequestable: MusicItem {}
public protocol CompatMusicCatalogTopLevelResourceRequesting: MusicItem {}

public enum CompatMusicCatalogChartKind: Equatable, Hashable, Sendable {
    case mostPlayed
    case cityTop
    case dailyGlobalTop
}

public struct CompatMusicCatalogChart<MusicItemType: CompatMusicCatalogChartRequestable & Decodable>: Identifiable {
    public let id: String = ""
    public let kind: CompatMusicCatalogChartKind = .mostPlayed
    public let title: String = ""
    public let items: MusicItemCollection<MusicItemType>

    public init() {
        self.items = MusicItemCollection([])
    }
}

public struct CompatMusicCatalogChartsResponse {
    public let albumCharts: [CompatMusicCatalogChart<Album>] = []
    public let playlistCharts: [CompatMusicCatalogChart<Playlist>] = []
    public let songCharts: [CompatMusicCatalogChart<Song>] = []
    public init() {}
}

public struct CompatMusicCatalogChartsRequest {
    public var genre: Genre?
    public var kinds: [CompatMusicCatalogChartKind]
    public var limit: Int?
    public var offset: Int?

    public init(
        genre: Genre? = nil,
        kinds: [CompatMusicCatalogChartKind] = [.mostPlayed],
        types: [any CompatMusicCatalogChartRequestable.Type]
    ) {
        self.genre = genre
        self.kinds = kinds
    }

    public func response() async throws -> CompatMusicCatalogChartsResponse {
        CompatMusicCatalogChartsResponse()
    }
}

public struct CompatMusicRecentlyPlayedResponse<MusicItemType: CompatMusicRecentlyPlayedRequestable & Decodable> {
    public let items: MusicItemCollection<MusicItemType>
    public init() {
        self.items = MusicItemCollection([])
    }
}

public struct CompatMusicRecentlyPlayedRequest<MusicItemType: CompatMusicRecentlyPlayedRequestable & Decodable> {
    public var limit: Int?
    public var offset: Int?
    public init() {}

    public func response() async throws -> CompatMusicRecentlyPlayedResponse<MusicItemType> {
        CompatMusicRecentlyPlayedResponse()
    }
}

public struct CompatMusicPersonalRecommendation {
    public enum Item {
        case album(Album)
        case playlist(Playlist)
    }

    public let id: MusicItemID
    public let title: String? = nil
    public let items: MusicItemCollection<Item>
    public let albums: MusicItemCollection<Album>
    public let playlists: MusicItemCollection<Playlist>

    public init(id: MusicItemID) {
        self.id = id
        self.albums = MusicItemCollection([])
        self.playlists = MusicItemCollection([])
        self.items = MusicItemCollection([])
    }
}

extension CompatMusicPersonalRecommendation.Item: MusicItem {
    public var id: MusicItemID {
        switch self {
        case .album(let a): return a.id
        case .playlist(let p): return p.id
        }
    }
}

extension CompatMusicPersonalRecommendation: MusicItem {}

public struct CompatMusicPersonalRecommendationsResponse {
    public let recommendations: MusicItemCollection<CompatMusicPersonalRecommendation>
    public init() {
        self.recommendations = MusicItemCollection([])
    }
}

public struct CompatMusicPersonalRecommendationsRequest {
    public init() {}

    public func response() async throws -> CompatMusicPersonalRecommendationsResponse {
        CompatMusicPersonalRecommendationsResponse()
    }
}

extension Song: CompatMusicCatalogChartRequestable, CompatMusicRecentlyPlayedRequestable {}
extension Album: CompatMusicCatalogChartRequestable {}
extension Playlist: CompatMusicCatalogChartRequestable {}
extension Genre: CompatMusicCatalogTopLevelResourceRequesting {}

extension MusicCatalogResourceRequest where MusicItemType: CompatMusicCatalogTopLevelResourceRequesting {
    public init() {
        if let genreReq = MusicCatalogResourceRequest<Genre>(matching: \.id, memberOf: []) as? Self {
            self = genreReq
            return
        }
        fatalError("Unsupported MusicCatalogTopLevelResourceRequesting type")
    }
}
