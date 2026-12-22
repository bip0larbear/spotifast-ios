import SwiftUI

/// Keeps personal details off the screen unless asked for, like a game's
/// network page hiding your IP: a screenshot or screen share of Settings
/// shouldn't give away an account, a computer's address or a key.
enum Redact {
    /// The text with links, computer addresses, ports and long keys replaced by
    /// "•••", for messages that might quote them (a failed sign-in, say).
    static func text(_ s: String) -> String {
        var out = s
        let patterns = [
            #"[a-zA-Z][a-zA-Z0-9+.-]*://\S+"#,                         // links
            #"\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b"#,                      // IPv4, with a port
            #"\b[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+:\d{2,5}\b"#,           // host:port
            #"\b[a-zA-Z0-9-]+\.(ts\.net|local|lan|home|internal)\b"#,  // home / tailnet names
            #"\b[A-Za-z0-9_\-]{20,}\b"#,                               // keys, tokens, IDs
        ]
        for p in patterns {
            out = out.replacingOccurrences(of: p, with: "•••", options: .regularExpression)
        }
        return out
    }

    /// What a hidden value shows: the same dots whatever its length.
    static let dots = "••••••••"
}

/// A row whose value stays hidden until tapped, and hides itself again after
/// a while or when the app leaves the screen.
struct HiddenValue: View {
    let title: String
    let value: String
    @Environment(\.scenePhase) private var phase
    @State private var shown = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(shown ? value : Redact.dots)
                .foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
                .accessibilityIdentifier("hiddenValue-\(title)")
            Image(systemName: shown ? "eye.slash" : "eye")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(shown ? value : "Hidden")
        .accessibilityHint(shown ? "Hides it" : "Shows it")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
        .accessibilityIdentifier("hidden-\(title)")
        .onChange(of: phase) { _, now in if now != .active { hide() } }
        .onDisappear { hide() }
    }

    private func toggle() {
        if shown { hide(); return }
        shown = true
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { shown = false }
        }
    }

    private func hide() { hideTask?.cancel(); shown = false }
}

/// Covers a screen with personal details while the app isn't in front, so
/// the app switcher's snapshot doesn't show them.
struct PrivacyCover: ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.overlay {
            if phase != .active {
                Rectangle().fill(.regularMaterial).ignoresSafeArea()
                    .overlay(Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary))
                    .accessibilityIdentifier("privacyCover")
            }
        }
    }
}

extension View {
    func privacyCover() -> some View { modifier(PrivacyCover()) }
}
