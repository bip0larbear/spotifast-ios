import ActivityKit
import Foundation

/// What the lyrics Live Activity shows. Shared by the app, which sends it,
/// and the widgets, which draw it. Only the song, the line being sung and
/// the next one, all on this phone.
struct LyricsAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        /// Empty between lines and for songs without timed lyrics.
        var line: String
        var next: String
        var playing: Bool
    }
}
