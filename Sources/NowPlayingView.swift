import SwiftUI

struct NowPlayingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var showSpeed = false
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var drag: CGFloat = 0
    @State private var liked: Bool?
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth

    var body: some View {
        let base = (theme.tintsFromCover ? model.tint : nil) ?? theme.playerBase
        VStack(spacing: 0) {
            topBar
            Cover(url: model.coverUrl, radius: theme.coverRadius)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 320)
                .padding(.horizontal, 24).padding(.top, 20)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .offset(x: drag)
                .onTapGesture { if let track = currentTrack, track.albumId != nil { showGo { model.goToAlbum(track) } } }
                .gesture(
                    DragGesture(minimumDistance: 20)
                        .onChanged { drag = $0.translation.width / 3 }
                        .onEnded { value in
                            if value.translation.width < -80 { model.next() }
                            else if value.translation.width > 80 { model.previous() }
                            withAnimation(.spring()) { drag = 0 }
                        }
                )
            titleRow
            ScrubBar(clock: model.clock)
                .padding(.horizontal, 24).padding(.top, 16)
            controls
            footer
            Spacer(minLength: 8)
            LyricsPreview(clock: model.clock) { showLyrics = true }
                .padding(.horizontal, 12).padding(.bottom, 12)
        }
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: [base, theme.background], startPoint: .top, endPoint: .init(x: 0.5, y: 0.8))
                .ignoresSafeArea()
        )
        .background(theme.background.ignoresSafeArea())
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.height > 120, abs(value.translation.width) < value.translation.height / 2 { dismiss() }
            }
        )
        .overlay(alignment: .top) {
            if let text = model.toast {
                ToastLabel(text: text, icon: model.toastIcon).font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 60).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
        .sheet(isPresented: $showSpeed) { SpeedSheet() }
        .sheet(isPresented: $showQueue) { QueueView() }
        .fullScreenCover(isPresented: $showLyrics) { LyricsView() }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44) }
            Spacer()
            VStack(spacing: 1) {
                Text(model.playingFrom.isEmpty ? "NOW PLAYING" : "PLAYING FROM").font(.caption2).foregroundStyle(.white.opacity(0.7))
                if !model.playingFrom.isEmpty { Text(model.playingFrom).font(.footnote.weight(.bold)).lineLimit(1) }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if let source = model.playingSource, source.kind != .liked { showGo { model.openItem = source } }
            }
            Spacer()
            moreMenu
        }
        .padding(.horizontal, 12).padding(.top, 4)
    }

    private var titleRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(.title2.weight(.bold)).lineLimit(1)
                Button {
                    if let track = currentTrack, track.artistId != nil { showGo { model.goToArtist(track) } }
                } label: {
                    Text(model.artist).font(.body).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            Button { Task { await toggleLike() } } label: {
                Image(systemName: liked == true ? "heart.fill" : "heart")
                    .font(.title2)
                    .foregroundStyle(liked == true ? theme.switchOn : .white)
                    .opacity(liked == nil ? 0.5 : 1)
                    .hitTarget()
            }
        }
        .padding(.horizontal, 24).padding(.top, 18)
        .task(id: model.uri) { await loadLike() }
    }

    private var currentTrack: Track? {
        model.queue.indices.contains(model.index) ? model.queue[model.index] : nil
    }

    private var moreMenu: some View {
        Menu {
            if let track = currentTrack {
                Button { showAddTo(track) } label: { Label("Add to playlist…", systemImage: "text.badge.plus") }
                if track.albumId != nil { Button { showGo { model.goToAlbum(track) } } label: { Label("Go to album", systemImage: "square.stack") } }
                if track.artistId != nil { Button { showGo { model.goToArtist(track) } } label: { Label("Go to artist", systemImage: "music.mic") } }
                ShareLink(item: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? ""))!) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            Menu {
                ForEach([5, 15, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) minutes") { model.setSleep(minutes: minutes) }
                }
                Button("End of song") { model.setSleep(minutes: nil, atEndOfSong: true) }
                if model.sleepAt != nil || model.sleepAtEnd {
                    Button("Turn off", role: .destructive) { model.setSleep(minutes: nil) }
                }
            } label: { Label("Sleep timer", systemImage: "moon.zzz") }
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
        }
    }

    private func showGo(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
    }

    private func showAddTo(_ track: Track) {
        // The sheet lives on the main screen, under this one.
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.addTarget = track }
    }

    private func loadLike() async {
        liked = nil
        guard auth.connected, !model.uri.isEmpty else { return }
        let uri = model.uri
        let value = try? await api.isLiked(uri)
        if uri == model.uri { liked = value }
    }

    private func toggleLike() async {
        guard auth.connected else {
            Haptics.warning()
            model.say("Connect your library in Settings to like songs", icon: "exclamationmark.circle")
            return
        }
        // The check may have failed on a weak signal: ask again, then toggle.
        if liked == nil { await loadLike() }
        guard let was = liked else {
            Haptics.warning()
            model.say("Couldn't reach Spotify. Try again in a moment.", icon: "wifi.exclamationmark")
            return
        }
        liked = !was
        Haptics.success()
        model.say(was ? "Removed from Liked Songs" : "Added to Liked Songs", icon: was ? "heart.slash" : "heart.fill")
        do { try await api.setLiked(model.uri, !was) }
        catch {
            liked = was
            model.say(error.localizedDescription)
        }
    }

    private var controls: some View {
        HStack {
            Button { model.toggleShuffle() } label: {
                Image(systemName: "shuffle").foregroundStyle(model.shuffle ? theme.switchOn : .white).hitTarget()
            }
            Spacer()
            Button { model.previous() } label: { Image(systemName: "backward.fill").font(.title).hitTarget(56) }
            Spacer()
            Button { model.togglePause() } label: {
                Group { if model.loading { ProgressView().tint(.black).scaleEffect(1.3) } else { Image(systemName: model.playing ? "pause.fill" : "play.fill") } }
                    .font(.system(size: 32))
                    .foregroundStyle(.black)
                    .frame(width: 68, height: 68)
                    .background(.white, in: Circle())
            }
            Spacer()
            Button { model.next() } label: { Image(systemName: "forward.fill").font(.title).hitTarget(56) }
                .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
            Spacer()
            Button { model.cycleRepeat() } label: {
                Image(systemName: model.repeatMode == 2 ? "repeat.1" : "repeat").foregroundStyle(model.repeatMode == 0 ? .white : theme.switchOn).hitTarget()
            }
        }
        .font(.title3)
        .buttonStyle(.plain)
        .padding(.horizontal, 24).padding(.top, 10)
    }

    private var footer: some View {
        HStack {
            Button { showSpeed = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "speedometer")
                    Text(speedText).monospacedDigit()
                }
                .font(.footnote.weight(.semibold))
                .padding(.vertical, 6).padding(.horizontal, 11)
                .background(abs(model.speed - 1) > 0.001 ? theme.switchOn : Color.white.opacity(0.15), in: Capsule())
                .foregroundStyle(abs(model.speed - 1) > 0.001 ? Color.black : Color.white)
                .hitTarget()
            }
            Spacer()
            if let track = currentTrack, let id = track.uri.split(separator: ":").last, let url = URL(string: "https://open.spotify.com/track/" + id) {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").font(.title3).hitTarget() }
                    .padding(.trailing, 6)
            }
            Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3).hitTarget() }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24).padding(.top, 18)
    }

    private var speedText: String {
        let text = String(format: "%.2f", model.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
        return "\(text)×" + (model.reverb ? " · reverb" : "")
    }
}

