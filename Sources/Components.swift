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
    /// 150 MB is a few thousand covers; the least used go first.
    nonisolated static let urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 150 * 1024 * 1024)
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = urlCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: config)
    }()
    private static var running: [String: Task<UIImage?, Never>] = [:]

    /// iOS is short of memory: covers can be read from the phone again.
    static func empty() { memory.removeAllObjects() }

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
                    // A picture already in memory shows on the very first
                    // frame (no gray flash when a row scrolls back in).
                    if let shown = (shownFor == url ? image : nil) ?? CoverCache.cached(url, pixels: pixels) {
                        Image(uiImage: shown).resizable().scaledToFill()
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
        // Pictures only: the title and artist next to it say what it is. (The
        // placeholder note read as "Song" on every row.)
        .accessibilityHidden(true)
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
    @Environment(\.theme) private var theme
    var radius: CGFloat = 6
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.29, green: 0.18, blue: 0.82), Color(red: 0.66, green: 0.72, blue: 0.94)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: theme.mark.badge).accessibilityHidden(true).foregroundStyle(.white).font(.title3)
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
            if theme.tabs == .line {
                Text(title).font(.subheadline.weight(on ? .bold : .medium)).lineLimit(1).fixedSize()
                    .foregroundStyle(on ? theme.text : theme.dim)
                    .padding(.horizontal, 8).padding(.vertical, 8)
                    .overlay(alignment: .bottom) { theme.text.frame(height: 2).opacity(on ? 1 : 0) }
                    .contentShape(Rectangle())
            } else if theme.tabs == .buttons {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(on ? theme.switchOn : theme.tile, in: RoundedRectangle(cornerRadius: min(7, theme.tileRadius), style: .continuous))
                    .foregroundStyle(on ? theme.switchOn.ink(preferring: .white) : theme.text)
                    .padding(.vertical, 3).contentShape(Rectangle())
            } else {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(on ? theme.text : theme.soft, in: Capsule())
                .foregroundStyle(on ? theme.background : theme.text)
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityAddTraits(on ? .isSelected : [])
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
            if let retry { Button(action: retry) { Text("Try again").font(.subheadline.weight(.semibold)).hitTarget() } }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

/// Waiting for Spotify. After a while it says so and offers to try again,
/// so no page can spin with no way out.
struct LoadingNotice: View {
    @Environment(\.theme) private var theme
    var after: Double = 8
    let retry: () -> Void
    @State private var slow = false
    @State private var tries = 0

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            if slow {
                Text("This is taking longer than usual.").font(.subheadline).foregroundStyle(theme.dim)
                Button { slow = false; tries += 1; retry() } label: { Text("Try again").font(.subheadline.weight(.semibold)).hitTarget() }
                    .accessibilityIdentifier("loadingRetry")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .task(id: tries) {
            try? await Task.sleep(for: .seconds(after))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { slow = true } }
        }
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

/// Messages on a sheet itself: the main screen and Now Playing show theirs
/// too, but behind the sheet, where nobody sees them.
private struct SheetMessages: ViewModifier {
    @EnvironmentObject private var model: AppModel
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let text = model.toast {
                    ToastLabel(text: text, icon: model.toastIcon)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.horizontal, 16)
                        // Above a page's bottom buttons.
                        .padding(.bottom, 64)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.toast)
    }
}

/// The confirmation pill: an icon and what just happened.
struct ToastLabel: View {
    @EnvironmentObject private var model: AppModel
    let text: String
    let icon: String?
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).accessibilityHidden(true) }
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
            // One element, read as one label, like a real button. Joined before
            // it is made a button: after, each text inside is a button already
            // and only the first is read ("Playlist 1", never whose it is).
            .accessibilityElement(children: .combine)
            .modifier(CleanTap(pressedOpacity: pressedOpacity, action: configuration.trigger))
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

