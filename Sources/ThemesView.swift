import SwiftUI

/// Settings > Themes: a little phone for every theme, drawn in its own
/// colours (home grid, mini player, tab bar), and a tap picks it.
struct ThemesView: View {
    @Environment(\.theme) private var theme
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @ObservedObject private var custom = CustomThemes.shared
    @State private var editing: ThemeEdit?

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                newTile
                ForEach(custom.themes) { item in tile(item, own: true) }
                ForEach(Theme.all) { item in tile(item, own: false) }
            }
            .padding(16)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("Themes")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $editing) { ThemeEditor(edit: $0).cleanBack() }
    }

    /// Opens the editor on a copy of the theme in use.
    private var newTile: some View {
        Button { editing = .new(from: Theme.named(themeId)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.dim.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .frame(height: 220)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.title.weight(.semibold))
                            Text("New theme").font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(theme.text)
                    }
                Text("Make your own").font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                Text("Start from any theme, then mix its parts").font(.caption).foregroundStyle(theme.dim).lineLimit(2)
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("New theme")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("newTheme")
    }

    private func tile(_ item: Theme, own: Bool) -> some View {
        let chosen = Theme.named(themeId).id == item.id
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.25)) { themeId = item.id } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    ThemePreview(look: item)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(chosen ? theme.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1)
                        )
                    HStack(spacing: 6) {
                        Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1)
                        if chosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.switchOn) }
                    }
                    Text(item.detail).font(.caption).foregroundStyle(theme.dim).lineLimit(2)
                }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(item.name). \(item.detail)")
            .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("theme-\(item.id)")
            if own, let spec = custom.spec(item.id) {
                Button { editing = ThemeEdit(spec: spec, isNew: false) } label: {
                    Label("Edit", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(minHeight: 32)
                        .background(theme.tile, in: Capsule())
                        .foregroundStyle(theme.text)
                }
                .accessibilityLabel("Edit \(item.name)")
                .accessibilityIdentifier("edit-\(item.id)")
            }
        }
    }
}

/// A small, static drawing of the app in one theme's colours.
struct ThemePreview: View {
    let look: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Capsule().fill(look.text.opacity(0.85)).frame(width: 54, height: 7).padding(.top, 12)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                ForEach(0..<6, id: \.self) { i in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: min(look.tileRadius, 3)).fill(i == 0 ? look.switchOn : look.dim.opacity(0.45))
                            .frame(width: 14, height: 14)
                        Capsule().fill(look.text.opacity(i == 1 ? 1 : 0.7)).frame(height: 4)
                    }
                    .padding(4)
                    .background(look.tile, in: RoundedRectangle(cornerRadius: min(look.tileRadius, 4)))
                }
            }
            Capsule().fill(look.text.opacity(0.75)).frame(width: 40, height: 6).padding(.top, 4)
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: min(look.coverRadius, 4)).fill(look.tile).aspectRatio(1, contentMode: .fit)
                }
            }
            Spacer(minLength: 0)
            // The theme's seek bar.
            Group {
                if look.seekBar == .arc {
                    ZStack {
                        ArcShape(start: 150, sweep: 240).stroke(Color.white.opacity(0.25), lineWidth: 2)
                        ArcShape(start: 150, sweep: 96).stroke(look.switchOn, lineWidth: 2)
                    }
                    .frame(width: 22, height: 22)
                } else {
                    SeekPreview(look: look)
                }
            }
            .frame(height: 16)
            .padding(6)
            .background(look.playerBase, in: RoundedRectangle(cornerRadius: 5))
            // Mini player and tab bar.
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2).fill(look.dim.opacity(0.5)).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(Color.white.opacity(0.9)).frame(width: 40, height: 4)
                    Capsule().fill(look.switchOn).frame(width: 28, height: 3)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.white)
            }
            .padding(5)
            .background(look.playerBase, in: RoundedRectangle(cornerRadius: 5))
            HStack {
                ForEach(["house.fill", "magnifyingglass", "books.vertical"], id: \.self) { name in
                    Image(systemName: name).font(.system(size: 9))
                        .foregroundStyle(name == "house.fill" ? look.text : look.dim)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            .background(look.tabBar)
        }
        .padding(.horizontal, 8)
        .frame(height: 220)
        .background(look.background)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityHidden(true)
    }
}
