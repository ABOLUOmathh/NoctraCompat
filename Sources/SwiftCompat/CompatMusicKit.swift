import Foundation
import MusicKit

// ----------------------------------------------------------------------------
// ApplicationMusicPlayer.Queue 的两个 iOS 16.4+ 初始化方法：
//   init(album:startingAt:) / init(playlist:startingAt:)
// iOS 16.0~16.3 用 iOS 15 起就有的 init(for:startingAt:) 还原同样的播放顺序。
// 由 core_shims.S 中的 ...tcfc 入口调用（参数为 +1 所有权，返回 +1 对象）。
// ----------------------------------------------------------------------------
@_silgen_name("noctracompat_music_queue_album")
public func noctracompat_music_queue_album(_ album: __owned Album, _ track: __owned Track) -> ApplicationMusicPlayer.Queue {
    if let tracks = album.tracks, let start = tracks.first(where: { $0.id == track.id }) {
        return ApplicationMusicPlayer.Queue(for: tracks, startingAt: start)
    }
    // 专辑未带曲目列表时，至少播放用户点的那一首
    return ApplicationMusicPlayer.Queue(for: [track], startingAt: track)
}

@_silgen_name("noctracompat_music_queue_playlist")
public func noctracompat_music_queue_playlist(_ playlist: __owned Playlist, _ entry: __owned Playlist.Entry) -> ApplicationMusicPlayer.Queue {
    if let entries = playlist.entries, let start = entries.first(where: { $0.id == entry.id }) {
        return ApplicationMusicPlayer.Queue(for: entries, startingAt: start)
    }
    return ApplicationMusicPlayer.Queue(for: [entry], startingAt: entry)
}
