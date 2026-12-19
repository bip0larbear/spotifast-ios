import SwiftUI

struct NowPlayingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var showSpeed = false
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var drag: CGFloat = 0

    var body: some View {
        let base = (theme.tintsFromCover ? model.tint : nil) ?? theme.tile
        VStack(spacing: 0) {
            topBar
            Cover(url: model.coverUrl, radius: theme.coverRadius)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 320)
                .padding(.horizontal, 24).padding(.top, 20)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .offset(x: drag)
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
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 12).padding(.top, 4)
    }

    private var titleRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.title).font(.title2.weight(.bold)).lineLimit(1)
            Text(model.artist).font(.body).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 18)
    }

    private var controls: some View {
        HStack {
            Button { model.toggleShuffle() } label: {
                Image(systemName: "shuffle").foregroundStyle(model.shuffle ? theme.switchOn : .white)
            }
            Spacer()
            Button { model.previous() } label: { Image(systemName: "backward.fill").font(.title) }
            Spacer()
            Button { model.togglePause() } label: {
                Image(systemName: model.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.black)
                    .frame(width: 68, height: 68)
                    .background(.white, in: Circle())
            }
            Spacer()
            Button { model.next() } label: { Image(systemName: "forward.fill").font(.title) }
                .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
            Spacer()
            Button { model.repeatAll.toggle() } label: {
                Image(systemName: "repeat").foregroundStyle(model.repeatAll ? theme.switchOn : .white)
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
                .background(.white.opacity(0.15), in: Capsule())
            }
            Spacer()
            Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3) }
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
                    GlideLyrics(lyrics: lyrics, clock: clock, fontSize: 21, spacing: 8, anchor: 0.3, interactive: false)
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
