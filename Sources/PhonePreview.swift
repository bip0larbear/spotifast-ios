import SwiftUI
import UIKit

/// The app's own screens, drawn small in a theme that isn't in use yet: the
/// real Now Playing, Library, album page and Home, with the song playing
/// now. Not a drawing of them, so a theme can't look one way here and
/// another way in use.

private struct PreviewingKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True inside the theme editor's small screens: nothing there asks
    /// Spotify for anything or changes the screen around it.
    var previewing: Bool {
        get { self[PreviewingKey.self] }
        set { self[PreviewingKey.self] = newValue }
    }
}

/// The screens the editor can show the theme on.
enum CanvasScreen: String, CaseIterable, Identifiable {
    case nowPlaying, library, album, home
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nowPlaying: "Playing"
        case .library: "Library"
        case .album: "Album"
        case .home: "Home"
        }
    }
}

// MARK: Parts that can be touched

extension View {
    /// Names a part of a real screen, so the editor can find it in its
    /// preview and open the tools for it. Does nothing outside the editor.
    func editorPart(_ tool: EditorTool, _ id: String) -> some View { modifier(EditorPartMark(tool: tool, id: id)) }
}

private struct EditorPartMark: ViewModifier {
    @Environment(\.previewing) private var previewing
    let tool: EditorTool
    let id: String
    func body(content: Content) -> some View {
        if previewing { content.background(PartMarker(tool: tool, id: id)) } else { content }
    }
}

private struct PartMarker: UIViewRepresentable {
    let tool: EditorTool
    let id: String
    func makeUIView(context: Context) -> PartMarkerView { PartMarkerView(tool: tool, id: id) }
    func updateUIView(_ view: PartMarkerView, context: Context) { view.tool = tool; view.id = id }
}

/// An empty view the size of a part; UIKit can say where it is through
/// scaling and navigation pages alike.
final class PartMarkerView: UIView {
    var tool: EditorTool
    var id: String
    init(tool: EditorTool, id: String) {
        self.tool = tool
        self.id = id
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { nil }
}

/// A part and where it is in the preview.
struct PreviewPart: Equatable {
    /// The space the cover can be moved in; not a part to touch.
    static let coverRoom = "cover-room"
    let tool: EditorTool
    let id: String
    let frame: CGRect

    /// What can be touched: parts inside the picture and not under the bars
    /// at its foot, the biggest first so a smaller part lies on top.
    static func reachable(_ parts: [PreviewPart], in size: CGSize) -> [PreviewPart] {
        let picture = CGRect(origin: .zero, size: size)
        let bars = parts.filter { $0.id == miniId || $0.id == tabsId }.map(\.frame.minY).min() ?? .infinity
        return parts.compactMap { part -> PreviewPart? in
            let seen = part.frame.intersection(picture)
            guard !seen.isNull, seen.width > 2, seen.height > 2 else { return nil }
            if part.id != miniId, part.id != tabsId, seen.midY > bars { return nil }
            return PreviewPart(tool: part.tool, id: part.id, frame: seen)
        }
        .sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
    }

    /// The part a touch means: the smallest under the finger, or the nearest one
    /// close by, as a song's name is a few points high in the small picture.
    static func at(_ point: CGPoint, in parts: [PreviewPart], slack: CGFloat = 14) -> PreviewPart? {
        func size(_ part: PreviewPart) -> CGFloat { part.frame.width * part.frame.height }
        if let hit = parts.filter({ $0.frame.contains(point) }).min(by: { size($0) < size($1) }) { return hit }
        func away(_ part: PreviewPart) -> CGFloat {
            hypot(max(part.frame.minX - point.x, 0, point.x - part.frame.maxX), max(part.frame.minY - point.y, 0, point.y - part.frame.maxY))
        }
        return parts.filter { away($0) <= slack }.min { away($0) < away($1) }
    }

    static let miniId = "screen-mini", tabsId = "screen-tabs"
}

// MARK: The small phone

/// This phone's screen, for a preview with the same shape and room.
@MainActor enum PhoneShape {
    static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
    }
    static var size: CGSize {
        let size = window?.bounds.size ?? .zero
        return size.width > 0 && size.height > 0 ? size : CGSize(width: 393, height: 852)
    }
    /// For layout code only: read in a view's `body`, iOS 26 never draws that view again.
    static var insets: UIEdgeInsets { window?.safeAreaInsets ?? .zero }
    /// The room iOS leaves at the sides of a page here.
    static var side: CGFloat { max(16, window?.rootViewController?.systemMinimumLayoutMargins.leading ?? 16) }
}

/// One of the app's screens in `look`, as big as the space given.
struct PhonePreview: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    let look: Theme
    var screen: CanvasScreen = .nowPlaying
    /// The page ends this far above the phone's foot, for something of ours there.
    var foot: CGFloat = 0
    /// Never the song playing.
    var sampleOnly = false
    /// Told where the parts are, when someone wants to know.
    var found: (([PreviewPart]) -> Void)?

    var body: some View {
        PhoneHost(content: PreviewScreen(look: look, screen: screen)
                    // Nothing playing: a sample song.
                    .environmentObject(model.hasTrack && !sampleOnly ? model : AppModel.sample)
                    .environmentObject(api).environmentObject(auth).environmentObject(library),
                  dark: screen == .nowPlaying || look.scheme == .dark, titles: look.barType, foot: foot, found: found)
            .accessibilityHidden(true)
    }
}

