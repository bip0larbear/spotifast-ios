import AppIntents

/// What Siri knows about a song it may be asked for.
struct SongEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Song"
    static let defaultQuery = SongQuery()

    let id: String
    let name: String
    let artist: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(artist)")
    }

    init(_ track: Track) {
        id = track.uri
        name = track.name
        artist = track.artists
        SongCache.tracks[track.uri] = track
    }
}

/// Songs Siri has seen, so a spoken choice turns back into a playable song.
enum SongCache {
    static var tracks: [String: Track] = [:]
}

struct SongQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [SongEntity] {
        identifiers.compactMap { SongCache.tracks[$0] }.map(SongEntity.init)
    }

    /// "Put <name> next": searches Spotify for what was said.
    func entities(matching string: String) async throws -> [SongEntity] {
        let api = await MainActor.run { SpotifyAPI.current ?? SpotifyAPI(auth: SpotifyAuth()) }
        let found = try await api.search(string).tracks
        return found.prefix(8).map(SongEntity.init)
    }

    /// Songs Siri can hear in a single sentence: what is queued and played lately.
    func suggestedEntities() async throws -> [SongEntity] {
        let tracks: [Track] = await MainActor.run {
            let queued = AppModel.current?.queue ?? []
            let recent = Library.current?.recent ?? []
            var seen = Set<String>()
            return (queued + recent).filter { seen.insert($0.uri).inserted }
        }
        return tracks.prefix(60).map(SongEntity.init)
    }
}

enum SongPlacement { case now, next, last }

@MainActor
private func place(_ song: SongEntity, _ placement: SongPlacement, speed: Double?, reverb: OnOff?) -> String {
    guard let model = AppModel.current else { return "Open Spotifast once first, then ask again." }
    guard let track = SongCache.tracks[song.id] else { return "I couldn't find that song." }
    model.pinSpeed(for: track.uri, speed: speed, reverb: reverb.map { $0 == .on })
    let extras = [speed.map { String(format: "%g×", $0) }, reverb.map { $0 == .on ? "reverb" : nil } ?? nil].compactMap { $0 }
    let suffix = extras.isEmpty ? "" : " at " + extras.joined(separator: " with ")
    switch placement {
    case .now:
        model.play(tracks: [track])
        return "Playing \(track.name)\(suffix)."
    case .next, .last:
        if model.queue.isEmpty {
            model.stageWithoutPlaying(track)
            return "\(track.name) is ready\(suffix). I didn't start it."
        }
        if placement == .next { model.playNext(track) } else { model.addToQueue(track) }
        return placement == .next ? "\(track.name) plays next\(suffix)." : "Added \(track.name) to the queue\(suffix)."
    }
}

struct PlaySongNextIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a song next"
    static let description = IntentDescription("Puts a song next in the queue without starting it. Speed and reverb apply when it plays.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Song") var song: SongEntity
    @Parameter(title: "Speed") var speed: Double?
    @Parameter(title: "Reverb") var reverb: OnOff?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: place(song, .next, speed: speed, reverb: reverb)))
    }
}

struct QueueSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a song to the queue"
    static let description = IntentDescription("Adds a song to the end of the queue without starting it.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Song") var song: SongEntity
    @Parameter(title: "Speed") var speed: Double?
    @Parameter(title: "Reverb") var reverb: OnOff?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: place(song, .last, speed: speed, reverb: reverb)))
    }
}

struct PlaySongNowIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a song now"
    static let description = IntentDescription("Starts a song right away.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Song") var song: SongEntity
    @Parameter(title: "Speed") var speed: Double?
    @Parameter(title: "Reverb") var reverb: OnOff?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: place(song, .now, speed: speed, reverb: reverb)))
    }
}
