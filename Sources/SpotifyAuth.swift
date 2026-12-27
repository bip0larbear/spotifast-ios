import AuthenticationServices
import CryptoKit
import Security
import Foundation
import UIKit

enum WebError: LocalizedError {
    case notConnected
    case failed(String)
    /// The other device doesn't answer to Spotify (yet).
    case noDevice

    static let notAllowed = "Spotify won't allow that here."

    var errorDescription: String? {
        switch self {
        case .notConnected: return "The library isn't connected yet. Open Settings and connect it."
        case .failed(let message): return message
        case .noDevice: return "That device isn't answering. Open Spotify on it and try again."
        }
    }
}

/// Tells the sign-in sheet which window to appear over.
final class AnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            return scene?.keyWindow ?? scene?.windows.first ?? ASPresentationAnchor()
        }
    }
}

/// Signs the phone in to Spotify's Web API (library, playlists, search) with
/// the owner's own Spotify app, using the PKCE flow. Playback has its own sign-in
/// (the engine's); this one is only for browsing.
@MainActor
final class SpotifyAuth: ObservableObject {
    /// the owner adds exactly this address to his Spotify app's redirect URIs.
    static let redirect = "spotifast://auth"
    static let clientKey = "spotifyClientId"
    private static let account = "web-tokens"
    private static let scopes = [
        "playlist-read-private", "playlist-read-collaborative",
        "playlist-modify-public", "playlist-modify-private",
        "user-library-read", "user-library-modify",
        "user-read-private", "user-read-recently-played",
        // Your Spotify devices, to hand a song to your PC and take it back.
        "user-read-playback-state", "user-modify-playback-state",
        // The songs and artists you play most.
        "user-top-read",
        // The artists you follow, and following one.
        "user-follow-read", "user-follow-modify",
    ].joined(separator: " ")

    private struct Stored: Codable {
        var clientId: String
        var refresh: String
        var access: String
        var expires: Date
        /// What Spotify allowed; nil for a sign-in from before this was kept.
        var scope: String? = nil
    }

    /// Whether this sign-in may see and use your Spotify devices. False for
    /// a sign-in from before the devices permission: connect again.
    var canUseDevices: Bool {
        Demo.on || (stored?.scope?.contains("user-modify-playback-state") ?? false)
    }

    /// Whether this sign-in may see what you play most; else connect again.
    var canSeeTop: Bool { Demo.on || (stored?.scope?.contains("user-top-read") ?? false) }

    /// Whether this sign-in may see and change the artists you follow.
    var canFollow: Bool { Demo.on || (stored?.scope?.contains("user-follow-read") ?? false) }

    /// The app ID of the current sign-in, to connect again with it.
    var clientId: String? { stored?.clientId }

    @Published private(set) var connected = false
    @Published var message = ""
    @Published var busy = false

    private var stored: Stored?
    private var session: ASWebAuthenticationSession?
    private let anchor = AnchorProvider()

    init() {
        if Demo.on { connected = true; return }
        if let text = Keychain.load(account: Self.account),
           let saved = try? JSONDecoder().decode(Stored.self, from: Data(text.utf8)) {
            stored = saved
            connected = true
        }
    }

    func disconnect() {
        Keychain.delete(account: Self.account)
        stored = nil
        connected = false
        LikedCache.shared.reset()
        TrackLoads.shared.reset()
        Storage.removeOld(in: AnswerStore.shared.folder, days: -1)
        message = "Disconnected"
    }

    /// Opens Spotify's sign-in page and keeps what comes back.
    func connect(clientId rawId: String) async {
        let clientId = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clientId.count == 32, clientId.allSatisfy({ $0.isHexDigit }) else {
            message = "The client ID is 32 letters and numbers. Copy it from your Spotify app."
            return
        }
        busy = true
        defer { busy = false }
        let verifier = Self.randomVerifier()
        let challenge = Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomVerifier()
        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
        parts.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirect),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes),
        ]
        guard let url = parts.url else { return }
        do {
            let callback = try await signInPage(url)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let error = items.first(where: { $0.name == "error" })?.value {
                message = error == "access_denied" ? "Sign-in was cancelled" : "Spotify said: \(error)"
                return
            }
            guard items.first(where: { $0.name == "state" })?.value == state,
                  let code = items.first(where: { $0.name == "code" })?.value else {
                message = "Spotify's answer wasn't what the app expected"
                return
            }
            let reply = try await tokenRequest([
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": Self.redirect,
                "client_id": clientId,
                "code_verifier": verifier,
            ])
            let saved = Stored(
                clientId: clientId,
                refresh: reply.refresh ?? "",
                access: reply.access,
                expires: Date().addingTimeInterval(reply.expiresIn - 30),
                scope: reply.scope
            )
            keep(saved)
            message = "Connected"
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            message = "Sign-in was cancelled"
        } catch {
            message = "Couldn't connect: \(error.localizedDescription)"
        }
    }

    /// A token for api.spotify.com, refreshed when it ran out.
    /// One refresh at a time: Spotify replaces the refresh token each time it
    /// is used, so requests made together must share one refresh, not race.
    private var refreshing: Task<String, Error>?

    func accessToken() async throws -> String {
        guard let saved = stored else { throw WebError.notConnected }
        if saved.expires > Date() { return saved.access }
        if let refreshing { return try await refreshing.value }
        let task = Task { @MainActor () throws -> String in
            defer { self.refreshing = nil }
            guard var current = self.stored else { throw WebError.notConnected }
            let reply = try await self.tokenRequest([
                "grant_type": "refresh_token",
                "refresh_token": current.refresh,
                "client_id": current.clientId,
            ])
            current.access = reply.access
            current.expires = Date().addingTimeInterval(reply.expiresIn - 30)
            if let newRefresh = reply.refresh, !newRefresh.isEmpty { current.refresh = newRefresh }
            if let scope = reply.scope { current.scope = scope }
            self.keep(current)
            return current.access
        }
        refreshing = task
        return try await task.value
    }

    private func keep(_ saved: Stored) {
        stored = saved
        connected = true
        if let data = try? JSONEncoder().encode(saved) {
            Keychain.save(String(decoding: data, as: UTF8.self), account: Self.account)
        }
    }

    private func signInPage(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let web = ASWebAuthenticationSession(url: url, callbackURLScheme: "spotifast") { callback, error in
                if let callback { continuation.resume(returning: callback) }
                else { continuation.resume(throwing: error ?? WebError.failed("No answer from Spotify")) }
            }
            web.presentationContextProvider = anchor
            web.prefersEphemeralWebBrowserSession = false
            session = web
            if !web.start() { continuation.resume(throwing: WebError.failed("The sign-in page wouldn't open")) }
        }
    }

    private struct TokenReply {
        var access: String
        var refresh: String?
        var expiresIn: TimeInterval
        var scope: String?
    }

    private func tokenRequest(_ form: [String: String]) async throws -> TokenReply {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var parts = URLComponents()
        parts.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        let body = (parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        request.httpBody = Data(body.utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let access = json["access_token"] as? String else {
            let why = (json["error_description"] as? String) ?? (json["error"] as? String) ?? "no answer"
            throw WebError.failed("Spotify wouldn't sign in: \(why)")
        }
        return TokenReply(
            access: access,
            refresh: json["refresh_token"] as? String,
            expiresIn: (json["expires_in"] as? Double) ?? 3600,
            scope: json["scope"] as? String
        )
    }

    private static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64url(Data(bytes))
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
