import AVFoundation
import Foundation
import MediaPlayer
import MusicKit
import SwiftUI

// ============================================================================
// Rex 1.3.9 在 iOS 15 上新增需要的接口
// ============================================================================

// ----------------------------------------------------------------------------
// 1. Swift.DurationProtocol / Duration.UnitsFormatStyle
// ----------------------------------------------------------------------------
public protocol CompatDurationProtocol: Comparable, Sendable {
    static func / (lhs: Self, rhs: Int) -> Self
}

extension CompatDuration: CompatDurationProtocol {
    public static func / (lhs: CompatDuration, rhs: Int) -> CompatDuration {
        precondition(rhs != 0, "Division by zero")
        let negative = (lhs._high < 0) != (rhs < 0)
        var high = UInt64(bitPattern: lhs._high)
        var low = lhs._low
        if lhs._high < 0 {
            low = ~low &+ 1
            high = ~high &+ (low == 0 ? 1 : 0)
        }
        let d = UInt64(rhs.magnitude)
        let (qHigh, rHigh) = high.quotientAndRemainder(dividingBy: d)
        var qLow = d.dividingFullWidth((high: rHigh, low: low)).quotient
        var outHigh = qHigh
        if negative {
            qLow = ~qLow &+ 1
            outHigh = ~outHigh &+ (qLow == 0 ? 1 : 0)
        }
        return CompatDuration(_high: Int64(bitPattern: outHigh), low: qLow)
    }

    public struct CompatUnitsFormatStyle: FormatStyle, Sendable {
        public typealias FormatInput = CompatDuration
        public typealias FormatOutput = String

        public struct CompatUnit: Codable, Hashable, Sendable {
            internal let seconds: Double
            public static var minutes: CompatUnit { CompatUnit(seconds: 60) }
        }

        public struct CompatUnitWidth: Codable, Hashable, Sendable {
            internal let raw: Int
            public static var wide: CompatUnitWidth { CompatUnitWidth(raw: 0) }
        }

        public struct CompatZeroValueUnitsDisplayStrategy: Codable, Hashable, Sendable {
            internal let length: Int
            public static var hide: CompatZeroValueUnitsDisplayStrategy { .init(length: 0) }
        }

        public struct CompatFractionalPartDisplayStrategy: Codable, Hashable, Sendable {
            internal let length: Int
            public static var hide: CompatFractionalPartDisplayStrategy { .init(length: 0) }
        }

        internal var units: Set<CompatUnit>
        internal var width: CompatUnitWidth
        internal var maximumUnitCount: Int?
        internal var locale: Locale = .autoupdatingCurrent

        public func locale(_ locale: Locale) -> CompatUnitsFormatStyle {
            var copy = self
            copy.locale = locale
            return copy
        }

        public func format(_ value: CompatDuration) -> String {
            let c = value.components
            let total = Double(c.seconds) + Double(c.attoseconds) / 1e18
            var flags: NSCalendar.Unit = []
            for unit in units {
                switch unit.seconds {
                case 604_800: flags.insert(.weekOfMonth)
                case 86_400: flags.insert(.day)
                case 3_600: flags.insert(.hour)
                case 1: flags.insert(.second)
                default: flags.insert(.minute)
                }
            }
            if flags.isEmpty { flags = [.minute] }
            let smallest = units.map(\.seconds).min() ?? 60
            let formatter = DateComponentsFormatter()
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            formatter.calendar = calendar
            formatter.unitsStyle = width.raw == 0 ? .full : .abbreviated
            formatter.allowedUnits = flags
            formatter.zeroFormattingBehavior = .dropAll
            formatter.maximumUnitCount = maximumUnitCount ?? 0
            // 不显示小数时，系统取整到最小单位（恰好一半时取偶数）
            let rounded = (total / smallest).rounded(.toNearestOrEven) * smallest
            return formatter.string(from: rounded) ?? ""
        }
    }

    public func formatted<S: FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == CompatDuration {
        style.format(self)
    }
}

extension FormatStyle where Self == CompatDuration.CompatUnitsFormatStyle {
    public static func _c_units(
        allowed units: Set<CompatDuration.CompatUnitsFormatStyle.CompatUnit>,
        width: CompatDuration.CompatUnitsFormatStyle.CompatUnitWidth,
        maximumUnitCount: Int?,
        zeroValueUnits: CompatDuration.CompatUnitsFormatStyle.CompatZeroValueUnitsDisplayStrategy,
        valueLength: Int?,
        fractionalPart: CompatDuration.CompatUnitsFormatStyle.CompatFractionalPartDisplayStrategy
    ) -> CompatDuration.CompatUnitsFormatStyle {
        CompatDuration.CompatUnitsFormatStyle(units: units, width: width, maximumUnitCount: maximumUnitCount)
    }
}