/// Notes whether the finger has moved since it touched down, for the clean
/// tap below. One watcher on each window that only looks: it never takes a
/// touch, never cancels one and runs alongside every other gesture, so a
/// drag that starts on a button still scrolls the list, page, sheet or row
/// it sits in. Only the button's own action is skipped.
@MainActor final class TouchWatch: NSObject, UIGestureRecognizerDelegate {
    static let shared = TouchWatch()
    /// The finger moved since the last touch down: a tap ending now isn't clean.
    /// Also asked of the finger itself: a flick is over before the pan below says so.
    var moved: Bool {
        if panned { return true }
        guard let finger else { return false }
        let now = finger.location(in: nil)
        return Self.isMove(from: downAt, to: now)
    }
    private var panned = false
    private var downAt = CGPoint.zero
    /// As far as a pan needs to begin.
    nonisolated static func isMove(from: CGPoint, to: CGPoint) -> Bool { hypot(to.x - from.x, to.y - from.y) > 10 }
    private var watching = false
    /// When a finger last touched the screen.
    private(set) var lastTouch = Date()
    private weak var finger: UITouch?

    /// A finger is in the middle of a tap (see `SteadyMenus`).
    var tapping: Bool {
        guard let finger else { return false }
        let down = finger.phase != .ended && finger.phase != .cancelled
        return SteadyMenus.tapping(fingerDown: down, for: Date().timeIntervalSince(lastTouch))
    }

    func start() {
        guard !watching else { return }
        watching = true
        NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? UIWindow else { return }
            MainActor.assumeIsolated { TouchWatch.shared.add(to: window) }
        }
    }

    private func add(to window: UIWindow) {
        guard !(window.gestureRecognizers ?? []).contains(where: { $0.name == "touchWatch" }) else { return }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pans))
        pan.name = "touchWatch"
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.delegate = self
        window.addGestureRecognizer(pan)
    }

    @objc private func pans(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began || pan.state == .changed || pan.state == .ended { panned = true }
    }

    // A new touch starts clean.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if touch.phase == .began { panned = false; downAt = touch.location(in: nil); ControlDrag.active = false; ControlDrag.asking = false; lastTouch = Date(); finger = touch; ScrollEnds.touched(touch) }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { false }
}

/// Acts on a clean tap only: if the finger moved since it touched down (a
/// swipe or scroll that lifts on the button), the press does nothing. It adds
/// no drag or press gesture of its own, so scrolling is never held up.
struct CleanTap: ViewModifier {
    var pressedOpacity: Double = 0.55
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                guard !TouchWatch.shared.moved else { return }
                action()
            }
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
            // Never "Don / e": a theme's wide font must not wrap a bar button.
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .foregroundStyle(role == .destructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint))
            .opacity(enabled ? 1 : 0.4)
            .frame(minWidth: 44, minHeight: 44)
            // Again: iOS 26 drew "Cancel" in a pill too narrow for it.
            .fixedSize()
            .modifier(CleanTap(pressedOpacity: 0.4) { if enabled { action() } })
    }
}


/// What's playing, in lists: bars that move with the music and stand still
/// when it's paused. iOS animates the symbol itself, off the app's own time.
struct PlayingBars: View {
    @Environment(\.theme) private var theme
    var ink: Color?
    @EnvironmentObject private var model: AppModel
    var body: some View {
        Image(systemName: "waveform")
            .font(.subheadline.weight(.bold))
            .symbolEffect(.variableColor.iterative, isActive: model.audible)
            .foregroundStyle(ink ?? theme.switchOn)
            .accessibilityHidden(true)
    }
}

/// The small "E" before the artist on songs Spotify marks explicit.
struct ExplicitMark: View {
    @Environment(\.theme) private var theme
    /// Now Playing is white on every theme.
    var ink: Color?
    var ground: Color?

    var body: some View {
        Text("E")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(ground ?? theme.background)
            .frame(width: 15, height: 15)
            .background(ink ?? theme.dim, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .fixedSize()
            .accessibilityLabel("Explicit")
            .accessibilityIdentifier("explicitMark")
    }
}

/// A drag across a row in a list. Only sideways: one that starts up or down
/// is the list's alone. (SwiftUI's own drag looks at every direction, and on
/// a busy phone it took about one scroll in ten that began on a song.)
struct SidewaysDrag: ViewModifier {
    let on: Bool
    let moved: (CGFloat) -> Void
    /// False when iOS took the touch away: then nothing is done.
    let ended: (Bool) -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.gesture(SidewaysPan(on: on, moved: moved, ended: ended))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard on, abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        moved(value.translation.width)
                    }
                    .onEnded { _ in if on { ended(true) } })
        }
    }
}

