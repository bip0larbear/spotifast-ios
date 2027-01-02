import CoreImage.CIFilterBuiltins
import SwiftUI

/// A theme as a code to scan. The iPhone's own Camera reads it and opens the
/// app, so the app never asks for the camera. The code holds the theme itself,
/// squeezed: nothing is sent anywhere. What comes in is read by `ThemeFile` like
/// any shared theme (data only, known parts only), and is only shown until you tap Add.
enum ThemeCode {
    /// Its own scheme, so a link from outside can never be one of the app's other links.
    static let scheme = "spotifast-theme"
    /// More than this makes dots too fine to scan off a phone.
    static let longest = 1400

    /// The link in the code, or nil if the theme has too many parts for one.
    static func link(for spec: ThemeSpec) -> URL? {
        guard let fields = try? JSONSerialization.jsonObject(with: Data(ThemeFile.text(for: spec).utf8)),
              let plain = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes]),
              let small = try? (plain as NSData).compressed(using: .zlib) as Data else { return nil }
        let word = small.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let link = "\(scheme)://add/\(word)"
        return link.count <= longest ? URL(string: link) : nil
    }

    static func isOne(_ url: URL) -> Bool { url.scheme?.lowercased() == scheme }

    /// The theme in a link, or nil for anything that isn't one.
    static func read(_ url: URL) -> ThemeSpec? {
        guard isOne(url), url.host() == "add", url.absoluteString.utf8.count <= longest, url.pathComponents.count == 2 else { return nil }
        var word = url.lastPathComponent.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while word.count % 4 != 0 { word += "=" }
        guard let small = Data(base64Encoded: word), !small.isEmpty,
              let plain = try? (small as NSData).decompressed(using: .zlib) as Data,
              plain.count <= ThemeFile.maxBytes, let text = String(data: plain, encoding: .utf8),
              text.first == "{", case .success(let found) = ThemeFile.read(text) else { return nil }
        return found.spec
    }

    /// Black dots on white with the white edge a camera looks for, in any theme.
    static func picture(_ link: URL, side: CGFloat = 900) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.absoluteString.utf8)
        filter.correctionLevel = "L"
        guard let dots = filter.outputImage, let image = CIContext().createCGImage(dots, from: dots.extent) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        // Whole pixels for every dot, so none is blurred.
        let edge = 4, dot = max(1, Int(side) / (image.width + 2 * edge)), full = CGFloat((image.width + 2 * edge) * dot)
        return UIGraphicsImageRenderer(size: CGSize(width: full, height: full), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: full, height: full))
            context.cgContext.interpolationQuality = .none
            let inner = CGFloat(image.width * dot)
            UIImage(cgImage: image).draw(in: CGRect(x: CGFloat(edge * dot), y: CGFloat(edge * dot), width: inner, height: inner))
        }
    }
}

/// Themes, "…" on one of yours, "Show a code to scan".
struct ThemeCodeSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let spec: ThemeSpec
    private let code: UIImage?

    init(spec: ThemeSpec) {
        self.spec = spec
        code = ThemeCode.link(for: spec).flatMap { ThemeCode.picture($0) }
    }

    @State private var high: CGFloat?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let code {
                        Image(uiImage: code).resizable().interpolation(.none).scaledToFit()
                            .frame(maxWidth: 340)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .accessibilityLabel("Code for \(spec.name)")
                            .accessibilityIdentifier("themeCode")
                        Text("On the other phone, open the Camera, point it at this code and tap the link. That phone needs Spotifast too.")
                            .font(.subheadline).foregroundStyle(theme.text)
                        Text("Holds the colors and parts only. Never your picture, account or music.")
                            .font(.caption).foregroundStyle(theme.dim)
                        ShareLink(item: Image(uiImage: code), preview: SharePreview(spec.name, image: Image(uiImage: code))) {
                            Label("Share the picture", systemImage: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.text)
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(theme.tile, in: Capsule())
                        }
                        .accessibilityIdentifier("shareThemeCode")
                    } else {
                        Text("This theme has too many parts to fit in a code. Open it with Edit and use Share theme instead.")
                            .font(.subheadline).foregroundStyle(theme.text)
                            .accessibilityIdentifier("themeCodeTooBig")
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .fitRoom($high)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(spec.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
        .tint(theme.text)
        .fitSheet(high, usual: [.large])
    }
}

/// A theme that came in by a code: shown first, added only by a tap. It goes on
/// top of whatever is open and closes nothing, so a theme being made isn't lost.
@MainActor enum ThemeArrival {
    private static weak var shown: UIViewController?
    private static var waiting: Task<Void, Never>?

    /// A theme's code was scanned, or its link tapped: in the app or still in the setup.
    static func show(_ spec: ThemeSpec?, wearing theme: Theme, _ model: AppModel, _ auth: SpotifyAuth, _ api: SpotifyAPI, _ library: Library) {
        guard let spec else { return model.say("That code isn’t a Spotifast theme", icon: "exclamationmark.triangle") }
        show {
            let page = UIHostingController(rootView: IncomingTheme(spec: spec).cleanTaps()
                .environmentObject(model).environmentObject(auth).environmentObject(api).environmentObject(library)
                .environment(\.theme, theme).tint(theme.text).lettered(theme))
            page.overrideUserInterfaceStyle = theme.scheme == .light ? .light : .dark
            return page
        }
    }

    /// `page` is made once the app can show it: a code may have started the app,
    /// and iOS drops a page that comes before the screen is ready.
    static func show(_ page: @escaping () -> UIViewController) {
        waiting?.cancel()
        waiting = Task { @MainActor in
            for _ in 0..<200 {
                if let old = shown, old.presentingViewController != nil {
                    if !old.isBeingDismissed { old.dismiss(animated: false) }
                } else if let top = ready() {
                    let next = page()
                    shown = next
                    top.present(next, animated: true)
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }
        }
    }

    /// As tall as what's in it, as the app's other sheets (`FitSheet`): UIKit opened this one.
    static func fit(_ high: CGFloat?) {
        guard let high, let sheet = shown?.sheetPresentationController, !ThisDevice.isPad else { return }
        sheet.prefersGrabberVisible = true
        sheet.animateChanges {
            sheet.detents = high < PhoneShape.size.height * 0.84 ? [.custom { _ in max(180, high) }] : [.large()]
        }
    }

    /// The page in front, once nothing is coming, going or asking.
    private static func ready() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
              var top = (scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first)?.rootViewController,
              top.viewIfLoaded?.window != nil else { return nil }
        while let next = top.presentedViewController {
            if next.isBeingDismissed || next.isBeingPresented || next is UIAlertController { return nil }
            top = next
        }
        return top
    }
}

/// Shows it, keeps it on Add and puts it to use.
struct IncomingTheme: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("theme") private var themeId = Theme.midnight.id
    let spec: ThemeSpec

    var body: some View {
        AddThemeView(start: spec, measured: { ThemeArrival.fit($0) }) { spec in
            CustomThemes.shared.save(spec)
            themeId = spec.id
            model.say("Added \(spec.name)", icon: "checkmark.circle.fill")
        }
    }
}
