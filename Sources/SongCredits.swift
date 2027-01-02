import SwiftUI

/// Who wrote, played and made a song, in Spotify's own groups.
struct SongCredits: Equatable {
    struct Person: Equatable, Identifiable {
        let id: Int
        let name: String
        let roles: String
        /// The artist's id, for those with a page.
        var artist: String?

        var initials: String {
            let words = name.split(separator: " ")
            return [words.first, words.count > 1 ? words.last : nil].compactMap { $0?.first.map(String.init) }.joined().uppercased()
        }
    }
    struct Group: Equatable, Identifiable { let title: String; let people: [Person]; var id: String { title } }
    var groups: [Group] = []
    var sources: [String] = []

    /// Reads Spotify's answer without insisting on every field being there.
    init?(json text: String) {
        guard let data = text.data(using: .utf8), let all = try? JSONSerialization.jsonObject(with: data) as? Json.Dict else { return nil }
        for one in Json.dicts(all["roleCredits"]) {
            let people = Json.dicts(one["artists"]).enumerated().compactMap { n, person -> Person? in
                guard let name = person["name"] as? String, !name.isEmpty else { return nil }
                let uri = (person["uri"] as? String ?? "").split(separator: ":")
                return Person(id: n, name: name, roles: (person["subroles"] as? [String] ?? []).map(Self.words).joined(separator: ", "),
                              artist: uri.count == 3 && uri[1] == "artist" ? String(uri[2]) : nil)
            }
            let title = one["roleTitle"] as? String ?? ""
            if !people.isEmpty, !title.isEmpty, !groups.contains(where: { $0.title == title }) { groups.append(Group(title: title, people: people)) }
        }
        sources = (all["sourceNames"] as? [String] ?? []).filter { !$0.isEmpty }
        if groups.isEmpty { return nil }
    }

    /// "main artist" as "Main artist".
    private static func words(_ role: String) -> String { role.prefix(1).uppercased() + role.dropFirst() }
}

extension AppModel {
    /// Nil when Spotify has none for the song.
    func credits(of uri: String) async throws -> SongCredits? {
        if Demo.on { return SongCredits(json: Demo.credits) }
        guard let engine, signedInAs != nil else { throw URLError(.notConnectedToInternet) }
        return try await Task.detached { try engine.credits(link: uri) }.value.flatMap(SongCredits.init(json:))
    }
}

struct CreditsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    let track: Track
    /// Opens an artist's page, once this one is away.
    let open: (MusicItem) -> Void
    @State private var credits: SongCredits?
    @State private var album = PageInfo()
    @State private var state = Loading.on
    @State private var run = 0
    @State private var high: CGFloat?
    private enum Loading { case on, done, failed }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        Cover(url: track.cover, radius: 6).frame(width: 84, height: 84)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.name).font(.headline).foregroundStyle(theme.text).lineLimit(2)
                            Text(track.artists).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
                            Text([track.album, album.released ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(theme.dim).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .padding(.bottom, 8)
                    switch state {
                    case .on: LoadingNotice { run += 1 }
                    case .failed: Notice(text: "Couldn’t load the credits.") { run += 1 }
                    case .done:
                        if let credits { groups(credits) } else { Notice(text: "Spotify has no credits for this song.") }
                    }
                    if !album.rights.isEmpty || credits?.sources.isEmpty == false {
                        VStack(alignment: .leading, spacing: 4) {
                            if let from = credits?.sources, !from.isEmpty { Text("Source: " + from.joined(separator: ", ")) }
                            ForEach(album.rights, id: \.self) { Text($0) }
                        }
                        .font(.caption).foregroundStyle(theme.dim).padding(.top, 22)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fitRoom($high)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Credits").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
        .preferredColorScheme(theme.scheme)
        .fitSheet(high)
        .presentationBackground(theme.background)
        .task(id: run) {
            state = .on
            do { credits = try await model.credits(of: track.uri); state = .done } catch { if !Task.isCancelled { state = .failed } }
        }
        .task {
            if let id = track.albumId { album = await api.pageInfo(MusicItem(id: id, kind: .album, name: track.album, subtitle: "", cover: nil)) }
        }
    }

    private func groups(_ credits: SongCredits) -> some View {
        ForEach(credits.groups) { group in
            Heading(group.title, big: false).padding(.top, 20).padding(.bottom, 4)
            ForEach(group.people) { person in
                if let id = person.artist {
                    Button {
                        dismiss()
                        open(MusicItem(id: id, kind: .artist, name: person.name, subtitle: "Artist", cover: nil))
                    } label: { row(person) }
                    .buttonStyle(CleanTapStyle())
                    .accessibilityHint("Opens the artist").accessibilityIdentifier("creditArtist")
                } else { row(person).accessibilityElement(children: .combine) }
            }
        }
    }

    private func row(_ person: SongCredits.Person) -> some View {
        HStack(spacing: 12) {
            Text(person.initials).font(.footnote.weight(.semibold)).foregroundStyle(theme.text)
                .frame(width: 40, height: 40).background(theme.tile, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(.body).foregroundStyle(theme.text).lineLimit(1)
                if !person.roles.isEmpty { Text(person.roles).font(.caption).foregroundStyle(theme.dim).lineLimit(2) }
            }
            Spacer(minLength: 0)
            if person.artist != nil { Image(systemName: "chevron.right").accessibilityHidden(true).font(.footnote.weight(.semibold)).foregroundStyle(theme.dim) }
        }
        .padding(.vertical, 6).frame(minHeight: 52).contentShape(Rectangle())
    }
}

/// Now Playing grows out of the mini player and shrinks back into it, for
/// themes that ask for it. iOS does the moving, from iOS 18 on; before that
/// the page slides up as always.
enum Growing {
    static let id = "miniPlayer"
    static func on(_ theme: Theme) -> Bool {
        guard theme.playerGrows || Demo.grows else { return false }
        if #available(iOS 18.0, *) { return true } else { return false }
    }
}

extension View {
    @ViewBuilder func growsFrom(_ space: Namespace.ID, on: Bool) -> some View {
        if #available(iOS 18.0, *), on { navigationTransition(.zoom(sourceID: Growing.id, in: space)) } else { self }
    }
    @ViewBuilder func growsInto(_ space: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let space { matchedTransitionSource(id: Growing.id, in: space) } else { self }
    }
}