/// The real screen, dressed as the app dresses it.
private struct PreviewScreen: View {
    let look: Theme
    let screen: CanvasScreen
    @EnvironmentObject private var model: AppModel
    @State private var barHeight: CGFloat = 0

    var body: some View {
        Group {
            switch screen {
            case .nowPlaying: NowPlayingView().modifier(OnPaper())
            case .library: tab(.library) { LibraryView(showSettings: .constant(false)) }
            case .home: tab(.home) { HomeView(showSettings: .constant(false)) }
            case .album: tab(.library) { PageStack { ItemView(item: album).cleanBack().modifier(OwnColours(item: album)).id(album.id) } }
            }
        }
        .cleanTaps(ownMessages: true)
        .environment(\.theme, look)
        .environment(\.previewing, true)
        // Pages opened elsewhere (Go to album) never open in here.
        .environment(\.tabShown, false)
        .tint(look.text)
        .lettered(look)
    }

    private func tab<Page: View>(_ tab: RootTab, @ViewBuilder _ page: () -> Page) -> some View {
        ZStack {
            look.foot.ignoresSafeArea()
            page().environment(\.barHeight, barHeight)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { RootBars(tab: .constant(tab), height: $barHeight) }
        .overlay { if look.grain { Grain(wear: look.wear) } }
    }

    /// The album of the song playing.
    private var album: MusicItem {
        let track = model.nowTrack
        let by = track?.artists.components(separatedBy: ", ").first ?? ""
        return MusicItem(id: track?.albumId ?? "preview", kind: .album, name: track?.album ?? model.albumName,
                         subtitle: by.isEmpty ? "Album" : "Album · \(by)", cover: track?.cover ?? model.coverUrl,
                         artists: (track?.artistList).flatMap { $0.isEmpty ? nil : Array($0.prefix(1)) })
    }
}

/// Lays its content out at this phone's full size, then shrinks the picture.
private struct PhoneHost<Content: View>: UIViewControllerRepresentable {
    let content: Content
    let dark: Bool
    let titles: BarType
    let foot: CGFloat
    let found: (([PreviewPart]) -> Void)?

    func makeUIViewController(context: Context) -> PhoneHostController<Content> { PhoneHostController(content) }

    func updateUIViewController(_ controller: PhoneHostController<Content>, context: Context) {
        controller.found = found
        controller.titles = titles
        controller.foot = foot
        controller.host.overrideUserInterfaceStyle = dark ? .dark : .light
        withTransaction(context.transaction) { controller.host.rootView = content }
        controller.place()
    }
}

private final class PhoneHostController<Content: View>: UIViewController {
    let host: UIHostingController<Content>
    var found: (([PreviewPart]) -> Void)?
    var titles = BarType()
    var foot: CGFloat = 0
    private var last: [PreviewPart] = []
    private var timer: Timer?
    private var width: UIUserInterfaceSizeClass?

