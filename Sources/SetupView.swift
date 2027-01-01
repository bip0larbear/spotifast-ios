import SwiftUI

/// The first minute with the app: a look, the sign-in that plays, your
/// playlists. Only for someone new; every step but the look can wait.
@MainActor final class Setup: ObservableObject {
    static let shared = Setup()
    static let key = "setupDone"
    @Published private(set) var showing: Bool

    private init() {
        let settings = UserDefaults.standard
        showing = Demo.on ? ProcessInfo.processInfo.arguments.contains("-demoSetup")
            : Self.isNew(done: settings.bool(forKey: Self.key), theme: settings.string(forKey: "theme"),
                         signedIn: Keychain.load() != nil || Keychain.load(account: "web-tokens") != nil)
        if !showing, !Demo.on { settings.set(true, forKey: Self.key) }
    }

    /// Nobody who already used the app is asked again: not after an update, nor after installing it anew.
    nonisolated static func isNew(done: Bool, theme: String?, signedIn: Bool) -> Bool { !done && theme == nil && !signedIn }

    func finish() {
        if !Demo.on { UserDefaults.standard.set(true, forKey: Self.key) }
        withAnimation(.easeInOut(duration: 0.35)) { showing = false }
    }

    /// Ours first, then the three made after other players.
    static let looks: [Look] = [Look(theme: .cover), Look(theme: .midnight)]
        + Gallery.packed().filter { $0.id == "moving-glass" }.compactMap { spec in spec.theme().map { Look(theme: $0, spec: spec) } }
        + [Look(theme: .emberNight)]

    /// `spec`: one of the ready themes, which becomes yours when picked.
    struct Look { let theme: Theme; var spec: ThemeSpec? }
}

@MainActor enum Probe {
    static func has(_ word: String) -> Bool { ProcessInfo.processInfo.arguments.contains("-probe-" + word) }
    static var drawn = 0, sets: [String] = []
    static let label: UILabel = { let l = UILabel(frame: CGRect(x: 0, y: 40, width: 390, height: 60)); l.numberOfLines = 4; l.font = .systemFont(ofSize: 9); l.textColor = .white; l.backgroundColor = .black; l.accessibilityIdentifier = "probe"; return l }()
    static func say(_ text: String) {
        sets.append(text); label.text = "drawn \(drawn) | " + sets.suffix(12).joined(separator: " ")
        if label.superview == nil { DispatchQueue.main.async { PhoneShape.window?.addSubview(label) } }
    }
}

private struct PlainStep: View {
    @State private var n = 0
    var body: some View {
        let _ = { Probe.drawn += 1; Probe.say("p\(n)") }()
        Text("\(n)").foregroundStyle(.white).accessibilityIdentifier("setupLook")
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Probe.say("later"); n += 1 } }
    }
}

private struct MaybeAnim: ViewModifier {
    let page: Int
    func body(content: Content) -> some View {
        if Probe.has("noanim") { content } else { content.animation(.easeInOut(duration: 0.25), value: page) }
    }
}

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    private enum Step { case look, code, library }
    @State private var step = Demo.on && ProcessInfo.processInfo.arguments.contains("-demoKey") ? Step.library : .look

    var body: some View {
        ZStack {
            switch step {
            case .look where Probe.has("plain"): PlainStep()
            case .look where Probe.has("nobox"): LookStep { }
            case .look: Boxed { LookStep { go(model.signedInAs != nil && !Demo.on ? .library : .code) } }.transition(.opacity)
            case .code: Boxed { CodePage(later: { Setup.shared.finish() }) { go(.library) } }.transition(.opacity)
            case .library: Boxed { KeyPage(later: { Setup.shared.finish() }, done: { Setup.shared.finish() }) }.transition(.opacity)
            }
        }
        .preferredColorScheme(Probe.has("noscheme") ? nil : .dark)
    }

    private func go(_ next: Step) {
        if next == .library, auth.connected, !Demo.on { return Setup.shared.finish() }
        withAnimation(.easeInOut(duration: 0.3)) { step = next }
    }
}

// MARK: Pick your look

