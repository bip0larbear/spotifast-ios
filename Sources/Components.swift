import ImageIO
import SwiftUI
import UIKit

/// Cover pictures, kept in memory (shrunk to the size shown) and on disk
/// (URLCache), so lists don't flicker or download the same picture again.
@MainActor
enum CoverCache {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 80 * 1024 * 1024
        return cache
    }()
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()
    private static var running: [String: Task<UIImage?, Never>] = [:]

    private static func key(_ url: String, _ pixels: Int) -> String { "\(url)#\(pixels)" }

    static func cached(_ url: String, pixels: Int) -> UIImage? {
        memory.object(forKey: key(url, pixels) as NSString)
    }

    static func image(_ url: String, pixels: Int) async -> UIImage? {
        let k = key(url, pixels)
        if let hit = memory.object(forKey: k as NSString) { return hit }
        if let task = running[k] { return await task.value }
        let task = Task<UIImage?, Never> {
            guard let link = URL(string: url),
                  let reply = try? await session.data(from: link) else { return nil }
            let data = reply.0
            return await Task.detached(priority: .userInitiated) { shrink(data, pixels: pixels) }.value
        }
        running[k] = task
        let image = await task.value
        running[k] = nil
        if let image {
            memory.setObject(image, forKey: k as NSString, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        }
        return image
    }

    /// Decodes at the size it is shown instead of Spotify's full 640 pixels.
    nonisolated private static func shrink(_ data: Data, pixels: Int) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return UIImage(data: data) }
        let thumb: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, pixels),
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumb as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }
}

/// A cover picture from a web address, with a gray tile while it loads,
/// then a quick fade in.
struct Cover: View {
    @Environment(\.theme) private var theme
    @Environment(\.displayScale) private var displayScale
    let url: String?
    var radius: CGFloat?
    @State private var image: UIImage?
    @State private var shownFor: String?

    var body: some View {
        GeometryReader { geo in
            let pixels = Self.bucket(max(geo.size.width, geo.size.height) * displayScale)
            ZStack {
                theme.tile
                if let url {
                    if let image, shownFor == url {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .transition(.opacity)
                    }
                    Color.clear
                        .task(id: "\(url)#\(pixels)") { await load(url, pixels: pixels) }
                } else {
                    Image(systemName: "music.note").foregroundStyle(theme.dim)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius ?? theme.tileRadius, style: .continuous))
    }

    /// A few fixed sizes, so a picture shown at nearly the same size is reused.
    private static func bucket(_ pixels: CGFloat) -> Int {
        for size in [96, 192, 384, 768] where CGFloat(size) >= pixels { return size }
        return 1024
    }

    private func load(_ url: String, pixels: Int) async {
        if let hit = CoverCache.cached(url, pixels: pixels) {
            image = hit; shownFor = url
            return
        }
        guard let loaded = await CoverCache.image(url, pixels: pixels), !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { image = loaded; shownFor = url }
    }
}

/// The blue-to-white Liked Songs square.
struct LikedCover: View {
    var radius: CGFloat = 6
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.29, green: 0.18, blue: 0.82), Color(red: 0.66, green: 0.72, blue: 0.94)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "heart.fill").foregroundStyle(.white).font(.title3)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct ItemCover: View {
    let item: MusicItem
    var radius: CGFloat?
    var body: some View {
        if item.kind == .liked {
            LikedCover(radius: radius ?? 6)
        } else {
            Cover(url: item.cover, radius: item.kind == .artist ? 1000 : radius)
        }
    }
}

struct Chip: View {
    @Environment(\.theme) private var theme
    let title: String
    var on = false
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(on ? theme.text : theme.tile, in: Capsule())
                .foregroundStyle(on ? theme.background : theme.text)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
    }
}

/// Error line with a way to try again.
struct Notice: View {
    @Environment(\.theme) private var theme
    let text: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 8) {
            Text(text).font(.subheadline).foregroundStyle(theme.dim).multilineTextAlignment(.center)
            if let retry { Button("Try again", action: retry).font(.subheadline.weight(.semibold)) }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

/// A song in a list: cover, title, artist; the playing song is green.
/// Swipe right to add it to the queue; press and hold for more.
/// Small taps the hand can feel.
enum Haptics {
    static func tick() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thump() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func strong() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// The confirmation pill: an icon and what just happened.
struct ToastLabel: View {
    @EnvironmentObject private var model: AppModel
    let text: String
    let icon: String?
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon) }
            Text(text)
            if model.toastHasUndo {
                Button("Undo") { model.undoLast() }
                    .fontWeight(.bold)
                    .padding(.leading, 4)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("toastUndo")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("toast")
    }
}

