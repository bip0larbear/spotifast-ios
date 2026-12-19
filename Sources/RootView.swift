import SwiftUI

enum RootTab: String, CaseIterable {
    case home = "Home", search = "Search", library = "Library"
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical.fill"
        }
    }
}

/// Home / Search / Library, the mini player above the tabs, and Now Playing.
struct RootView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @State private var tab: RootTab = .home
    @State private var showNow = false
    @State private var showSettings = false

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            ForEach(RootTab.allCases, id: \.self) { item in
                Group {
                    switch item {
                    case .home: HomeView(showSettings: $showSettings)
                    case .search: SearchView()
                    case .library: LibraryView(showSettings: $showSettings)
                    }
                }
                .opacity(tab == item ? 1 : 0)
                .allowsHitTesting(tab == item)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if model.hasTrack {
                    MiniPlayer { showNow = true }
                        .padding(.horizontal, 8).padding(.bottom, 6)
                }
                TabBar(tab: $tab)
            }
        }
        .overlay(alignment: .bottom) {
            if let text = model.toast {
                Text(text)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, model.hasTrack ? 150 : 100)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
        .fullScreenCover(isPresented: $showNow) { NowPlayingView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .task(id: auth.connected) { await library.load(api: api, force: true) }
    }
}

struct TabBar: View {
    @Environment(\.theme) private var theme
    @Binding var tab: RootTab
    var body: some View {
        HStack {
            ForEach(RootTab.allCases, id: \.self) { item in
                Button { tab = item } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.symbol).font(.system(size: 22))
                        Text(item.rawValue).font(.system(size: 10, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(tab == item ? theme.text : theme.dim)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8).padding(.bottom, 4)
        .background(theme.tabBar.background(.bar).ignoresSafeArea(edges: .bottom))
    }
}

struct MiniPlayer: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Cover(url: model.coverUrl, radius: 4).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.title).font(.footnote.weight(.semibold)).lineLimit(1)
                Text(model.artist).font(.caption).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { model.togglePause() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 8)
        .background((theme.tintsFromCover ? model.tint : nil) ?? theme.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .bottom) { MiniProgress(clock: model.clock) }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

}

struct MiniProgress: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    var body: some View {
        GeometryReader { geo in
            let fraction = model.durationMs > 0 ? min(1, max(0, clock.ms / model.durationMs)) : 0
            Capsule().fill(.white).frame(width: geo.size.width * fraction, height: 2)
        }
        .frame(height: 2).padding(.horizontal, 8)
    }
}