/// The real player with a sample song, one look to a page.
private struct LookStep: View {
    let done: () -> Void
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @ObservedObject private var tint = CoverTint.shared
    @EnvironmentObject private var model: AppModel
    @State private var spot: Int? = 0
    private var page: Int { spot ?? 0 }
    @State private var strip: CGFloat = 0

    private var looks: [Theme] { Setup.looks.map { $0.theme.inCover(tint) } }

    var body: some View {
        let looks = looks
        let _ = { Probe.drawn += 1; Probe.say("b\(spot ?? -1)/\(Int(strip))/\(tint.main == nil ? "-" : "c")") }()
        ZStack {
        // Not a page TabView: on iOS 26 it turns without saying to which page.
        if Probe.has("nopages") { Color.gray.onTapGesture { spot = page + 1 } } else {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
            ForEach(Array(looks.enumerated()), id: \.offset) { at, look in
                ZStack {
                    look.background
                    // The one you see and the ones beside it: four players at once are a lot for an older phone.
                    if abs(at - page) <= 1, !Probe.has("bare") { PhonePreview(look: look, foot: strip, sampleOnly: true) }
                }
                .containerRelativeFrame([.horizontal, .vertical])
                .contentShape(Rectangle())
                .id(at)
            }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $spot)
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .ignoresSafeArea()
        }
        }
        .overlay(alignment: .bottom) { if !Probe.has("nofoot"), looks.indices.contains(page) { foot(looks[page], of: looks) } }
        .onAppear { if !Probe.has("notint") { colour() }; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Probe.say("later"); strip += 1 } }
        .task { if !Probe.has("notask") { await play() } }
        .onDisappear {
            AppModel.sample.playing = false
            // Not the sample's colours on a Home with no song yet.
            if !model.hasTrack { tint.bright = nil; tint.main = nil; tint.color = nil }
        }
    }

    private func foot(_ look: Theme, of looks: [Theme]) -> some View {
        let own = look.coverEdges ? tint.main ?? tint.color : nil
        let ground = own.map { Color(uiColor: CalmColours.plain($0)).under(.black, 0.35) } ?? look.background.under(.black, 0.25)
        let button = own.map { Color(uiColor: CalmColours.lit(tint.bright ?? $0)) } ?? look.switchOn
        // "Ember", not which of its two looks.
        let name = look.name.components(separatedBy: " · ")[0]
        return VStack(spacing: 14) {
            HStack {
                Text(name).font(.headline).foregroundStyle(.white)
                Spacer()
                HStack(spacing: 8) {
                    ForEach(looks.indices, id: \.self) { Circle().fill(.white.opacity($0 == page ? 1 : 0.35)).frame(width: 7, height: 7) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Look").accessibilityValue("\(name), \(page + 1) of \(looks.count)")
            .accessibilityAdjustableAction { way in
                let next = min(looks.count - 1, max(0, page + (way == .increment ? 1 : -1)))
                withAnimation(.easeInOut(duration: 0.3)) { spot = next }
            }
            .accessibilityIdentifier("setupLook")
            SetupButton("Use this look", fill: button) { pick() }.accessibilityIdentifier("setupUseLook")
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, Probe.has("noshape") ? 8 : PhoneShape.insets.bottom > 0 ? 8 : 16)
        .frame(maxWidth: .infinity)
        .background(GeometryReader { room in
            // Down to the phone's foot, the home bar's room and all.
            let high = room.size.height + (Probe.has("noshape") ? 34 : PhoneShape.insets.bottom)
            Color.clear.onAppear { Probe.say("s\(Int(high))"); strip = high }.onChange(of: high) { _, high in strip = high }
        })
        .background(ground.ignoresSafeArea(edges: .bottom))
        .modifier(MaybeAnim(page: page))
    }

    private func pick() {
        guard Setup.looks.indices.contains(page) else { return }
        let look = Setup.looks[page]
        if let spec = look.spec {
            let mine = Gallery.own(spec)
            CustomThemes.shared.save(mine)
            themeId = mine.id
        } else {
            themeId = look.theme.id
        }
        done()
    }

    /// The sample moves as if it played, without a sound, and its cover colours the looks that follow one.
    private func colour() {
        guard let cover = Sample.cover, tint.color != cover.color else { return }
        tint.bright = cover.bright
        tint.main = cover.main
        tint.color = cover.color
        Probe.say("tint")
    }

    private func play() async {
        let sample = AppModel.sample
        sample.playing = !Probe.has("still")
        Probe.say("task")
        let start = Date(), from = sample.clock.ms
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            // The app starting up beside this clears them once.
            if !Probe.has("notint") { colour() }
            if Probe.has("noclock") { continue }
            sample.clock.ms = (from + Date().timeIntervalSince(start) * 1000).truncatingRemainder(dividingBy: max(1, sample.durationMs))
        }
    }
}

// MARK: One colour, one thing to do

struct SetupPaint {
    let ground: Color, lit: Color
    static let water = SetupPaint(ground: Color(red: 0.035, green: 0.33, blue: 0.27), lit: Color(red: 0.65, green: 0.93, blue: 0.83))
    static let ridge = SetupPaint(ground: Color(red: 0.16, green: 0.285, blue: 0.455), lit: Color(red: 0.74, green: 0.84, blue: 0.97))
}

/// A page of the setup: a plain colour out of one of our photos, the words
/// at the left, the buttons at the thumb.
struct SetupPage<Words: View, Foot: View>: View {
    let title: String
    let paint: SetupPaint
    @ViewBuilder let words: Words
    @ViewBuilder let foot: Foot

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.title.bold()).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                words
            }
            .frame(maxWidth: 520, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20).padding(.top, 44).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 4) { foot }
                .frame(maxWidth: 520)
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
                .frame(maxWidth: .infinity)
                .background(paint.ground)
        }
        .background(paint.ground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .tint(paint.lit)
    }
}