    init(_ content: Content) {
        host = UIHostingController(rootView: content)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.clipsToBounds = true
        // To look at: touches and VoiceOver go to the editor's own parts.
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        // Typing the theme's name must not squeeze the picture.
        host.safeAreaRegions = .container
        host.view.backgroundColor = .clear
        // A picture to VoiceOver: its top bar is UIKit's, which SwiftUI doesn't hide.
        host.view.accessibilityElementsHidden = true
        // Never show this inside a NavigationStack: the screen's title, search
        // box and buttons would go up into that one's bar.
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        place()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        place()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        timer?.invalidate()
        guard found != nil else { return }
        // A few times a second is plenty: parts move only when the theme changes.
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        look()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    func place() {
        guard isViewLoaded, view.bounds.width > 0 else { return }
        var phone = PhoneShape.size, room = PhoneShape.insets
        let own = view.safeAreaInsets
        if foot > 0 { phone.height -= foot; room.bottom = 0 }
        // The status bar and home bar take the same room as on the phone.
        let extra = UIEdgeInsets(top: max(0, room.top - own.top), left: max(0, room.left - own.left),
                                 bottom: max(0, room.bottom - own.bottom), right: max(0, room.right - own.right))
        if host.additionalSafeAreaInsets != extra { host.additionalSafeAreaInsets = extra }
        if let wide = PhoneShape.window?.traitCollection.horizontalSizeClass, wide != width {
            width = wide
            host.traitOverrides.horizontalSizeClass = wide
        }
        // The theme being made, not the one the app wears.
        let words = titles.size.category(on: UIApplication.shared.preferredContentSizeCategory)
        if host.traitCollection.preferredContentSizeCategory != words { host.traitOverrides.preferredContentSizeCategory = words }
        let scale = min(view.bounds.width / phone.width, view.bounds.height / phone.height)
        host.view.transform = .identity
        host.view.bounds = CGRect(origin: .zero, size: phone)
        host.view.center = CGPoint(x: view.bounds.midX, y: foot > 0 ? phone.height * scale / 2 : view.bounds.midY)
        host.view.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    /// The real screen has a top bar, with its titles in the theme's type.
    private func showBars(_ controller: UIViewController) {
        if let pages = controller as? UINavigationController {
            if pages.isNavigationBarHidden { pages.setNavigationBarHidden(false, animated: false) }
            BarTitles.set(titles, on: pages.navigationBar)
            // Not a page of its own, the picture gets no side margins from iOS,
            // and the big title stood against the edge.
            let side = PhoneShape.side
            if abs(pages.navigationBar.layoutMargins.left - side) > 0.5 {
                pages.navigationBar.layoutMargins.left = side
                pages.navigationBar.layoutMargins.right = side
            }
        }
        controller.children.forEach(showBars)
    }

    private func look() {
        guard let found else { return }
        var parts: [PreviewPart] = []
        func visit(_ v: UIView) {
            if v.isHidden { return }
            if let mark = v as? PartMarkerView {
                parts.append(PreviewPart(tool: mark.tool, id: mark.id, frame: mark.convert(mark.bounds, to: view).integral))
            }
            v.subviews.forEach(visit)
        }
        visit(host.view)
        showBars(host)
        let now = PreviewPart.reachable(parts, in: view.bounds.size)
        guard now != last else { return }
        last = now
        found(now)
    }
}

// MARK: Full size

/// The theme at full size, exactly as it will look. A tap goes back.
struct FullPreview: View {
    @Environment(\.dismiss) private var dismiss
    let look: Theme
    let screen: CanvasScreen
    @State private var hint = true

    var body: some View {
        PhonePreview(look: look, screen: screen)
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                if hint {
                    Text("Tap anywhere to go back").font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.black.opacity(0.8), in: Capsule())
                        // Over the top bar, not over the title or the cover.
                        .padding(.top, 8)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { dismiss() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview at full size")
            .accessibilityHint("Goes back to the editor")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("fullPreview")
            .preferredColorScheme(screen == .nowPlaying && !look.lightPlaying ? .dark : look.scheme)
            .task {
                try? await Task.sleep(for: .seconds(2))
                withAnimation(.easeOut(duration: 0.4)) { hint = false }
            }
    }
}

// MARK: A sample song

extension AppModel {
    nonisolated static let sampleUri = "spotify:track:sample"

    /// Shown in previews when nothing is playing. No engine and no sign-in:
    /// it can't play, and nothing about it is asked of Spotify.
    static let sample = AppModel(sample: ())
}

/// The sample song's own picture and words.
@MainActor enum Sample {
    static let tracks: [Track] = ["Sample song", "Second song", "Third song", "Fourth song", "Fifth song"].enumerated().map { i, name in
        Track(uri: i == 0 ? AppModel.sampleUri : AppModel.sampleUri + "\(i)", name: name, artists: "Sample artist", album: "Sample album",
              durationMs: 200_000 + i * 9_000, cover: cover?.link, albumId: "sample", artistId: nil)
    }

    /// One of the photos that come with the app, cut square.
    static let cover: (link: String, color: UIColor?, bright: UIColor?, main: UIColor?)? = {
        guard let url = PackedPhoto.dunes.url, let photo = UIImage(contentsOfFile: url.path) else { return nil }
        let size = CGSize(width: 768, height: 768)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scale = max(size.width / photo.size.width, size.height / photo.size.height)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            photo.draw(in: CGRect(x: (size.width - photo.size.width * scale) / 2, y: (size.height - photo.size.height * scale) / 2,
                                  width: photo.size.width * scale, height: photo.size.height * scale))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sample-cover.png")
        guard let data = image.pngData(), (try? data.write(to: file)) != nil else { return nil }
        let own = image.coverColours
        return (file.absoluteString, image.averageColor, own?.bright, own?.main)
    }()

    /// Words with times for the sample song (and for tests that ask).
    static func lyrics(for uri: String) -> [LyricLine]? {
        guard uri == AppModel.sampleUri || (Demo.on && ProcessInfo.processInfo.arguments.contains("-demoLyrics")) else { return nil }
        return words
    }

    static let words = (0..<150).map { LyricLine(id: $0, ms: Double($0) * 4_000, text: "Line \($0 + 1) of the words being sung") }

    /// A made-up Canvas for songs without one: soft colours drifting, two seconds.
    static func canvas() async -> URL? {
        await Task.detached(priority: .userInitiated) {
            await Demo.video(named: "sample-canvas.mp4", frames: 60) { x, y, n in
                let t = Double(n) / 60 * 2 * .pi
                let a = 0.5 + 0.5 * sin(Double(y) / 70 + t), b = 0.5 + 0.5 * sin(Double(x + y) / 90 - t + 1)
                return (UInt8(60 + 130 * a), UInt8(40 + 70 * b), UInt8(110 + 110 * (1 - a)))
            }
        }.value
    }
}
