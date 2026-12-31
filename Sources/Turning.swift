import SwiftUI

/// The iPhone app is held upright, except for Now Playing: on its side it has
/// a page of its own (`NowPlayingView.sidePage`), and closing it stands the app
/// up again. An iPad turns everywhere.
final class Turning: NSObject, UIApplicationDelegate {
    /// Now Playing is open.
    @MainActor private static var open = false

    @MainActor static func mask(open: Bool, pad: Bool) -> UIInterfaceOrientationMask {
        pad ? .all : open ? .allButUpsideDown : .portrait
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.mask(open: Self.open, pad: ThisDevice.isPad)
    }

    /// Before the player closes: iOS stands the page under it up as part of that.
    @MainActor static func closing() { if !ThisDevice.isPad { open = false } }

    @MainActor static func allow(_ now: Bool) {
        guard !ThisDevice.isPad else { return }
        open = now
        // Once what opens or closes is there to be asked.
        DispatchQueue.main.async { tell() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { tell() }
        // A busy phone can still be opening the page then, and would leave it
        // upright in a hand that already holds the phone on its side.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if open == now { tell() } }
    }

    @MainActor private static func tell() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                var next = window.rootViewController
                while let page = next { page.setNeedsUpdateOfSupportedInterfaceOrientations(); next = page.presentedViewController }
            }
            if !open, scene.interfaceOrientation.isLandscape { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
        }
    }
}

/// Where things go on a phone on its side: the cover on the left, everything
/// else in one column on the right. In shares of the screen's height, so the
/// smallest iPhone has the same page.
struct SidePlaces: Equatable {
    /// Inside the safe area.
    let size: CGSize
    let insets: EdgeInsets

    /// A phone on its side: wide, and too low for the cover to stand over the
    /// controls. Not an iPad or an unfolded phone, which have room for more.
    static func fits(_ size: CGSize) -> Bool { size.width >= 560 && size.height < 480 && size.width > size.height * 1.3 }

    var full: CGFloat { size.height + insets.top + insets.bottom }
    var cover: CGFloat { min(full * 0.7, size.width * 0.37) }
    /// Tall videos show more of themselves in the same column.
    var video: CGSize { CGSize(width: cover, height: min(full - 44, cover * 1.25)) }
    var coverX: CGFloat { max(0, min(24, size.width * 0.034)) }
    /// The middle of the screen, not of the safe area.
    var middle: CGFloat { full / 2 - insets.top }
    var columnX: CGFloat { coverX + cover + min(38, size.width * 0.052) }
    var columnWidth: CGFloat { max(1, size.width - columnX - 14) }
    var handle: CGFloat { full * 0.085 - insets.top }
    /// The title moves up a little to make room for a list.
    func top(open: Bool, remote: Bool) -> CGFloat { full * (open ? 0.14 : remote ? 0.135 : 0.207) - insets.top }
    /// The foot of the buttons' row; the output's name hangs under it.
    var foot: CGFloat { min(size.height - 14, full * 0.862 - insets.top) }
    /// With a list open that name isn't there: the songs get its room.
    var openFoot: CGFloat { min(size.height - 6, full * 0.93 - insets.top) }
}

extension View {
    /// Still a sheet, with its handle, on a phone on its side: iOS would fill
    /// the screen with it there and take the pull down away.
    func sheetOnItsSide() -> some View { presentationCompactAdaptation(horizontal: .sheet, vertical: .sheet) }

    /// Told when the phone is turned while this covers the page under it, which
    /// doesn't hear of it itself.
    func tellsTurn(_ turned: @escaping () -> Void) -> some View {
        background(GeometryReader { geo in
            Color.clear.onChange(of: SidePlaces.fits(geo.size)) { _, side in if side { turned() } }
        })
    }
}
