import ImageIO
import SwiftUI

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
    }
}

/// Acts on a clean tap only: once the finger moves 8 pt during the touch,
/// the tap does nothing. (SwiftUI's tap alone still fires after the finger
/// moves, if it lifts on the view, which a swipe off the screen edge does.)
struct CleanTap: ViewModifier {
    var pressedOpacity: Double = 0.55
    let action: () -> Void
    @GestureState private var pressed = false
    @State private var moved = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .opacity(pressed ? pressedOpacity : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { _ in if !moved { moved = true } }
                .onEnded { _ in DispatchQueue.main.async { moved = false } })
            .onTapGesture {
                guard !moved else { moved = false; return }
                action()
            }
            // Only for the dimmed "pressed" look; it never acts.
            .simultaneousGesture(LongPressGesture(minimumDuration: 30, maximumDistance: 8)
                .updating($pressed) { pressing, state, _ in state = pressing })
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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if enabled { action() } }
    }
}

extension View {
    /// Buttons inside act only on a clean tap (see `CleanTapStyle`). Set on
    /// every sheet too, so it never depends on what a sheet inherits.
    func cleanTaps() -> some View { buttonStyle(CleanTapStyle(pressedOpacity: 0.6)) }
}
