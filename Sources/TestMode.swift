import SwiftUI

/// Themes > Edit > Test: the real app in the theme being made, on top of the
/// editor. The theme is only worn by this copy of the app, never set or saved,
/// so leaving any way at all (even iOS closing the app) changes nothing.
@MainActor final class TestMode: ObservableObject {
    static let shared = TestMode()

    enum Part: String, CaseIterable, Identifiable {
        case song, sample, none
        var id: String { rawValue }
    }

    @Published var on = false
    /// Now Playing as it looks when it's left alone.
    @Published var idle = false
    /// The Canvas shown: the song's own, a made-up one, or none.
    @Published var canvas = Part.song
    @Published var words = Part.song
    /// The album cover picked instead of the Canvas, for the test only.
    @Published var cover = false
    @Published private(set) var sampleVideo: URL?
    /// Leaving to save the theme and use it.
    var keeps = false

    func start() {
        idle = false; canvas = .song; words = .song; cover = false; keeps = false
        on = true
        Task { if sampleVideo == nil { sampleVideo = await Sample.canvas() } }
    }

    /// Shows the idle look at once. A song without a Canvas gets the made-up one.
    func rest(hasCanvas: Bool) {
        if canvas == .none || (canvas == .song && !hasCanvas) { canvas = .sample }
        cover = false
        idle = true
    }

    /// Words for the song playing, while a test asks for other than its own.
    var lyrics: [LyricLine]? {
        guard on else { return nil }
        switch words {
        case .song: return nil
        case .sample: return Sample.words
        case .none: return []
        }
    }
}

private struct TestingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// In the copy of the app that wears the theme being tested.
    var testing: Bool {
        get { self[TestingKey.self] }
        set { self[TestingKey.self] = newValue }
    }
}

/// The app itself, wearing the theme.
struct TestApp: View {
    let look: Theme
    let canSave: Bool

    var body: some View {
        RootView()
            .testHeader(canSave: canSave)
            .environment(\.testing, true)
            .environment(\.testCanSave, canSave)
            .environment(\.theme, look)
            .tint(look.text)
            .lettered(look)
            // Top bars and the text size are the whole app's: the theme's here, then back.
            .onAppear { BarTitles.use(look.barType) }
            .onDisappear { BarTitles.use(Theme.current(UserDefaults.standard.string(forKey: "theme") ?? Theme.midnight.id).barType) }
            .preferredColorScheme(look.scheme)
            .cleanTaps(ownMessages: true)
    }
}

private struct CanSaveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var testCanSave: Bool {
        get { self[CanSaveKey.self] }
        set { self[CanSaveKey.self] = newValue }
    }
}

extension View {
    /// "Test mode" over a full screen, pushing it down rather than covering it.
    func testHeader(canSave: Bool, show: Bool = true) -> some View {
        VStack(spacing: 0) {
            if show { TestBar(canSave: canSave) }
            self
        }
    }
}

/// The header of a test: back to the editor, the idle look, and the rest.
/// In the phone's own style, so it isn't taken for part of the theme.
private struct TestBar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var test = TestMode.shared
    @ObservedObject private var store = CanvasStore.shared
    @AppStorage(CanvasStore.onKey) private var canvasOn = true
    let canSave: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button { test.on = false } label: {
                Label("Editor", systemImage: "chevron.left").hitTarget()
            }
            .accessibilityLabel("Back to the editor").accessibilityIdentifier("testBack")
            Spacer(minLength: 4)
            Text("Test mode").fontWeight(.bold).lineLimit(1).accessibilityIdentifier("testTitle")
            Spacer(minLength: 4)
            Button(action: toggleIdle) {
                Text(test.idle ? "Show buttons" : "Idle look").lineLimit(1).fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.primary.opacity(0.14), in: Capsule())
                    .hitTarget()
            }
            .accessibilityIdentifier("testIdle")
            Menu {
                Picker("Canvas", selection: $test.canvas) {
                    Text("The song's Canvas").tag(TestMode.Part.song)
                    Text("Sample Canvas").tag(TestMode.Part.sample)
                    Text("No Canvas").tag(TestMode.Part.none)
                }
                Picker("Lyrics", selection: $test.words) {
                    Text("The song's lyrics").tag(TestMode.Part.song)
                    Text("Sample lyrics").tag(TestMode.Part.sample)
                    Text("No lyrics").tag(TestMode.Part.none)
                }
                Button { test.keeps = true; test.on = false } label: { Label("Save and use theme", systemImage: "checkmark") }
                    .disabled(!canSave)
            } label: {
                Image(systemName: "ellipsis.circle").font(.body).hitTarget()
            }
            .accessibilityLabel("Test options").accessibilityIdentifier("testOptions")
        }
        .font(.footnote.weight(.semibold))
        .fontDesign(.default).fontWidth(nil)
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background { Rectangle().fill(.bar).ignoresSafeArea(edges: .top) }
        .onChange(of: test.words) { LyricsStore.shared.reload(model: model) }
    }

    private func toggleIdle() {
        Haptics.tick()
        if test.idle { test.idle = false; return }
        guard model.hasTrack else { model.say("Play any song first", icon: "music.note"); return }
        test.rest(hasCanvas: canvasOn && store.file(for: model.uri) != nil)
    }
}

/// Now Playing goes to its idle look, and back, when the test's header says so.
struct TestIdle: ViewModifier {
    @Environment(\.testing) private var testing
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var test = TestMode.shared
    @Binding var bare: Bool
    let hasVideo: Bool
    /// This page has no idle look: the disc keeps its place, and on a wide
    /// screen the video stands beside the buttons.
    let never: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: bare) { _, now in if testing, test.idle != now { test.idle = now } }
            .onChange(of: "\(test.idle) \(hasVideo)", initial: true) {
                guard testing else { return }
                if test.idle, never {
                    test.idle = false
                    model.say("This look keeps its buttons on this screen", icon: "circle.circle")
                } else if bare != test.idle, hasVideo || !test.idle {
                    withAnimation(.easeInOut(duration: 0.4)) { bare = test.idle }
                }
            }
    }
}
