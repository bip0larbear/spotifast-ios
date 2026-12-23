import SwiftUI

/// One part of a song, played over and over: to learn it, or because it's the best bit.
struct SongPart: Equatable {
    let uri: String
    var from: Double
    var to: Double

    /// Shorter than this isn't music any more, and would jump all the time.
    static let shortest = 2000.0
    /// The song's very end is left alone: there the next song takes over.
    static let tail = 1500.0

    /// Moves one end, pushing the other along when they'd meet.
    mutating func set(from new: Double, total: Double) {
        from = min(max(0, new), max(0, total - Self.tail - Self.shortest))
        to = max(to, from + Self.shortest)
    }

    mutating func set(to new: Double, total: Double) {
        to = max(min(new, total - Self.tail), Self.shortest)
        from = max(0, min(from, to - Self.shortest))
    }

    /// Fifteen seconds from where the song is now, to start with.
    static func start(uri: String, at ms: Double, total: Double) -> SongPart {
        var part = SongPart(uri: uri, from: 0, to: 0)
        part.set(from: ms, total: total)
        part.set(to: part.from + 15_000, total: total)
        return part
    }

    static func fits(_ total: Double) -> Bool { total >= shortest + tail + 1000 }
}

/// "Repeat a part": where it starts and ends, by a second at a time or at the
/// spot playing now.
struct PartPage: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        List {
            if let part = model.part {
                Section {
                    end("Starts at", part.from, id: "partFrom") { ms in change { $0.set(from: ms, total: model.durationMs) } }
                    end("Ends at", part.to, id: "partTo") { ms in change { $0.set(to: ms, total: model.durationMs) } }
                } footer: {
                    Text("Now at \(Int(clock.ms).clock). The part repeats until you turn it off or another song plays.").monospacedDigit()
                }
                Section {
                    Button("Stop repeating", role: .destructive) { model.part = nil; dismiss() }
                        .accessibilityIdentifier("partStop")
                }
            } else {
                Text("Nothing is playing.").foregroundStyle(theme.dim)
            }
        }
        .navigationTitle("Repeat a part")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Color.sheetDark)
        .onAppear {
            if model.part == nil, !model.uri.isEmpty, SongPart.fits(model.durationMs) {
                model.part = .start(uri: model.uri, at: clock.ms, total: model.durationMs)
            }
        }
    }

    private func change(_ edit: (inout SongPart) -> Void) {
        guard var part = model.part else { return }
        edit(&part)
        Haptics.tick()
        model.part = part
    }

    private func end(_ title: String, _ ms: Double, id: String, set: @escaping (Double) -> Void) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text(title).foregroundStyle(theme.text)
                Spacer()
                Text(Int(ms).clock).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(theme.text)
                    .accessibilityIdentifier(id)
            }
            HStack(spacing: 10) {
                small("−1 s", "\(title), one second earlier") { set(ms - 1000) }
                small("+1 s", "\(title), one second later") { set(ms + 1000) }
                Spacer()
                small("Use now", "\(title), where the song is now") { set(clock.ms) }
            }
        }
        .padding(.vertical, 4)
    }

    private func small(_ title: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
                .foregroundStyle(theme.text)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(theme.dim.opacity(0.22), in: Capsule())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel(label)
    }
}

/// The same page as a sheet, from the pill on Now Playing.
struct PartSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let clock: PlaybackClock

    var body: some View {
        NavigationStack {
            PartPage(clock: clock)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .tint(theme.text)
        .preferredColorScheme(.dark)
    }
}

/// Shows, between the song's times, that a part repeats. A tap changes it.
struct PartPill: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @State private var open = false

    var body: some View {
        if let part = model.part, part.uri == model.uri {
            Button { open = true } label: {
                Label("\(Int(part.from).clock) – \(Int(part.to).clock)", systemImage: "repeat")
                    .font(.caption.weight(.bold)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(theme.switchOn.ink(preferring: .black))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(theme.switchOn, in: Capsule())
                    .hitTarget()
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel("Repeats from \(Int(part.from).clock) to \(Int(part.to).clock)")
            .accessibilityIdentifier("partPill")
            .sheet(isPresented: $open) { PartSheet(clock: model.clock).cleanTaps().environment(\.theme, theme.onDark) }
        }
    }
}
