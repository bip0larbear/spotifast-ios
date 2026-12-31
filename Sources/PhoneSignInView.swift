import SafariServices
import SwiftUI

/// Signing in to play on the phone alone, with no computer: Spotify gives a
/// short code, the owner approves it on Spotify's own page (their password
/// goes to Spotify, never to Spotifast), and the app signs itself in.
struct PhoneSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { CodePage(laterTitle: "Close", later: { dismiss() }, done: { dismiss() }) }
}

/// Spotify's page inside the app, so the app keeps waiting while it's open.
struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// On Home when the phone has no sign-in to play with.
struct SignInCard: View {
    @Environment(\.theme) private var theme
    @State private var show = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sign in to play").font(.headline)
            Text("Spotifast isn’t signed in to play music on this \(ThisDevice.word). Sign in with Spotify here; no computer needed.")
                .font(.subheadline).foregroundStyle(theme.dim)
            Button("Sign in with Spotify") { show = true }
                .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
                .accessibilityIdentifier("signInCard")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(16)
        .sheet(isPresented: $show) { PhoneSignInSheet() }
    }
}
