import UIKit

/// Made-up library, songs and a playing song, for screenshots in the iPhone
/// Simulator (CI's "Screens" workflow). On only when the app is started with
/// `-demo`; nothing here touches Spotify or the network.
enum Demo {
    /// A made-up account, so tests can check Settings keeps it hidden.
    static let account = "demo-account-7f3k9q"

    /// Where demo songs are saved ("liked" or a playlist id), for tests.
    static var saved: [String: Set<String>] = [:]
    static func store(_ uri: String, in list: String, _ on: Bool) {
        if on { saved[list, default: []].insert(uri) } else { saved[list]?.remove(uri) }
    }

    static let on = ProcessInfo.processInfo.arguments.contains("-demo")

    /// With `-demoFresh`: the look a new install has, whatever theme the test
    /// before this one left on.
    static func startFresh() {
        guard on, ProcessInfo.processInfo.arguments.contains("-demoFresh") else { return }
        for key in ["theme", "appearance", "customThemes", "newThemeEditor"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// A bright picture for an artist's page, with `-demoPhoto`.
    static let photo: String? = {
        guard ProcessInfo.processInfo.arguments.contains("-demoPhoto") else { return nil }
        let size = CGSize(width: 600, height: 600)
        let data = UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor(red: 0.95, green: 0.55, blue: 0.2, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-photo.png")
        try? data.write(to: url)
        return url.absoluteString
    }()

    /// Stands in for the photo picker, with `-demoPicture`.
    static var picture: Data? {
        guard on, ProcessInfo.processInfo.arguments.contains("-demoPicture") else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1600)).image { context in
            let colours = [UIColor.systemTeal.cgColor, UIColor.systemIndigo.cgColor, UIColor.systemOrange.cgColor] as CFArray
            guard let blend = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 0.5, 1]) else { return }
            context.cgContext.drawLinearGradient(blend, start: .zero, end: CGPoint(x: 900, y: 1600), options: [])
            UIColor.white.withAlphaComponent(0.8).setFill()
            for n in 0..<7 { context.cgContext.fillEllipse(in: CGRect(x: 90 + n * 110, y: 130 + n * 210, width: 120, height: 120)) }
        }.jpegData(compressionQuality: 0.9)
    }

    /// A picture of our own on every song, with `-demoArt`: sun over hills.
    static let art: String? = {
        guard ProcessInfo.processInfo.arguments.contains("-demoArt") else { return nil }
        let size = CGSize(width: 600, height: 600)
        let data = UIGraphicsImageRenderer(size: size).pngData { context in
            let c = context.cgContext
            let sky = [UIColor(red: 0.16, green: 0.1, blue: 0.4, alpha: 1).cgColor, UIColor(red: 0.95, green: 0.4, blue: 0.5, alpha: 1).cgColor]
            if let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sky as CFArray, locations: [0, 1]) {
                c.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 0, y: 420), options: .drawsAfterEndLocation)
            }
            UIColor(red: 1, green: 0.86, blue: 0.5, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 200, y: 190, width: 200, height: 200))
            for (x, y, shade) in [(-160.0, 330.0, 0.3), (180.0, 380.0, 0.2), (-60.0, 460.0, 0.12)] {
                UIColor(red: shade, green: shade * 0.6, blue: shade * 1.8, alpha: 1).setFill()
                c.fillEllipse(in: CGRect(x: x, y: y, width: 640, height: 420))
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-art.png")
        try? data.write(to: url)
        return url.absoluteString
    }()

    static func tracks(_ prefix: String, count: Int) -> [Track] {
        (1...count).map { n in
            Track(uri: "spotify:track:demo\(prefix)\(n)", name: "\(prefix) song \(n) with a fairly long title",
                  artists: n % 3 == 0 ? "Artist \(n % 7), Featured Artist" : "Artist \(n % 7)",
                  album: "Album \(n % 5)", durationMs: 150_000 + n * 3_100, cover: art,
                  albumId: "demoalbum\(n % 5)", artistId: "demoartist\(n % 7)",
                  explicit: n % 4 == 1 ? true : nil, disc: prefix.hasPrefix("Album") ? (n > 8 ? 2 : 1) : nil)
        }
    }

    static var playlists: [MusicItem] {
        var list = (1...30).map { n in
            MusicItem(id: "demolist\(n)", kind: .playlist, name: "Playlist \(n)", subtitle: "Playlist · Demo user", cover: nil,
                      ownerId: "demo", collaborative: false, count: n * 7)
        }
        // The last row: screenshots check it can be scrolled clear and tapped.
        list.append(MusicItem(id: "demolast", kind: .playlist, name: "Last playlist", subtitle: "Playlist · Demo user", cover: nil,
                              ownerId: "demo", collaborative: false))
        return list
    }

    static var albums: [MusicItem] {
        (1...12).map { MusicItem(id: "demoalbum\($0)", kind: .album, name: "Album \($0)", subtitle: "Album · Artist \($0)", cover: nil) }
    }

    static var artists: [MusicItem] {
        (1...12).map { MusicItem(id: "demoartist\($0)", kind: .artist, name: "Artist \($0)", subtitle: "Artist", cover: nil) }
    }

    static var search: SearchResults {
        var result = SearchResults()
        result.tracks = tracks("Found", count: 10)
        result.albums = Array(albums.prefix(6))
        result.artists = Array(artists.prefix(6))
        result.playlists = Array(playlists.prefix(6))
        return result
    }

    /// A made-up loudness shape for the screenshots: quiet intro, verses, louder choruses.
    static let waveform: [UInt8] = (0..<100).map { i in
        let x = Double(i)
        let song = 0.55 + 0.25 * sin(x / 9) + 0.15 * sin(x * 1.7) + (i % 30 > 18 ? 0.2 : 0)
        let intro = min(1, x / 8)
        return UInt8(max(20, min(255, song * intro * 230)))
    }
}