@available(iOS 18, *)
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let on: Bool
    let moved: (CGFloat) -> Void
    let ended: (Bool) -> Void

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let way = pan.translation(in: pan.view), speed = pan.velocity(in: pan.view)
            let across = abs(way.x) + abs(speed.x) * 0.02, along = abs(way.y) + abs(speed.y) * 0.02
            return across > along * 1.5
        }
        // iOS 26 goes back a page by a swipe anywhere: on a song, its own swipe
        // comes first. From the screen's edge, back works as always.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer) && !(other.view is UIScrollView) && other.name != "touchWatch"
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = on
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        if pan.isEnabled != on { pan.isEnabled = on }
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: moved(pan.translation(in: pan.view).x)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}

struct TrackRow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @Environment(\.rowGround) private var ground
    let track: Track
    var showCover = true
    /// Off in the queue screen, whose own swipe removes songs.
    var swipes = true
    /// The playlist or Liked Songs this row is in, for "Remove from…".
    var context: MusicItem? = nil
    /// In the player's own queue: only the cover and the names, in the
    /// player's colours. The same menu on press and hold.
    var plain: (ink: Color, soft: Color)? = nil
    /// Said under the name in place of the artists, whose page this is.
    var under: String? = nil
    @State private var slide: CGFloat = 0
    @State private var armed = false

    private let reach: CGFloat = 80

    private var queueColor: Color { Color(red: 0.12, green: 0.78, blue: 0.36) }
    private var likeColor: Color { Color(red: 0.95, green: 0.25, blue: 0.45) }

    var body: some View {
        content
            .padding(.vertical, 2)
            // Needed only over the action a swipe uncovers: on a page lit by its cover it was a dark strip.
            .background { if slide != 0 || !theme.litRoom { ground ?? theme.background } }
            .offset(x: slide)
            .background { actionBackdrop }
            .modifier(SidewaysDrag(on: swipes, moved: { across in
                // Renewed while the finger moves, so a swipe that is cancelled
                // (the list scrolls, a menu opens) can't block taps for good.
                model.swipeUntil = Date().addingTimeInterval(1.5)
                slide = max(-140, min(across, 140))
                let nowArmed = abs(slide) >= reach
                if nowArmed != armed {
                    armed = nowArmed
                    if nowArmed { Haptics.strong() } else { Haptics.tick() }
                }
            }, ended: { counts in
                let result = counts ? slide : 0
                model.swipeUntil = Date().addingTimeInterval(0.4)
                withAnimation(.spring(duration: 0.28)) { slide = 0 }
                armed = false
                if result >= reach { queueIt() } else if result <= -reach { likeIt() }
            }))
            .pressMenu { menu }
    }

    /// Green fill and a queue icon on the right swipe, pink and a heart on the left.
    private var actionBackdrop: some View {
        let right = slide > 0
        let progress = min(1, abs(slide) / reach)
        return ZStack(alignment: right ? .leading : .trailing) {
            Rectangle().fill(right ? queueColor : likeColor).opacity(slide == 0 ? 0 : 0.35 + 0.65 * progress)
            VStack(spacing: 3) {
                Image(systemName: right ? "text.badge.plus" : theme.mark.symbol(true))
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

    /// The moving bars lie on the cover, where there is one.
    private var barsOnCover: Bool { theme.coverBars && showCover && model.uri == track.uri }

    @ViewBuilder private var content: some View {
        if let plain { plainContent(plain.ink, plain.soft) } else { usualContent }
    }

    private func plainContent(_ ink: Color, _ soft: Color) -> some View {
        HStack(spacing: 12) {
            Cover(url: track.cover, radius: theme.coverEdges ? 0 : 6).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(track.name).font(.body).foregroundStyle(ink).lineLimit(1)
                    if track.explicit == true { ExplicitMark(ink: soft.opacity(0.75), ground: .black.opacity(0.75)) }
                }
                Text(track.artists).font(.subheadline).foregroundStyle(soft.opacity(0.8)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .opacity(track.explicit == true && !model.playsExplicit || model.aside.has(track) ? 0.4 : 1)
        .contentShape(Rectangle())
    }

    private var usualContent: some View {
        HStack(spacing: 12) {
            if showCover {
                Cover(url: track.cover, radius: theme.coverEdges ? 0 : 4).frame(width: theme.rows.song, height: theme.rows.song)
                    .overlay {
                        if barsOnCover {
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.black.opacity(0.5))
                                .overlay { PlayingBars(ink: .white).scaleEffect(1.5) }
                        }
                    }
            }
            VStack(alignment: .leading, spacing: theme.rows == .compact ? 0 : 2) {
                HStack(spacing: 6) {
                    if model.uri == track.uri, !barsOnCover { PlayingBars() }
                    Text(track.name)
                        .font(theme.rows.title.weight(.semibold))
                        .foregroundStyle(model.uri == track.uri ? theme.switchOn : theme.text)
                        .lineLimit(1)
                    if under != nil, track.explicit == true { ExplicitMark() }
                }
                HStack(spacing: 5) {
                    if under == nil, track.explicit == true { ExplicitMark() }
                    Text(under ?? track.artists).font(theme.rows.detail).foregroundStyle(theme.dim).lineLimit(1)
                }
                if theme.songLengths, theme.rows != .compact { Text(track.durationMs.clock).font(.caption).monospacedDigit().foregroundStyle(theme.dim) }
            }
            // No spacer: its own spacing took room from a long title.
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.loading, model.currentUri == track.uri { ProgressView().tint(theme.switchOn) }
            // Compact rows have it in a column of its own, as a desktop list.
            if theme.songLengths, theme.rows == .compact { Text(track.durationMs.clock).font(.caption).monospacedDigit().foregroundStyle(theme.dim) }
            if auth.connected, under == nil { SavedMark(track: track, inLiked: context?.kind == .liked) }
            // The same menu as press-and-hold, where you can see it.
            Menu { menu } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(theme.dim)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel("More for \(track.name)")
        }
        .opacity(track.explicit == true && !model.playsExplicit || model.aside.has(track) ? 0.4 : 1)
        .contentShape(Rectangle())
    }

    private func canEdit(_ list: MusicItem) -> Bool {
        guard let me = Library.current?.userId, !me.isEmpty else { return false }
        return list.ownerId == me || list.collaborative == true
    }

    private func removeIt(from context: MusicItem) {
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
                            do { try await api.relike(uri, addedAt: date); model.say("Back in Liked Songs", icon: theme.mark.symbol(true)) }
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
                model.say("Added to Liked Songs", icon: theme.mark.symbol(true))
            } catch {
                Haptics.warning()
                model.say(error.localizedDescription, icon: "exclamationmark.circle")
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button { Haptics.tick(); model.addToQueue(track) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
        Button { Haptics.tick(); model.playNext(track) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        LikeMenuButton(uri: track.uri, inLiked: context?.kind == .liked, like: likeIt, remove: { afterMenu { removeIt(from: .liked) } })
        if let context, context.kind == .playlist, canEdit(context) {
            Button(role: .destructive) { afterMenu { removeIt(from: context) } } label: { Label("Remove from this playlist", systemImage: "minus.circle") }
        }
        Button { model.addTarget = track } label: { Label("Save in playlist…", systemImage: "music.note.list") }
        if track.albumId != nil { Button { model.goToAlbum(track) } label: { Text("Go to album"); Text(track.album); Image(systemName: "square.stack") } }
        if track.artistId != nil { Button { model.goToArtist(track) } label: { Text("Go to artist"); Text(track.artists); Image(systemName: "music.mic") } }
        Button { model.creditsOf = track } label: { Label("Credits", systemImage: "info.circle") }
        AsideButton(track: track)
        ShareLink(item: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? ""))!) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

/// What to call the thing in your hand: every line that names it asks here.
@MainActor enum ThisDevice {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    static let name = isPad ? "iPad" : "iPhone"
    /// As in "stays on this phone".
    static let word = isPad ? "iPad" : "phone"
    static let icon = isPad ? "ipad" : "iphone"
}

extension View {
    /// A sheet full of rows: an iPad's usual card shows only a few of them, so
    /// there it takes most of the page. An iPhone's sheet stays as it is.
    @ViewBuilder func roomySheet() -> some View {
        if #available(iOS 18.0, *), ThisDevice.isPad { presentationSizing(.page) } else { self }
    }

    /// A question before something goes, or a short choice: iOS's sheet at the
    /// foot of an iPhone. An iPad hangs that sheet on the view that asks, and
    /// for a whole page squashed it to a line at the top: there it's a box in
    /// the middle. Used in place of `confirmationDialog`, everywhere.
    @ViewBuilder func asks<Actions: View, Message: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: () -> Actions,
                                                         @ViewBuilder message: () -> Message = { EmptyView() }) -> some View {
        if ThisDevice.isPad {
            alert(title, isPresented: isPresented) {
                actions()
                Button("Cancel", role: .cancel) {}
            } message: { message() }
        } else {
            confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible, actions: actions, message: message)
        }
    }
}

/// Any other colour, in iOS's own colour page. Not `ColorPicker`: its wheel
/// opens on a swipe that only starts there.
struct ColourWheel: View {
    let label: String
    @Binding var hex: String
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            Circle().fill(ThemeSpec.color(hex) ?? .gray).padding(5)
                .background { Circle().strokeBorder(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center), lineWidth: 3) }
                .frame(width: 30, height: 30)
                .padding(2)
                .contentShape(Circle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.7))
        .accessibilityLabel(label)
        .accessibilityHint("Opens every color")
        .accessibilityIdentifier("wheel-\(label)")
        .sheet(isPresented: $picking) {
            ColourPage(title: label, hex: $hex).ignoresSafeArea().presentationDetents([.medium, .large])
        }
    }
}

