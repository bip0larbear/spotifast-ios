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

    /// Any theme with the player that grows, with `-demoGrow`, and the bar that shrinks, with `-demoFold`.
    static let grows = on && ProcessInfo.processInfo.arguments.contains("-demoGrow")
    static let credits = #"{"roleCredits":[{"roleTitle":"Performers","artists":[{"name":"Artist 1","uri":"spotify:artist:demoartist1","subroles":["main artist"]},{"name":"Guest Player","subroles":["bass","drums"]}]},{"roleTitle":"Writers","artists":[{"name":"Some Writer","subroles":["composer","lyricist"]}]},{"roleTitle":"Producers","artists":[{"name":"Some Producer","subroles":["producer"]}]}],"sourceNames":["Demo label"]}"#
    /// The round play button without its colored glow, for the judges' pictures.
    static let flatPlay = on && ProcessInfo.processInfo.arguments.contains("-demoFlatPlay")
    static let folds = on && ProcessInfo.processInfo.arguments.contains("-demoFold")

    /// With `-demoFresh`: the look a new install has, whatever theme the test
    /// before this one left on.
    static func startFresh() {
        guard on, ProcessInfo.processInfo.arguments.contains("-demoFresh") else { return }
        for key in ["theme", "appearance", "customThemes", "newThemeEditor", "easyThemeMaker", SongsAside.key] { UserDefaults.standard.removeObject(forKey: key) }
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

    /// Stands in for the photo picker, with `-demoPicture`: a dog in a room at night, drawn here.
    static var picture: Data? {
        guard drawsPhoto else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1600)).image { context in
            let c = context.cgContext
            func glow(_ colours: [UIColor], _ middle: CGPoint, _ far: CGFloat) {
                guard let blend = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours.map(\.cgColor) as CFArray, locations: nil) else { return }
                c.drawRadialGradient(blend, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: far, options: .drawsAfterEndLocation)
            }
            glow([UIColor(red: 0.72, green: 0.45, blue: 0.24, alpha: 1), UIColor(red: 0.13, green: 0.09, blue: 0.13, alpha: 1)], CGPoint(x: 170, y: 330), 1200)
            // A lamp, a window at night, and the sofa.
            UIColor(red: 1, green: 0.87, blue: 0.6, alpha: 1).setFill()
            c.addLines(between: [CGPoint(x: 100, y: 210), CGPoint(x: 240, y: 210), CGPoint(x: 290, y: 380), CGPoint(x: 50, y: 380)]); c.fillPath()
            UIColor(red: 0.12, green: 0.18, blue: 0.34, alpha: 1).setFill(); c.fill(CGRect(x: 600, y: 110, width: 230, height: 330))
            UIColor(red: 0.95, green: 0.93, blue: 0.8, alpha: 1).setFill(); c.fillEllipse(in: CGRect(x: 720, y: 160, width: 60, height: 60))
            UIColor(red: 0.3, green: 0.22, blue: 0.3, alpha: 1).setFill()
            c.addPath(UIBezierPath(roundedRect: CGRect(x: -60, y: 900, width: 1020, height: 800), cornerRadius: 90).cgPath); c.fillPath()
            dog(c, at: CGPoint(x: 210, y: 380), scale: 1)
        }.jpegData(compressionQuality: 0.9)
    }

    private static var drawsPhoto: Bool { on && ProcessInfo.processInfo.arguments.contains("-demoPicture") }

    /// Where its head is: finding it needs a real phone too.
    static var subject: CGRect? { drawsPhoto ? CGRect(x: 0.24, y: 0.256, width: 0.515, height: 0.2) : nil }

    /// The dog alone. A test phone can't find the subject of a photo itself.
    static var cutOut: CGImage? {
        guard drawsPhoto else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 480, height: 680), format: format).image { dog($0.cgContext, at: .zero, scale: 1) }.cgImage
    }

    /// The dog where it is in the photo, for a photo of that size.
    static func alone(in size: CGSize) -> CGImage? {
        guard drawsPhoto else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image {
            $0.cgContext.scaleBy(x: size.width / 900, y: size.height / 1600)
            dog($0.cgContext, at: CGPoint(x: 210, y: 380), scale: 1)
        }.cgImage
    }

    /// 480 wide and 680 high.
    private static func dog(_ c: CGContext, at place: CGPoint, scale: CGFloat) {
        c.saveGState()
        c.translateBy(x: place.x, y: place.y); c.scaleBy(x: scale, y: scale)
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) {
            UIColor(red: r, green: g, blue: b, alpha: 1).setFill(); c.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
        }
        oval(60, 290, 360, 390, 0.78, 0.52, 0.27); oval(145, 350, 190, 300, 0.97, 0.9, 0.78)
        oval(90, 600, 130, 78, 0.97, 0.9, 0.78); oval(260, 600, 130, 78, 0.97, 0.9, 0.78)
        oval(80, 30, 320, 320, 0.82, 0.56, 0.3)
        oval(8, 60, 120, 260, 0.45, 0.27, 0.15); oval(352, 60, 120, 260, 0.45, 0.27, 0.15)
        oval(155, 180, 170, 150, 0.98, 0.93, 0.84)
        oval(145, 130, 46, 52, 0.1, 0.07, 0.06); oval(289, 130, 46, 52, 0.1, 0.07, 0.06)
        oval(156, 138, 15, 15, 1, 1, 1); oval(300, 138, 15, 15, 1, 1, 1)
        oval(206, 190, 68, 48, 0.12, 0.08, 0.08); oval(212, 266, 56, 62, 0.93, 0.45, 0.45)
        c.restoreGState()
    }

    /// A picture of our own on every song, with `-demoArt`: sun over hills.
    static let art: String? = ProcessInfo.processInfo.arguments.contains("-demoArt") ? picture(UserDefaults.standard.string(forKey: "demoCover") ?? "") : nil

    /// A different one for each album, with `-demoMix`.
    private static let mix: [String]? = ProcessInfo.processInfo.arguments.contains("-demoMix") ? ["leaf", "", "sea", "pale", "ink"].compactMap(picture) : nil

    private static func picture(_ name: String) -> String? {
        let size = CGSize(width: 600, height: 600)
        let data = UIGraphicsImageRenderer(size: size).pngData { context in
            let c = context.cgContext
            // Harder ones for the themes that take a cover's colours: `-demoCover sea`, `ink` or `pale`.
            let other: [String: [UIColor]] = ["sea": [UIColor(red: 0.06, green: 0.29, blue: 0.3, alpha: 1), UIColor(red: 0.94, green: 0.45, blue: 0.31, alpha: 1), UIColor(red: 0.97, green: 0.89, blue: 0.77, alpha: 1)],
                                              "ink": [UIColor(white: 0.08, alpha: 1), UIColor(white: 0.93, alpha: 1), UIColor(white: 0.5, alpha: 1)],
                                              "leaf": [UIColor(red: 0.12, green: 0.3, blue: 0.17, alpha: 1), UIColor(red: 0.98, green: 0.8, blue: 0.3, alpha: 1), UIColor(red: 0.6, green: 0.8, blue: 0.42, alpha: 1)],
                                              "pale": [UIColor(red: 0.95, green: 0.92, blue: 0.86, alpha: 1), UIColor(red: 0.86, green: 0.62, blue: 0.62, alpha: 1), UIColor(red: 0.62, green: 0.71, blue: 0.79, alpha: 1)]]
            if let paint = other[name] {
                paint[0].setFill(); c.fill(CGRect(origin: .zero, size: size))
                paint[1].setFill(); c.fill(CGRect(x: 90, y: 90, width: 420, height: 210))
                paint[2].setFill(); c.fillEllipse(in: CGRect(x: 90, y: 190, width: 420, height: 320))
                paint[0].setFill(); c.fillEllipse(in: CGRect(x: 230, y: 280, width: 140, height: 140))
                return
            }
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-art\(name).png")
        try? data.write(to: url)
        return url.absoluteString
    }

    static func tracks(_ prefix: String, count: Int) -> [Track] {
        (1...count).map { n in
            Track(uri: "spotify:track:demo\(prefix)\(n)", name: "\(prefix) song \(n) with a fairly long title",
                  artists: n % 3 == 0 ? "Artist \(n % 7), Featured Artist" : "Artist \(n % 7)",
                  album: "Album \(n % 5)", durationMs: 150_000 + n * 3_100, cover: mix?[n % 5] ?? art,
                  albumId: "demoalbum\(n % 5)", artistId: "demoartist\(n % 7)",
                  explicit: n % 4 == 1 ? true : nil, disc: prefix.hasPrefix("Album") ? (n > 8 ? 2 : 1) : nil)
        }
    }

    static var playlists: [MusicItem] {
        var list = (1...30).map { n in
            MusicItem(id: "demolist\(n)", kind: .playlist, name: "Playlist \(n)", subtitle: "Playlist · Demo user", cover: mix?[n * 3 % 5],
                      ownerId: "demo", collaborative: false, count: n * 7)
        }
        // The last row: screenshots check it can be scrolled clear and tapped.
        list.append(MusicItem(id: "demolast", kind: .playlist, name: "Last playlist", subtitle: "Playlist · Demo user", cover: nil,
                              ownerId: "demo", collaborative: false))
        return list
    }

    static var albums: [MusicItem] {
        (1...12).map { MusicItem(id: "demoalbum\($0)", kind: .album, name: "Album \($0)", subtitle: "Album · Artist \($0)", cover: nil, count: 8, year: "2024", released: String(format: "2024-%02d-08", $0)) }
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