/// ICU 的 ISO 639-2 三字母代码（如 zh -> zho）；取不到时返回 nil，由调用方保留原代码
func compatISO3Language(_ code: String) -> String? {
    typealias Fn = @convention(c) (UnsafePointer<CChar>) -> UnsafePointer<CChar>?
    guard let handle = dlopen("/usr/lib/libicucore.A.dylib", RTLD_LAZY),
          let symbol = dlsym(handle, "uloc_getISO3Language") else { return nil }
    guard let result = unsafeBitCast(symbol, to: Fn.self)(code) else { return nil }
    let text = String(cString: result)
    return text.isEmpty ? nil : text
}

// ----------------------------------------------------------------------------
// 2. Grid / GridRow（字段与系统 @frozen 布局一致，应用会内联构造）
// ----------------------------------------------------------------------------
private struct CompatGridSpacingKey: EnvironmentKey {
    static var defaultValue: CGFloat? { nil }
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

extension EnvironmentValues {
    var compatGridSpacing: CGFloat? {
        get { self[CompatGridSpacingKey.self] }
        set { self[CompatGridSpacingKey.self] = newValue }
    }
}

@frozen
public struct CompatGridLayout: _VariadicView.UnaryViewRoot {
    public var alignment: Alignment
    public var horizontalSpacing: CGFloat?
    public var verticalSpacing: CGFloat?

    public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil) {
        self.alignment = alignment
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public func body(children: _VariadicView.Children) -> some View {
        VStack(alignment: alignment.horizontal, spacing: verticalSpacing) { children }
            .environment(\.compatGridSpacing, horizontalSpacing)
    }
}

@frozen
public struct CompatGrid<Content: View>: View {
    public var _tree: _VariadicView.Tree<CompatGridLayout, Content>

    public init(
        alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        _tree = _VariadicView.Tree(
            CompatGridLayout(alignment: alignment, horizontalSpacing: horizontalSpacing, verticalSpacing: verticalSpacing),
            content: content)
    }

    public var body: some View { _tree }
}

/// 一行内各格等宽，从而使各行的列对齐
struct CompatGridRowRoot: _VariadicView.UnaryViewRoot {
    let alignment: VerticalAlignment
    let spacing: CGFloat?

    func body(children: _VariadicView.Children) -> some View {
        HStack(alignment: alignment, spacing: spacing) {
            ForEach(children) { child in child.frame(maxWidth: .infinity) }
        }
    }
}

struct CompatGridRowBody<Content: View>: View {
    let alignment: VerticalAlignment
    let content: Content
    @Environment(\.compatGridSpacing) private var spacing

    var body: some View {
        _VariadicView.Tree(CompatGridRowRoot(alignment: alignment, spacing: spacing)) { content }
    }
}

@frozen
public struct CompatGridRow<Content: View>: View {
    public var alignment: VerticalAlignment?
    public var content: Content

    public init(alignment: VerticalAlignment? = nil, @ViewBuilder content: () -> Content) {
        self.alignment = alignment
        self.content = content()
    }

    public var body: some View {
        CompatGridRowBody(alignment: alignment ?? .center, content: content)
    }
}

// ----------------------------------------------------------------------------
// 3. NavigationLink(value:label:)
//    EmptyView 与 Never 都不占空间，两种链接布局相同；点击只改导航路径，从不展示占位目标
// ----------------------------------------------------------------------------
extension NavigationLink where Destination == Never {
    public init<P: Decodable & Encodable & Hashable>(_c_value value: P?, @ViewBuilder label: () -> Label) {
        let tap = Binding<Bool>(
            get: { false },
            set: { active in
                guard active, let value = value else { return }
                CompatNavigationRegistry.current?.push(AnyHashable(value))
            }
        )
        let link = NavigationLink<Label, EmptyView>(isActive: tap, destination: { EmptyView() }, label: label)
        self = unsafeBitCast(link, to: NavigationLink<Label, Never>.self)
    }
}

// ----------------------------------------------------------------------------
// 4. 仅对小组件或常亮显示有意义的环境值与修饰
// ----------------------------------------------------------------------------
private struct CompatLuminanceReducedKey: EnvironmentKey {
    static var defaultValue: Bool { false }
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

public struct CompatWidgetRenderingMode: Equatable {
    internal let raw: Int
    public static var fullColor: CompatWidgetRenderingMode { CompatWidgetRenderingMode(raw: 0) }
    public static func == (lhs: CompatWidgetRenderingMode, rhs: CompatWidgetRenderingMode) -> Bool {
        lhs.raw == rhs.raw
    }
}

private struct CompatWidgetRenderingModeKey: EnvironmentKey {
    static var defaultValue: CompatWidgetRenderingMode { .fullColor }
    // iOS 15/16 没有 _valuesEqual 的默认实现（新系统才加），用默认实现会落进缺失兜底而中止
    static func _valuesEqual(_ lhs: Value, _ rhs: Value) -> Bool { lhs == rhs }
}

extension EnvironmentValues {
    public var _c_isLuminanceReduced: Bool {
        get { self[CompatLuminanceReducedKey.self] }
        set { self[CompatLuminanceReducedKey.self] = newValue }
    }