struct ColourPage: UIViewControllerRepresentable {
    let title: String
    @Binding var hex: String

    func makeCoordinator() -> Coordinator { Coordinator(hex: $hex) }

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let page = UIColorPickerViewController()
        page.title = title
        page.supportsAlpha = false
        page.selectedColor = UIColor(ThemeSpec.color(hex) ?? .gray)
        page.delegate = context.coordinator
        return page
    }

    func updateUIViewController(_ page: UIColorPickerViewController, context: Context) { context.coordinator.hex = $hex }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var hex: Binding<String>
        init(hex: Binding<String>) { self.hex = hex }
        func colorPickerViewController(_ page: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            hex.wrappedValue = Color(uiColor: color).hex
        }
    }
}

/// Runs once a press-and-hold menu has closed: a page opened while it closes
/// is dropped, and a list that moves then jumps.
@MainActor func afterMenu(_ action: @escaping @MainActor () -> Void) {
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(0.45))
        action()
    }
}

extension View {
    /// The press-and-hold menu, everywhere. Its items must be iOS's own
    /// buttons: with the app's clean tap on them (which a menu inherits), iOS
    /// shows every item grey and none of them does anything.
    func pressMenu<Items: View>(@ViewBuilder _ items: () -> Items) -> some View {
        let items = items()
        return contextMenu { Group { items }.buttonStyle(.automatic).toggleStyle(.automatic) }
    }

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

/// A search box of the app's own, for sheets: the text is cleared with its X,
/// and Search or a scroll puts the keyboard away.
struct FindField: View {
    @Environment(\.theme) private var theme
    let prompt: String
    @Binding var text: String
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(theme.dim).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(theme.dim))
                .foregroundStyle(theme.text)
                .focused($typing)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityAddTraits(.isSearchField)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(theme.dim).frame(width: 32, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 12).padding(.trailing, text.isEmpty ? 12 : 4)
        .frame(minHeight: 40)
        .background(theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { typing = true }
    }
}