/// The page's one big button.
struct SetupButton: View {
    let title: String, fill: Color
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, fill: Color, action: @escaping () -> Void) { self.title = title; self.fill = fill; self.action = action }

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline)
                .foregroundStyle(CalmColours.lightness(UIColor(fill)) > 0.3 ? Color.black : .white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(CleanTapStyle())
    }
}

private struct LaterButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(CleanTapStyle()).foregroundStyle(.white)
            .accessibilityIdentifier("setupLater")
    }
}

// MARK: The sign-in that plays

/// A code to approve on Spotify's page. Goes on by itself once you have.
struct CodePage: View {
    @EnvironmentObject private var model: AppModel
    var laterTitle = "Later"
    let later: () -> Void
    let done: () -> Void
    @State private var showPage = false
    private let paint = SetupPaint.water

    var body: some View {
        SetupPage(title: model.phoneSignIn == nil && !model.busy ? "Sign in with Spotify" : "Approve this code on Spotify’s page", paint: .water) {
            if let sign = model.phoneSignIn {
                Text(sign.code)
                    .font(.system(size: 60, weight: .heavy)).monospacedDigit().kerning(2)
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .foregroundStyle(paint.lit)
                    .textSelection(.enabled)
                    .accessibilityLabel(sign.code.map(String.init).joined(separator: " "))
                    .accessibilityIdentifier("phoneSignInCode")
                    .padding(.vertical, 8)
                Text("This page moves on by itself once you’ve approved it. You need Spotify Premium.").foregroundStyle(.white)
            } else if model.busy {
                ProgressView("Asking Spotify for a code…").tint(.white).foregroundStyle(.white).padding(.top, 8)
            } else {
                Text(model.phoneSignInMessage.isEmpty ? "Spotify gives you a short code to approve on its page. You need Spotify Premium." : model.phoneSignInMessage)
                    .foregroundStyle(.white)
            }
            Text("Your password stays with Spotify.").foregroundStyle(paint.lit)
        } foot: {
            LaterButton(title: laterTitle, action: later)
            if model.phoneSignIn != nil {
                SetupButton("Open Spotify’s page", fill: paint.lit) { showPage = true }.accessibilityIdentifier("phoneSignInOpen")
            } else {
                SetupButton("Get a code", fill: paint.lit) { model.startPhoneSignIn() }
                    .disabled(model.busy).accessibilityIdentifier("phoneSignInStart")
            }
        }
        .onAppear { if model.phoneSignIn == nil, !model.busy { model.startPhoneSignIn() } }
        .onDisappear { model.cancelPhoneSignIn() }
        .onChange(of: model.signedInAs) { _, user in if user != nil { showPage = false; done() } }
        .sheet(isPresented: $showPage) {
            if let url = model.phoneSignIn.flatMap({ URL(string: $0.url) }) { SafariPage(url: url).ignoresSafeArea() }
        }
    }
}

