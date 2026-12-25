import SafariServices
import SwiftUI

/// Signing in to play on the phone alone, with no computer: Spotify gives a
/// short code, the owner approves it on Spotify's own page (their password
/// goes to Spotify, never to Spotifast), and the app signs itself in.
struct PhoneSignInSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var showPage = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: "person.crop.circle.badge.checkmark").accessibilityHidden(true)
                    .font(.system(size: 56)).foregroundStyle(theme.switchOn)
                Text("Sign in with Spotify").font(.title2.weight(.bold))
                if let sign = model.phoneSignIn {
                    Text("Approve this code on Spotify’s page. Spotifast signs in by itself once you do.")
                        .font(.subheadline).foregroundStyle(theme.dim).multilineTextAlignment(.center)
                    Text(sign.code)
                        .font(.system(size: 40, weight: .heavy, design: .monospaced)).kerning(6)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("phoneSignInCode")
                    Button { showPage = true } label: {
                        Text("Open Spotify’s page").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
                    .accessibilityIdentifier("phoneSignInOpen")
                    ProgressView("Waiting for you to approve…").foregroundStyle(theme.dim)
                } else if model.busy {
                    ProgressView("Asking Spotify for a code…")
                } else {
                    Text(model.phoneSignInMessage.isEmpty ? "Spotify will give you a short code to approve on its page."
                                                          : model.phoneSignInMessage)
                        .font(.subheadline).foregroundStyle(theme.dim).multilineTextAlignment(.center)
                    Button { model.startPhoneSignIn() } label: {
                        Text("Get a code").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
                    .accessibilityIdentifier("phoneSignInStart")
                }
                Spacer()
                Text("Your password goes to Spotify only. Spotifast never sees it.")
                    .font(.footnote).foregroundStyle(theme.dim).multilineTextAlignment(.center)
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .onAppear { if model.phoneSignIn == nil, !model.busy { model.startPhoneSignIn() } }
        .onDisappear { model.cancelPhoneSignIn() }
        .onChange(of: model.signedInAs) { _, user in if user != nil { dismiss() } }
        .sheet(isPresented: $showPage) {
            if let url = model.phoneSignIn.flatMap({ URL(string: $0.url) }) {
                SafariPage(url: url).ignoresSafeArea()
            }
        }
        .onChange(of: model.signedInAs) { _, user in if user != nil { showPage = false } }
    }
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