/// Seals a part of a big screen off from the rest. Without it the whole
/// screen is one type inside another inside another, and working that out
/// takes more than the 1 MB of stack an iPhone gives its main thread: the app
/// closed as Now Playing opened (build 200). A Simulator gives 8 MB and shows
/// nothing, so the tests run with less (see screens.yml).
struct Boxed: View {
    private let inside: AnyView
    init<Part: View>(@ViewBuilder _ part: () -> Part) { inside = AnyView(part()) }
    var body: some View { inside }
}

/// A one-line title that, when it doesn't fit, waits, slides left to show the
/// rest, waits again and starts over, like Spotify's song titles. Short
/// titles just sit still. Off when Reduce Motion is on (then it truncates).
struct Marquee: View {
    let text: String
    var font: Font
    /// Runs past without stopping, the text following itself round.
    var ticker = false
    /// Round like the ticker, with a rest each time it's back.
    var laps = false
    /// Only as wide as the words when they fit (for a strip behind them).
    var hug = false
    /// In capitals, but read out as words.
    var caps = false
    /// Where words that fit stand.
    var side: Alignment = .leading
    @Environment(\.previewing) private var previewing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var shift: CGFloat = 0
    /// How much the words fade out on the left: only while they go out there.
    @State private var edge: Double = 0
    @State private var runner: Task<Void, Never>?
    @State private var me = UUID()
    @Environment(\.lapPace) private var together