// MARK: Your playlists

/// The key Spotify wants for reading your library: made once, by you.
struct KeyPage: View {
    @EnvironmentObject private var auth: SpotifyAuth
    var laterTitle = "Later"
    let later: () -> Void
    let done: () -> Void
    @State private var copied = false
    @State private var opened = false
    @State private var showPage = false
    @State private var key = ""
    @State private var wrong = false
    private let paint = SetupPaint.ridge
    private static let page = URL(string: "https://developer.spotify.com/dashboard/create")!

    /// A Client ID as Spotify shows it, whatever was copied around it.
    nonisolated static func key(in text: String) -> String? {
        let words = text.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.first { $0.count == 32 && $0.allSatisfy(\.isHexDigit) }.map(String.init)
    }

    var body: some View {
        SetupPage(title: "Show your playlists here", paint: .ridge) {
            Text("Spotify gives each listener their own key for this. It’s free, and you only do it once.").foregroundStyle(.white)
            VStack(spacing: 0) {
                row("Copy this address", SpotifyAuth.redirect, ticked: copied) {
                    Button { UIPasteboard.general.string = SpotifyAuth.redirect; copied = true } label: { act("Copy") }
                        .buttonStyle(CleanTapStyle()).accessibilityLabel("Copy the address").accessibilityIdentifier("setupCopy")
                }
                row("Create an app on Spotify’s page", "Any name and description. Put the address under Redirect URIs, tick Web API, then save.", ticked: opened) {
                    Button { showPage = true; opened = true } label: { act("Open") }
                        .buttonStyle(CleanTapStyle()).accessibilityLabel("Open Spotify’s page").accessibilityIdentifier("setupCreate")
                }
                row("Copy its Client ID", wrong ? "That isn’t a Client ID. It’s 32 letters and numbers." : "It’s on the app’s page there. Then come back and paste it.", ticked: !key.isEmpty) {
                    PasteButton(payloadType: String.self) { texts in
                        let found = Self.key(in: texts.first ?? "")
                        Task { @MainActor in key = found ?? ""; wrong = found == nil }
                    }
                    .labelStyle(.titleOnly).tint(.white.opacity(0.18)).accessibilityIdentifier("setupPaste")
                }
                Divider().overlay(.white.opacity(0.35))
            }
            .padding(.top, 4)
            if !auth.message.isEmpty, !auth.connected { Text(Redact.text(auth.message)).foregroundStyle(paint.lit) }
        } foot: {
            LaterButton(title: laterTitle, action: later)
            SetupButton(auth.busy ? "Connecting…" : "Connect", fill: paint.lit) { Task { await auth.connect(clientId: key) } }
                .disabled(key.isEmpty || auth.busy).accessibilityIdentifier("setupConnect")
        }
        .onAppear { auth.message = "" }
        .onChange(of: auth.connected) { _, on in if on { done() } }
        .sheet(isPresented: $showPage) { SafariPage(url: Self.page).ignoresSafeArea() }
    }

    private func act(_ word: String) -> some View {
        Text(word).font(.body.weight(.semibold)).foregroundStyle(paint.lit).frame(minWidth: 52, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
    }

    private func row<Act: View>(_ title: String, _ detail: String, ticked: Bool, @ViewBuilder act: () -> Act) -> some View {
        VStack(spacing: 0) {
            Divider().overlay(.white.opacity(0.35))
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(.body.weight(.semibold)).foregroundStyle(.white)
                        if ticked { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(paint.lit).accessibilityLabel("Done") }
                    }
                    Text(detail).font(.subheadline).foregroundStyle(paint.lit)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                act()
            }
            .padding(.vertical, 12)
        }
    }
}

/// The same page, opened later from Home, Library or Settings.
struct KeySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { KeyPage(laterTitle: "Close", later: { dismiss() }, done: { dismiss() }) }
}