/// The bar under the cover: drag to seek.
struct ScrubBar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    @State private var dragging = false
    @State private var value: Double = 0

    var body: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(get: { dragging ? value : clock.ms }, set: { value = $0 }),
                in: 0...max(1, model.durationMs)
            ) { editing in
                if editing { value = clock.ms; dragging = true }
                else { model.seek(toMs: value); dragging = false }
            }
            .tint(.white)
            HStack {
                Text(Int(dragging ? value : clock.ms).clock)
                Spacer()
                Text("-" + Int(max(0, model.durationMs - (dragging ? value : clock.ms))).clock)
            }
            .font(.caption).foregroundStyle(.white.opacity(0.72)).monospacedDigit()
        }
    }
}

/// The lyrics card at the foot of Now Playing: the lines glide as they are sung.
struct LyricsPreview: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    @StateObject private var lyrics = LyricsStore()
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Lyrics").font(.footnote.weight(.bold))
                if lyrics.loading {
                    Text("Looking for lyrics…").font(.title3.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                } else if lyrics.lines.isEmpty {
                    Text("No lyrics found").font(.title3.weight(.bold)).foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                } else if lyrics.synced {
                    GlideLyrics(lyrics: lyrics, clock: clock, fontSize: 21, spacing: 8, anchor: 0.33, interactive: false)
                        .frame(height: 78)
                        .allowsHitTesting(false)
                } else {
                    Text(lyrics.lines.first(where: { !$0.text.isEmpty })?.text ?? "")
                        .font(.title3.weight(.bold)).lineLimit(2)
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .task(id: model.uri) { await lyrics.load(model: model) }
    }
}
