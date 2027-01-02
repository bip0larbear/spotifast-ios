import SwiftUI

/// What the "…" sheet can do for a song. A missing action leaves its row out.
struct SongActions {
    var share: URL?
    var addToPlaylist: () -> Void
    var addToQueue: () -> Void
    var goToQueue: () -> Void
    var goToAlbum: (() -> Void)?
    var goToArtist: (() -> Void)?
    var close: () -> Void
    var credits: () -> Void
}

/// The app's own "…" sheet, for themes whose menus are sheets (Spotify-like):
/// the song at the top, then big rows with outline icons. The sleep timer
/// opens inside it as a second page, not as an iOS menu.
struct SongActionsSheet: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    let track: Track
    let coverUrl: String?
    let actions: SongActions
    @State private var sleepPage = false
    @State private var asidePage = false
    @State private var high: CGFloat?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Divider().overlay(theme.dim.opacity(0.3)).padding(.vertical, 8)
                    if let url = actions.share {
                        ShareLink(item: url) { row("square.and.arrow.up", "Share") }
                            .accessibilityIdentifier("action-share")
                    }
                    button("text.badge.plus", "Save in playlist", id: "action-addToPlaylist", actions.addToPlaylist)
                    button("text.line.last.and.arrowtriangle.forward", "Add to queue", id: "action-addToQueue", actions.addToQueue)
                    button("list.bullet", "Go to queue", id: "action-goToQueue", actions.goToQueue)
                    if let go = actions.goToAlbum { button("square.stack", "Go to album", id: "action-goToAlbum", go) }
                    if let go = actions.goToArtist { button("music.mic", "Go to artist", id: "action-goToArtist", go) }
                    button("info.circle", "Credits", id: "action-credits", actions.credits)
                    if model.aside.has(track) {
                        button("arrow.uturn.backward", "Play it again in lists", id: "action-setAside") { actions.close(); model.bringBack(track) }
                    } else {
                        button("archivebox", "Skip in lists", id: "action-setAside") { asidePage = true }
                    }
                    button("moon.zzz", sleepTitle, id: "action-sleep") { sleepPage = true }
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
            }
            .fitRoom($high)
            .background(theme.background.ignoresSafeArea())
            .navigationDestination(isPresented: $sleepPage) { SleepTimerPage().cleanBack() }
            .navigationDestination(isPresented: $asidePage) { AsidePage(track: track, done: actions.close).cleanBack() }
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationBackground(theme.background)
        // The pages opened from it have a height of their own.
        .fitSheet(sleepPage || asidePage ? nil : high)
    }

    private var sleepTitle: String {
        if model.sleepAtEnd { return "Sleep timer: end of song" }
        if let at = model.sleepAt { return "Sleep timer: \(at.formatted(date: .omitted, time: .shortened))" }
        return "Sleep timer"
    }

    private var header: some View {
        HStack(spacing: 12) {
            Cover(url: coverUrl, radius: 4).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name).font(.headline).foregroundStyle(theme.text).lineLimit(1)
                Text([track.artists, track.album].filter { !$0.isEmpty }.joined(separator: " • "))
                    .font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 18) {
            Image(systemName: icon).accessibilityHidden(true).font(.system(size: 22, weight: .regular)).frame(width: 30)
            Text(title).font(.body).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.text)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private func button(_ icon: String, _ title: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { row(icon, title) }
            .accessibilityLabel(title)
            .accessibilityIdentifier(id)
    }
}

/// The sleep timer as a page of big rows, for sheet-style themes.
struct SleepTimerPage: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sleep timer").font(.title3.weight(.bold)).foregroundStyle(theme.text).padding(.bottom, 8)
                if let at = model.sleepAt {
                    Text("The music stops at \(at.formatted(date: .omitted, time: .shortened)).").font(.subheadline).foregroundStyle(theme.dim).padding(.bottom, 8)
                }
                ForEach([5, 15, 30, 45, 60], id: \.self) { minutes in
                    option("\(minutes) minutes", note: Self.stops(in: minutes), on: false) { model.setSleep(minutes: minutes) }
                }
                option("End of song", on: model.sleepAtEnd) { model.setSleep(minutes: nil, atEndOfSong: true) }
                if model.sleepAt != nil || model.sleepAtEnd {
                    option("Turn off timer", on: false, destructive: true) { model.setSleep(minutes: nil) }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20)
        }
        .background(theme.background.ignoresSafeArea())
    }

    /// The time it will be then.
    static func stops(in minutes: Int) -> String {
        Date().addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened)
    }

    private func option(_ title: String, note: String? = nil, on: Bool, destructive: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack {
                Text(title).font(.body).foregroundStyle(destructive ? Color.red : theme.text)
                Spacer()
                if let note { Text(note).font(.subheadline).monospacedDigit().foregroundStyle(theme.dim).accessibilityLabel("stops at \(note)") }
                if on { Image(systemName: "checkmark").accessibilityHidden(true).foregroundStyle(theme.switchOn) }
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("sleep-\(title)")
    }
}