    var body: some View {
        let overflow = textWidth - boxWidth
        let text = caps ? self.text.uppercased() : self.text
        Text(text).font(font).lineLimit(1).hidden()
            .frame(maxWidth: hug && textWidth > 0 && overflow <= 1 ? textWidth : .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                GeometryReader { box in
                    HStack(spacing: laps ? Self.lapGap : Self.gap) {
                        Text(text).font(font).lineLimit(1).fixedSize()
                            .background(GeometryReader { t in Color.clear.onAppear { textWidth = t.size.width }.onChange(of: t.size.width) { textWidth = t.size.width } })
                        if ticker || laps { Text(text).font(font).lineLimit(1).fixedSize() }
                    }
                    .fixedSize()
                    .offset(x: shift)
                        .onAppear { boxWidth = box.size.width }
                        .onChange(of: box.size.width) { boxWidth = box.size.width }
                }
                .opacity(overflow > 1 && !reduceMotion ? 1 : 0)
            }
            .overlay(alignment: side) {
                if overflow <= 1 || reduceMotion { Text(text).font(font).lineLimit(1) }
            }
            .mask {
                if overflow > 1 && !reduceMotion {
                    HStack(spacing: 0) {
                        // Only while words go out on this side, and coming and
                        // going softly: they start at the very edge.
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .overlay { Color.black.opacity(1 - edge) }.frame(width: Self.fade)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.fade)
                    }
                } else { Color.black }
            }
            .clipped()
            .accessibilityElement().accessibilityLabel(self.text).accessibilityAddTraits(.isStaticText)
            .onChange(of: text) { restart() }
            .onChange(of: textWidth) { restart() }
            .onChange(of: boxWidth) { restart() }
            // Stopped off screen, so it has to start again: it stood still for
            // good once another page had covered it.
            .onAppear { restart() }
            .onDisappear { runner?.cancel(); together?.laps[me] = nil }
    }

    private static let gap: CGFloat = 40, lapGap: CGFloat = 30, fade: CGFloat = 14

    private func restart() {
        runner?.cancel()
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { shift = 0; edge = 0 }
        together?.laps[me] = nil
        let distance = textWidth - boxWidth + 16
        // In the theme editor it stands still: caught halfway it looks cut off.
        guard distance > 17, !reduceMotion, ticker || !previewing else { return }
        if laps {
            // One lap is the text and the gap; the copy after it then sits
            // exactly where the text started, so the jump back can't be seen.
            let lap = textWidth + Self.lapGap, seconds = Double(lap) / 44
            let pace = together ?? LapPace()
            pace.laps[me] = seconds
            pace.start = Date()
            runner = Task { @MainActor in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(pace.wait()))
                    if Task.isCancelled { return }
                    withAnimation(.easeOut(duration: 0.4)) { edge = 1 }
                    withAnimation(.timingCurve(0.3, 0.1, 0.6, 1, duration: seconds)) { shift = -lap }
                    try? await Task.sleep(for: .seconds(seconds - 0.5))
                    if Task.isCancelled { return }
                    withAnimation(.easeInOut(duration: 0.5)) { edge = 0 }
                    try? await Task.sleep(for: .seconds(0.5))
                    if Task.isCancelled { return }
                    withTransaction(still) { shift = 0 }
                }
            }
            return
        }
        if ticker {
            let lap = textWidth + Self.gap, seconds = Double(lap) / 35
            runner = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.4)) { edge = 1 }
                while !Task.isCancelled {
                    withAnimation(.linear(duration: seconds)) { shift = -lap }
                    try? await Task.sleep(for: .seconds(seconds))
                    if Task.isCancelled { return }
                    withTransaction(still) { shift = 0 }
                }
            }
            return
        }
        runner = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                if Task.isCancelled { return }
                let seconds = Double(distance) / 30
                withAnimation(.easeOut(duration: 0.4)) { edge = 1 }
                withAnimation(.linear(duration: seconds)) { shift = -distance }
                try? await Task.sleep(for: .seconds(seconds + 2))
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.3)) { shift = 0; edge = 0 }
                try? await Task.sleep(for: .seconds(0.3))
            }
        }
    }
}