/// Every button in the app acts only on a clean tap: a touch that moves (a
/// swipe or scroll that starts on it or passes over it) never sets it off.
/// SwiftUI's own buttons still fire if the finger drifts but lifts nearby.
struct CleanTapStyle: PrimitiveButtonStyle {
    var pressedOpacity: Double = 0.55
    func makeBody(configuration: Configuration) -> some View {
        CleanTapButton(configuration: configuration, pressedOpacity: pressedOpacity)
    }
}

private struct CleanTapButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let pressedOpacity: Double

    var body: some View {
        configuration.label
            .modifier(CleanTap(pressedOpacity: pressedOpacity, action: configuration.trigger))
            // One element, read as one label, like a real button (otherwise every
            // text inside reads as a separate button).
            .accessibilityElement(children: .combine)
    }
}

/// Switches flip on a clean tap only, like buttons: a swipe that starts on
/// one leaves it as it was. Drawn here rather than iOS's own switch, which
/// flips when a swipe ends near it and can't be told not to.
struct CleanSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        CleanSwitch(configuration: configuration)
    }
}

private struct CleanSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let on = configuration.isOn
        HStack {
            configuration.label
            Spacer(minLength: 12)
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? theme.switchOn : Color(.systemFill))
                Circle().fill(.white).padding(2)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
            }
            .frame(width: 51, height: 31)
            .opacity(enabled ? 1 : 0.45)
        }
        .accessibilityElement(children: .combine)
        .modifier(CleanTap(pressedOpacity: 1) {
            guard enabled else { return }
            withAnimation(.snappy(duration: 0.2)) { configuration.isOn.toggle() }
        })
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(on ? "1" : "0")
    }
}

/// UIKit controls inside SwiftUI (colour wells, menu pickers, segmented
/// pickers, the AirPlay button) act when the finger lifts anywhere near them,
/// even after a swipe. This watches every touch that starts on one: once the
/// finger moves, the control's touch is cancelled, so it does nothing.
/// Sliders and text fields are left alone (dragging is how they work), and
/// it never touches SwiftUI's own views.
@MainActor final class SwipeGuard: NSObject, UIGestureRecognizerDelegate {
    static let shared = SwipeGuard()
    private var watching = false

    func start() {
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? UIWindow else { return }
            MainActor.assumeIsolated { SwipeGuard.shared.add(to: window) }
        }
    }

    private func add(to window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0.name == "swipeGuard" }) else { return }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
        pan.name = "swipeGuard"
        pan.cancelsTouchesInView = true
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.delegate = self
        window.addGestureRecognizer(pan)
    }

    @objc private func moved(_ pan: UIPanGestureRecognizer) {}

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let v = view {
            if v is UISlider || v is UITextField || v is UITextView { return false }
            if v is UIControl { return true }
            view = v.superview
        }
        return false
    }
}

/// Acts on a clean tap only: if the finger moved 8 pt or more in the last
/// half second, the press does nothing. (SwiftUI's own tap and buttons still
/// fire after the finger drifts, if it lifts on the view; a swipe off the
/// screen edge does.) Timed rather than a flag, so a scroll that takes the
/// touch over can't leave the button dead for the next tap.
struct CleanTap: ViewModifier {
    var pressedOpacity: Double = 0.55
    let action: () -> Void
    @GestureState private var pressed = false
    @State private var movedAt = Date.distantPast

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .opacity(pressed ? pressedOpacity : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            // A new touch starts clean.
            .onChange(of: pressed) { _, down in if down { movedAt = .distantPast } }
            .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { _ in movedAt = Date() })
            .onTapGesture {
                guard Date().timeIntervalSince(movedAt) > 0.5 else { return }
                action()
            }
            // Only for the dimmed "pressed" look; it never acts.
            .simultaneousGesture(LongPressGesture(minimumDuration: 30, maximumDistance: 8)
                .updating($pressed) { pressing, state, _ in state = pressing })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

/// An icon button for toolbars, with the clean tap (see `BarButton`).
struct BarIcon: View {
    @Environment(\.theme) private var theme
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Image(systemName: systemName)
            .foregroundStyle(theme.text)
            .frame(minWidth: 44, minHeight: 44)
            .modifier(CleanTap(pressedOpacity: 0.4, action: action))
            .accessibilityLabel(label)
    }
}