    public var _c_widgetRenderingMode: CompatWidgetRenderingMode {
        get { self[CompatWidgetRenderingModeKey.self] }
        set { self[CompatWidgetRenderingModeKey.self] = newValue }
    }
}

public struct CompatContainerBackgroundPlacement: Equatable, Hashable, Sendable {
    public init() {}
    public static var widget: CompatContainerBackgroundPlacement { CompatContainerBackgroundPlacement() }
}

extension View {
    public func _c_widgetAccentable(_ accentable: Bool) -> some View {
        self
    }

    public func _c_containerBackground<V: View>(
        for container: CompatContainerBackgroundPlacement,
        alignment: Alignment = .center,
        @ViewBuilder content: () -> V
    ) -> some View {
        self.background(alignment: alignment, content: content)
    }

    public func _c_containerBackground<S: ShapeStyle>(
        _ style: S,
        for container: CompatContainerBackgroundPlacement
    ) -> some View {
        self.background(style)
    }
}

// ----------------------------------------------------------------------------
// 5. MusicKit：Playlist.entries（iOS 16）用 iOS 15 的 tracks 提供
// ----------------------------------------------------------------------------
extension Playlist {
    public struct CompatEntry: MusicItem, Equatable, Hashable, Identifiable, Codable, Sendable {
        public enum CompatItem: Equatable, Hashable, Sendable {
            case musicVideo(MusicVideo)
            case song(Song)
        }

        internal let track: Track
        internal init(track: Track) { self.track = track }

        public var id: MusicItemID { track.id }
        public var item: CompatItem? {
            switch track {
            case .song(let song): return .song(song)
            case .musicVideo(let video): return .musicVideo(video)
            @unknown default: return nil
            }
        }
    }

    public var _c_entries: MusicItemCollection<CompatEntry>? {
        tracks.map { MusicItemCollection($0.map { CompatEntry(track: $0) }) }
    }
}

extension PartialMusicProperty where Root == Playlist {
    /// 交给 Playlist.with(_:) 时实际请求曲目，与上面的 entries 对应
    public static var _c_entries: MusicRelationshipProperty<Playlist, Playlist.CompatEntry> {
        let tracks: MusicRelationshipProperty<Playlist, Track> = PartialMusicAsyncProperty<Playlist>.tracks
        return unsafeBitCast(tracks, to: MusicRelationshipProperty<Playlist, Playlist.CompatEntry>.self)
    }
}

// 由 core_shims.S 中的 ...tcfc 入口调用（参数为 +1 所有权，返回 +1 对象）
@_silgen_name("noctracompat_music_queue_album")
public func noctracompat_music_queue_album(_ album: __owned Album, _ track: __owned Track) -> ApplicationMusicPlayer.Queue {
    if let tracks = album.tracks, let start = tracks.first(where: { $0.id == track.id }) {
        return ApplicationMusicPlayer.Queue(for: tracks, startingAt: start)
    }
    return ApplicationMusicPlayer.Queue(for: [track], startingAt: track)
}

@_silgen_name("noctracompat_music_queue_playlist")
public func noctracompat_music_queue_playlist(_ playlist: __owned Playlist, _ entry: __owned Playlist.CompatEntry) -> ApplicationMusicPlayer.Queue {
    if let tracks = playlist.tracks, let start = tracks.first(where: { $0.id == entry.id }) {
        return ApplicationMusicPlayer.Queue(for: tracks, startingAt: start)
    }
    return ApplicationMusicPlayer.Queue(for: [entry.track], startingAt: entry.track)
}

// ----------------------------------------------------------------------------
// 6. MPNowPlayingSession（iOS 16）-> 共享的锁屏信息与遥控中心
// ----------------------------------------------------------------------------
@objc(MPNowPlayingSession)
public final class CompatMPNowPlayingSession: NSObject {
    @objc public private(set) var players: [AVPlayer]
    @objc public weak var delegate: AnyObject?
    @objc public var automaticallyPublishesNowPlayingInfo = false
    @objc public var nowPlayingInfoCenter: MPNowPlayingInfoCenter { .default() }
    @objc public var remoteCommandCenter: MPRemoteCommandCenter { .shared() }
    @objc public var canBecomeActive: Bool { true }
    @objc public var active: Bool { @objc(isActive) get { true } }

    @objc(initWithPlayers:)
    public init(players: [AVPlayer]) {
        self.players = players
        super.init()
    }

    @objc(becomeActiveIfPossibleWithCompletion:)
    public func becomeActiveIfPossible(completion: ((Bool) -> Void)?) {
        completion?(true)
    }

    @objc(addPlayer:)
    public func addPlayer(_ player: AVPlayer) { players.append(player) }

    @objc(removePlayer:)
    public func removePlayer(_ player: AVPlayer) { players.removeAll { $0 === player } }
}
