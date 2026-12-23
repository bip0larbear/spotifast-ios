import Foundation

/// Leaving out the songs Spotify marks as explicit (Settings).
enum ExplicitRule {
    static let key = "playExplicit"
    static var saved: Bool { UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key) }

    /// The clean songs, starting at the one picked or the next clean one
    /// after it. Nil when there is none.
    static func clean(_ tracks: [Track], start: Int) -> ([Track], Int)? {
        let clean = tracks.filter { $0.explicit != true }
        guard !clean.isEmpty, tracks.indices.contains(start) else { return nil }
        let before = tracks[..<start].reduce(0) { $0 + ($1.explicit == true ? 0 : 1) }
        return (clean, before < clean.count ? before : 0)
    }
}

/// The sleep timer's end: the music goes quiet over the last 20 seconds
/// instead of stopping mid-word.
enum SleepFade {
    static let seconds = 20.0

    static func level(until end: Date?, now: Date = Date()) -> Float {
        guard let end else { return 1 }
        let left = min(1, max(0, end.timeIntervalSince(now) / seconds))
        // Ears hear loudness by ratio: squared sounds even.
        return Float(left * left)
    }
}

/// How the play queue moves, like Spotify's: a song you queued plays once and
/// is gone after, so going back lands on the playlist's song before it, not
/// on a queued song that already played. Kept apart from AppModel so it can
/// be tested on its own.
struct QueueState: Equatable {
    var tracks: [Track]
    var index: Int
    /// Songs you queued, right after the one playing.
    var userQueued: Int
    /// The one playing is a song you queued.
    var nowQueued = false

    /// A queued song that has played leaves the queue; `index` then points at
    /// the song before it, so moving on one step lands on what came next.
    private mutating func dropPlayedQueued() {
        guard nowQueued, tracks.indices.contains(index) else { nowQueued = false; return }
        tracks.remove(at: index)
        index -= 1
        nowQueued = false
    }

    /// The next song. False when there's none (and repeat is off).
    mutating func next(repeatAll: Bool) -> Bool {
        let before = self
        dropPlayedQueued()
        if index + 1 < tracks.count {
            index += 1
            if userQueued > 0 { userQueued -= 1; nowQueued = true }
            return true
        }
        if repeatAll, !tracks.isEmpty {
            index = 0
            userQueued = 0
            return true
        }
        self = before
        return false
    }

    /// The song before: a queued song playing goes away and the playlist's
    /// song before it plays. Otherwise the song left behind moves after your
    /// queued songs, so they still come next. False when there's none.
    mutating func previous() -> Bool {
        if nowQueued {
            dropPlayedQueued()
            if index < 0 { index = 0; return !tracks.isEmpty }
            // The playlist's song before the queue: put it back in front of
            // the queued songs still waiting.
            return true
        }
        guard index > 0, tracks.indices.contains(index) else { return false }
        index -= 1
        let left = tracks.remove(at: index + 1)
        tracks.insert(left, at: min(tracks.count, index + 1 + userQueued))
        return true
    }

    /// Plays a song handed over from elsewhere, keeping the rest: the nearest
    /// place it has in the queue (ahead first), or right after the song
    /// playing, as one you queued. False with nothing playing to keep.
    mutating func take(_ track: Track) -> Bool {
        guard tracks.indices.contains(index) else { return false }
        let ahead = tracks[index...].firstIndex { $0.uri == track.uri }
        if let at = ahead ?? tracks[..<index].lastIndex(where: { $0.uri == track.uri }) {
            jump(to: at)
            return true
        }
        tracks.insert(track, at: index + 1)
        userQueued += 1
        return next(repeatAll: false)
    }

    /// Jumps to a song in the queue. Queued songs skipped over are gone, as
    /// if they had played.
    mutating func jump(to target: Int) {
        guard tracks.indices.contains(target), target != index else { return }
        var target = target
        if nowQueued {
            tracks.remove(at: index)
            if target > index { target -= 1 }
            index -= 1
            nowQueued = false
        }
        if target > index {
            let skippedQueued = min(userQueued, target - index - 1)
            if skippedQueued > 0 {
                tracks.removeSubrange((index + 1)..<(index + 1 + skippedQueued))
                target -= skippedQueued
                userQueued -= skippedQueued
            }
            if userQueued > 0, target == index + 1 { userQueued -= 1; nowQueued = true }
        } else {
            userQueued = 0
        }
        index = max(0, target)
    }
}