/// A text button for navigation and toolbars. iOS draws toolbar `Button`s
/// itself (they fire after a drag that lifts on them); this one is ours.
struct BarButton: View {
    let title: String
    var role: ButtonRole?
    var bold = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, role: ButtonRole? = nil, bold: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.role = role; self.bold = bold; self.action = action
    }

    var body: some View {
        Text(title)
            .fontWeight(bold ? .semibold : .regular)
            .foregroundStyle(role == .destructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint))
            .opacity(enabled ? 1 : 0.4)
            .frame(minWidth: 44, minHeight: 44)
            .modifier(CleanTap(pressedOpacity: 0.4) { if enabled { action() } })
    }
}


struct TrackRow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    let track: Track
    var showCover = true
    /// Off in the queue screen, whose own swipe removes songs.
    var swipes = true
    /// The playlist or Liked Songs this row is in, for "Remove from…".
    var context: MusicItem? = nil
    @State private var slide: CGFloat = 0
    @State private var armed = false

    private let reach: CGFloat = 80

    private var queueColor: Color { Color(red: 0.12, green: 0.78, blue: 0.36) }
    private var likeColor: Color { Color(red: 0.95, green: 0.25, blue: 0.45) }

    var body: some View {
        content
            .padding(.vertical, 2)
            .background(theme.background)
            .offset(x: slide)
            .background { actionBackdrop }
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard swipes, abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        // Renewed while the finger moves, so a swipe that is cancelled
                        // (the list scrolls, a menu opens) can't block taps for good.
                        model.swipeUntil = Date().addingTimeInterval(1.5)
                        slide = max(-140, min(value.translation.width, 140))
                        let nowArmed = abs(slide) >= reach
                        if nowArmed != armed {
                            armed = nowArmed
                            if nowArmed { Haptics.strong() } else { Haptics.tick() }
                        }
                    }
                    .onEnded { _ in
                        guard swipes else { return }
                        let result = slide
                        model.swipeUntil = Date().addingTimeInterval(0.4)
                        withAnimation(.spring(duration: 0.28)) { slide = 0 }
                        armed = false
                        if result >= reach { queueIt() } else if result <= -reach { likeIt() }
                    }
            )
            .contextMenu { menu }
    }

    /// Green fill and a queue icon on the right swipe, pink and a heart on the left.
    private var actionBackdrop: some View {
        let right = slide > 0
        let progress = min(1, abs(slide) / reach)
        return ZStack(alignment: right ? .leading : .trailing) {
            Rectangle().fill(right ? queueColor : likeColor).opacity(slide == 0 ? 0 : 0.35 + 0.65 * progress)
            VStack(spacing: 3) {
                Image(systemName: right ? "text.badge.plus" : "heart.fill")
                    .font(.title3.weight(.bold))
                    .scaleEffect(armed ? 1.25 : 0.8 + 0.2 * progress)
                Text(armed ? "Release" : (right ? "Queue" : "Like")).font(.caption2.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .opacity(slide == 0 ? 0 : Double(progress))
            .animation(.spring(duration: 0.2), value: armed)
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            if showCover {
                Cover(url: track.cover, radius: 4).frame(width: 48, height: 48)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(model.uri == track.uri ? theme.switchOn : theme.text)
                    .lineLimit(1)
                Text(track.artists).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.loading, model.currentUri == track.uri { ProgressView().tint(theme.switchOn) }
            // The same menu as press-and-hold, where you can see it.
            Menu { menu } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.dim)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        }
        .contentShape(Rectangle())
    }

    private func canEdit(_ list: MusicItem) -> Bool {
        guard let me = Library.current?.userId, !me.isEmpty else { return false }
        return list.ownerId == me || list.collaborative == true
    }

    private func removeIt() {
        guard let context else { return }
        Task {
            do {
                var date: String?
                if context.kind == .liked {
                    // Remember when it was liked, so Undo puts it back in its place.
                    date = await api.likedDate(track.uri)
                    try await api.setLiked(track.uri, false)
                } else {
                    try await api.removeFromPlaylist(context.id, uri: track.uri)
                }
                TrackLoads.shared.remove(track.uri, from: context)
                Haptics.tick()
                if context.kind == .liked {
                    let uri = track.uri
                    model.say("Removed from Liked Songs", icon: "minus.circle") { [api, model] in
                        Task { @MainActor in
                            do { try await api.relike(uri, addedAt: date); model.say("Back in Liked Songs", icon: "heart.fill") }
                            catch { model.say(error.localizedDescription) }
                        }
                    }
                } else {
                    model.say("Removed from \(context.name)", icon: "minus.circle")
                }
            } catch {
                Haptics.warning()
                model.say(error.localizedDescription, icon: "exclamationmark.circle")
            }
        }
    }

    private func queueIt() {
        Haptics.tick()
        model.addToQueue(track)
    }

    private func likeIt() {
        guard auth.connected else {
            Haptics.warning()
            model.say("Connect your library in Settings to like songs", icon: "exclamationmark.circle")
            return
        }
        Task {
            do {
                try await api.setLiked(track.uri, true)
                Haptics.tick()
                model.say("Added to Liked Songs", icon: "heart.fill")
            } catch {
                Haptics.warning()
                model.say(error.localizedDescription, icon: "exclamationmark.circle")
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button { Haptics.tick(); model.addToQueue(track) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
        Button { Haptics.tick(); model.playNext(track) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        if context?.kind == .liked {
            Button(role: .destructive) { removeIt() } label: { Label("Remove from Liked Songs", systemImage: "heart.slash") }
        } else {
            Button { likeIt() } label: { Label("Like", systemImage: "heart") }
        }
        if let context, context.kind == .playlist, canEdit(context) {
            Button(role: .destructive) { removeIt() } label: { Label("Remove from this playlist", systemImage: "minus.circle") }
        }
        Button { model.addTarget = track } label: { Label("Add to playlist…", systemImage: "music.note.list") }
        if track.albumId != nil { Button { model.goToAlbum(track) } label: { Label("Go to album", systemImage: "square.stack") } }
        if track.artistId != nil { Button { model.goToArtist(track) } label: { Label("Go to artist", systemImage: "music.mic") } }
        ShareLink(item: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? ""))!) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

extension View {
    /// At least `size` points to tap, however small the icon looks (Apple's 44 pt minimum).
    func hitTarget(_ size: CGFloat = 44) -> some View {
        frame(minWidth: size, minHeight: size).contentShape(Rectangle())
    }
}

/// A row that dims while pressed, like Spotify's.
struct PressRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A one-line title that, when it doesn't fit, waits, slides left to show the
/// rest, waits again and starts over, like Spotify's song titles. Short
/// titles just sit still. Off when Reduce Motion is on (then it truncates).
struct Marquee: View {
    let text: String
    var font: Font
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var shift: CGFloat = 0
    @State private var runner: Task<Void, Never>?

    var body: some View {
        let overflow = textWidth - boxWidth
        Text(text).font(font).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                GeometryReader { box in
                    Text(text).font(font).lineLimit(1).fixedSize()
                        .background(GeometryReader { t in Color.clear.onAppear { textWidth = t.size.width }.onChange(of: text) { textWidth = t.size.width } })
                        .offset(x: shift)
                        .onAppear { boxWidth = box.size.width }
                        .onChange(of: box.size.width) { boxWidth = box.size.width }
                }
                .opacity(overflow > 1 && !reduceMotion ? 1 : 0)
            }
            .overlay(alignment: .leading) {
                if overflow <= 1 || reduceMotion { Text(text).font(font).lineLimit(1) }
            }
            .mask(LinearGradient(stops: overflow > 1 && !reduceMotion
                                 ? [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                    .init(color: .black, location: 0.94), .init(color: .clear, location: 1)]
                                 : [.init(color: .black, location: 0), .init(color: .black, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            .clipped()
            .accessibilityElement().accessibilityLabel(text).accessibilityAddTraits(.isStaticText)
            .onChange(of: text) { restart() }
            .onChange(of: textWidth) { restart() }
            .onChange(of: boxWidth) { restart() }
            .onDisappear { runner?.cancel() }
    }

    private func restart() {
        runner?.cancel()
        shift = 0
        let distance = textWidth - boxWidth + 16
        guard distance > 17, !reduceMotion else { return }
        runner = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                if Task.isCancelled { return }
                let seconds = Double(distance) / 30
                withAnimation(.linear(duration: seconds)) { shift = -distance }
                try? await Task.sleep(for: .seconds(seconds + 2))
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.3)) { shift = 0 }
                try? await Task.sleep(for: .seconds(0.3))
            }
        }
    }
}

extension View {
    /// Buttons inside act only on a clean tap (see `CleanTapStyle`). Set on
    /// every sheet too, so it never depends on what a sheet inherits.
    func cleanTaps() -> some View { buttonStyle(CleanTapStyle(pressedOpacity: 0.6)).toggleStyle(CleanSwitchStyle()) }
}

/// The back button of a pushed screen, with the clean tap. iOS's own back
/// button fires after a drag that lifts on it. Swiping from the left edge
/// still goes back (see the navigation controller extension below).
struct CleanBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    BarIcon(systemName: "chevron.left", label: "Back") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("BackButton")
                }
            }
    }
}

extension View {
    func cleanBack() -> some View { modifier(CleanBack()) }
}

/// Hiding the back button turns off the swipe from the left edge; this keeps it.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