/// Lines that go round together: they set off at the same moment, and the
/// shorter one waits for the longer one before the next lap.
final class LapPace {
    static let rest = 3.0
    /// How long each line takes for a lap, in seconds.
    var laps: [UUID: Double] = [:]
    var start = Date()

    /// Until the next lap sets off.
    func wait(now: Date = Date()) -> Double {
        let round = Self.rest + (laps.values.max() ?? 0), gone = max(0, now.timeIntervalSince(start))
        let next = (gone / round).rounded(.down) * round + Self.rest - gone
        return next > -0.05 ? max(0, next) : next + round
    }
}

private struct LapPaceKey: EnvironmentKey { static let defaultValue: LapPace? = nil }
extension EnvironmentValues {
    var lapPace: LapPace? {
        get { self[LapPaceKey.self] }
        set { self[LapPaceKey.self] = newValue }
    }
}

/// Around a title and its artist, so both go round as one.
struct LapsTogether<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var pace = LapPace()
    var body: some View { content.environment(\.lapPace, pace) }
}

/// A title or an artist beside a small cover: goes round in themes whose long
/// titles do, and ends in dots in the others.
struct SongLine: View {
    @Environment(\.theme) private var theme
    let text: String
    let font: Font
    init(_ text: String, font: Font) { self.text = text; self.font = font }
    var body: some View {
        if theme.titleLaps, !theme.titleTags { Marquee(text: text, font: font, laps: true, hug: true) }
        else { Text(text).font(font).lineLimit(1) }
    }
}

extension View {
    /// Buttons inside act only on a clean tap (see `CleanTapStyle`). Set on
    /// every sheet too, so it never depends on what a sheet inherits. A sheet
    /// shows the app's messages itself; the screens with their own say so.
    @ViewBuilder func cleanTaps(ownMessages: Bool = false) -> some View {
        if ownMessages { onlyCleanTaps() } else { onlyCleanTaps().modifier(SheetMessages()) }
    }

    private func onlyCleanTaps() -> some View {
        buttonStyle(CleanTapStyle(pressedOpacity: 0.6)).toggleStyle(CleanSwitchStyle())
            // Scrolling any list in a sheet puts the keyboard away.
            .scrollDismissesKeyboard(.immediately)
            .onAppear { Keyboard.hide() }
    }
}

/// The back button of a pushed screen, with the clean tap. iOS's own back
/// button fires after a drag that lifts on it. Swiping from the left edge
/// still goes back (see the navigation controller extension below).
/// Puts the keyboard away, wherever it is.
enum Keyboard {
    @MainActor static func hide() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct CleanBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content
            // A new page never opens with the last page's keyboard over it.
            .onAppear { Keyboard.hide() }
            .navigationBarBackButtonHidden(true)
            .hiddenWhenTabAway()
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
    /// No shade of iOS's own behind the top bar (iOS 26 and later).
    @ViewBuilder func clearTopEdge(_ on: Bool = true) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { scrollEdgeEffectHidden(on, for: .top) } else { self }
        #else
        self
        #endif
    }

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


