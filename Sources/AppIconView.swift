import SwiftUI

/// The app's icons: one for each theme, a few for fun, the holidays, and the
/// app's own in other colors. Drawn by `tools/make-icons.py`.
enum AppIcon: String, CaseIterable, Identifiable {
    case green = "Green", streak = "Streak"
    case midnight = "Midnight", ember = "Ember", studio = "Studio", photocopy = "Photocopy", velvet = "Velvet", glass = "Glass", disc = "Disc"
    case puff = "Puff", fastNote = "FastNote", cassette = "Cassette", pixel = "Pixel", neon = "Neon"
    case newYear = "NewYear", valentine = "Valentine", lunar = "Lunar", clover = "Clover", easter = "Easter", halloween = "Halloween", christmas = "Christmas"
    case blue = "Blue", purple = "Purple", pink = "Pink", red = "Red", orange = "Orange", gold = "Gold", silver = "Silver"
    var id: String { rawValue }

    struct Group: Identifiable {
        let name: String
        let icons: [AppIcon]
        var id: String { name }
    }

    static let groups = [
        Group(name: "Spotifast", icons: [.green, .streak]),
        Group(name: "Themes", icons: [.midnight, .ember, .studio, .photocopy, .velvet, .glass, .disc]),
        Group(name: "For fun", icons: [.puff, .fastNote, .cassette, .pixel, .neon]),
        Group(name: "Holidays", icons: [.newYear, .lunar, .valentine, .clover, .easter, .halloween, .christmas]),
        Group(name: "Colors", icons: [.blue, .purple, .pink, .red, .orange, .gold, .silver]),
    ]

    var name: String {
        switch self {
        case .green: "Original"
        case .fastNote: "Fast note"
        case .newYear: "New Year"
        case .lunar: "Lantern"
        default: rawValue
        }
    }

    /// As iOS knows it; nil is the app's own.
    var file: String? { self == .green ? nil : "AppIcon-\(rawValue)" }
    var preview: String { "IconPreview-\(rawValue)" }

    @MainActor static var now: AppIcon {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.file == name } ?? .green
    }

    static let matchKey = "iconMatchesTheme"

    /// The icon that goes with a theme, or nil for one of your own.
    static func matching(_ theme: Theme) -> AppIcon? {
        switch theme.family ?? theme.id {
        case "midnight": .midnight
        case "spotifast": .green
        case "ember": .ember
        case "studio": .studio
        case "photocopy": .photocopy
        case "redblack": .velvet
        case Theme.glassTheme.id: .glass
        case "disc": .disc
        default: nil
        }
    }

    /// iOS tells you itself that the icon changed.
    @MainActor static func use(_ icon: AppIcon) async -> Bool {
        if icon == now { return true }
        do { try await UIApplication.shared.setAlternateIconName(icon.file); return true } catch { return false }
    }

    /// Another theme was picked, by someone who wants the icon to follow.
    @MainActor static func follow(_ theme: Theme) {
        guard UserDefaults.standard.bool(forKey: matchKey), let icon = matching(theme) else { return }
        Task { _ = await use(icon) }
    }
}

struct AppIconView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppIcon.matchKey) private var matches = false
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @State private var now = AppIcon.now

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(AppIcon.groups) { group in
                    Text(group.name).font(.title3.weight(.bold)).foregroundStyle(theme.text)
                        .accessibilityAddTraits(.isHeader).padding(.top, 8)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 12)], spacing: 16) {
                        ForEach(group.icons) { cell($0) }
                    }
                    if group.name == "Themes" {
                        Toggle("Match my theme", isOn: Binding(get: { matches }, set: { on in
                            matches = on
                            if on, let icon = AppIcon.matching(Theme.named(themeId)) { pick(icon, byHand: false) }
                        }))
                        .tint(theme.switchOn).foregroundStyle(theme.text)
                        .accessibilityIdentifier("iconMatchesTheme")
                        Text("Picking another theme changes the icon too. Themes you made keep the icon you have.")
                            .font(.footnote).foregroundStyle(theme.dim)
                    }
                }
            }
            .padding(20)
        }
        .background(theme.background)
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cell(_ icon: AppIcon) -> some View {
        Button { pick(icon, byHand: true) } label: {
            VStack(spacing: 6) {
                Image(icon.preview).resizable().scaledToFit()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(5)
                    .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
                        .strokeBorder(theme.text, lineWidth: 2.5).opacity(icon == now ? 1 : 0))
                Text(icon.name).font(.footnote.weight(icon == now ? .bold : .regular)).foregroundStyle(theme.text)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(CleanTapStyle())
        .accessibilityLabel(icon.name)
        .accessibilityAddTraits(icon == now ? .isSelected : [])
        .accessibilityIdentifier("icon-\(icon.rawValue)")
    }

    private func pick(_ icon: AppIcon, byHand: Bool) {
        // One picked by hand stays.
        if byHand { matches = false }
        Task {
            if await AppIcon.use(icon) { now = AppIcon.now }
            else { model.say("The icon couldn’t be changed", icon: "exclamationmark.circle") }
        }
    }
}
