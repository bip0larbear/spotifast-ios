import SwiftUI

/// Themes other people sent in, looked through by hand before they are
/// listed. One plain file, read by `ThemeFile` like any shared theme: data
/// only, never a picture, address or script. The app carries a copy; a newer
/// one is looked for only when the page is opened, and nothing is sent.
enum Gallery {
    static let page = URL(string: "https://raw.githubusercontent.com/bip0larbear/spotifast-ios/main/Sources/gallery.json")!
    static let sendIn = URL(string: "https://github.com/bip0larbear/spotifast-ios/issues/new?template=theme.yml")!

    /// The copy inside the app.
    static func packed() -> [ThemeSpec] {
        guard let url = Bundle.main.url(forResource: "gallery", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
        return ThemeFile.readPack(data)
    }

    /// Any of them by its id, for pictures of the test app.
    static let shown: [Theme] = Demo.on ? packed().compactMap { $0.theme() } : []

    /// The newest list, or nil when it can't be had: the packed one stays.
    static func newest() async -> [ThemeSpec]? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: URLRequest(url: page, timeoutInterval: 10)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let found = ThemeFile.readPack(data)
        return found.isEmpty ? nil : found
    }

    /// Yours already, whatever it is called on this phone.
    static func isAdded(_ spec: ThemeSpec, in own: [ThemeSpec]) -> Bool {
        func plain(_ s: ThemeSpec) -> String {
            var s = s.filled()
            s.name = ""
            return ThemeFile.text(for: s)
        }
        let wanted = plain(spec)
        return own.contains { plain($0) == wanted }
    }

    /// Under a new id, so it can't take the place of another theme.
    static func own(_ spec: ThemeSpec) -> ThemeSpec {
        var spec = spec
        spec.id = "own-" + UUID().uuidString.prefix(8).lowercased()
        return spec
    }
}

/// Settings > Themes > More themes.
struct ThemeGallery: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var model: AppModel
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @ObservedObject private var custom = CustomThemes.shared
    @State private var specs: [ThemeSpec] = []
    @State private var looking: Pick?

    private struct Pick: Identifiable {
        let spec: ThemeSpec
        var id: String { spec.id }
    }

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(specs, id: \.id) { spec in
                    if let look = spec.theme() { tile(spec, look, spec.looks()) }
                }
            }
            .padding(16)
            VStack(alignment: .leading, spacing: 10) {
                Text("Made one you like? Send it in and it can be listed here. That opens a page on GitHub, where you need an account.")
                    .font(.caption).foregroundStyle(theme.dim)
                Chip(title: "Send in a theme") { openURL(Gallery.sendIn) }
                    .accessibilityIdentifier("sendInTheme")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.bottom, 20)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("More themes")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if specs.isEmpty { specs = Gallery.packed() }
            guard !Demo.on, let new = await Gallery.newest(), new != specs else { return }
            specs = new
        }
        .sheet(item: $looking) { pick in
            AddThemeView(start: pick.spec) { spec in
                let mine = Gallery.own(spec)
                custom.save(mine)
                themeId = mine.id
                model.say("Added \(mine.name)", icon: "checkmark.circle.fill")
            }
        }
    }

    private func tile(_ spec: ThemeSpec, _ look: Theme, _ looks: [Theme]) -> some View {
        let added = Gallery.isAdded(spec, in: custom.specs)
        return Button { looking = Pick(spec: spec) } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    ThemePreview(look: looks.first { $0.scheme == .dark } ?? look)
                    // Both looks, split corner to corner, as on Themes.
                    if looks.count > 1, let light = looks.first(where: { $0.scheme == .light }) {
                        ThemePreview(look: light).mask(DiagonalHalf())
                    }
                }
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.dim.opacity(0.3), lineWidth: 1))
                PagePicture(look: look)
                Text(spec.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1)
                Text(added ? "Added" : spec.detail ?? "").font(.caption).foregroundStyle(theme.dim).lineLimit(2)
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(spec.name). \(added ? "Added" : spec.detail ?? "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("gallery-\(spec.id)")
    }
}