extension Color {
    /// How bright the colour looks, 0 (black) to 1 (white).
    var luminance: Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ c: CGFloat) -> Double { let c = Double(max(0, min(1, c))); return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// The icon or text colour for something filled with this colour: keeps
    /// the design's choice of black or white unless it would barely show (a
    /// white play icon on a theme whose accent is white).
    func ink(preferring preferred: Color) -> Color {
        let l = luminance
        if preferred == .white { return l > 0.45 ? .black : .white }
        return l < 0.07 ? .white : .black
    }
}


/// Three lines on the right of a row that can be moved, as Spotify and
/// SoundCloud show them: the row comes along as soon as they're dragged.
/// Hidden in Edit mode, where the system shows its own.
struct DragHandle: View {
    @Environment(\.editMode) private var editMode
    var color: Color = .secondary
    /// One place up or down, for VoiceOver.
    var nudge: ((Int) -> Void)?
    var body: some View {
        if editMode?.wrappedValue.isEditing != true {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .accessibilityLabel("Move")
                .accessibilityIdentifier("dragHandle")
                .accessibilityAction(named: "Move up") { nudge?(-1) }
                .accessibilityAction(named: "Move down") { nudge?(1) }
                // More for a thumb than the lines themselves.
                .overlay { RowMover().padding(.horizontal, -8).padding(.vertical, -10).accessibilityHidden(true) }
        }
    }
}

/// A one-time tip for a gesture, shown above a list until it's dismissed.
/// `key` is remembered, so each tip shows only once.
struct GestureHint: View {
    let key: String
    let text: String
    @AppStorage private var seen: Bool
    @Environment(\.theme) private var theme

    init(key: String, text: String) {
        self.key = key
        self.text = text
        _seen = AppStorage(wrappedValue: false, "hint-" + key)
    }

    var body: some View {
        if !seen {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.draw").accessibilityHidden(true).foregroundStyle(theme.switchOn)
                Text(text).font(.footnote).foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button { withAnimation { seen = true } } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(theme.dim).hitTarget()
                }
                .accessibilityLabel("Got it")
                .accessibilityIdentifier("hintDismiss-" + key)
            }
            .padding(12)
            .background(theme.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hint-" + key)
        }
    }
}


/// Set while a finger is working a control (a seek bar, the disc's ring, a
/// slider), so the screen's own swipes (pull down to close, swipe to skip)
/// leave that touch alone. Cleared when the next touch starts.
@MainActor enum ControlDrag {
    static var active = false { didSet { if state.on != active { state.on = active } } }
    /// A finger is on a control and hasn't said yet what it wants (TouchAim).
    static var asking = false

    /// The same for views: Now Playing holds its page still meanwhile, or a
    /// slanted drag on the seek bar scrolls the page and drops the seek.
    final class State: ObservableObject { @Published fileprivate(set) var on = false }
    static let state = State()
}

/// Whose a touch on the timeline is, by its first clear movement: along it moves
/// the song; across it is the page's, to scroll or to close the player. Before,
/// every swipe that happened to start there made the song jump.
enum TouchAim {
    case asking, ours, passing

    /// iPhone lists start to roll at 10 points: this has to know before.
    static let clear: CGFloat = 6
    /// Rested on it first: any way it goes then is meant for it.
    static let rest: TimeInterval = 0.4

    static func of(along: CGFloat, across: CGFloat, held: TimeInterval) -> TouchAim {
        if held >= rest { return .ours }
        guard max(abs(along), abs(across)) >= clear else { return .asking }
        // A slanted drag still counts as along.
        return abs(along) * 1.5 >= abs(across) ? .ours : .passing
    }

    /// The same on a ring, at `degrees` clockwise from 3 o'clock.
    static func of(_ moved: CGSize, at degrees: Double, held: TimeInterval) -> TouchAim {
        let a = degrees * .pi / 180, s = CGFloat(sin(a)), c = CGFloat(cos(a))
        return of(along: moved.height * c - moved.width * s, across: moved.width * c + moved.height * s, held: held)
    }
}
