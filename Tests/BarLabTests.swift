import SwiftUI
import XCTest
@testable import Spotifast

/// Which way of putting a page inside another keeps their top bars apart.
@MainActor final class BarLabTests: XCTestCase {
    private final class Holder: UIViewController {
        let inner = UIHostingController(rootView: AnyView(NavigationStack {
            Text("Page").navigationTitle("Inner").toolbar { ToolbarItem(placement: .topBarLeading) { Text("gear") } }
        }))
        var own: UIWindow?
        let mode: Int
        init(_ mode: Int) { self.mode = mode; super.init(nibName: nil, bundle: nil) }
        required init?(coder: NSCoder) { nil }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            let scene = view.window!.windowScene!
            switch mode {
            case 1:
                // A window of its own, as a view inside this one.
                let w = UIWindow(windowScene: scene)
                w.rootViewController = inner; w.frame = view.bounds; w.isHidden = false
                view.addSubview(w); own = w
            case 2, 3:
                // Made in a window elsewhere, then moved here (3: as a child).
                let w = UIWindow(windowScene: scene)
                w.rootViewController = inner; w.frame = CGRect(x: 2000, y: 0, width: 375, height: 667); w.isHidden = false
                w.layoutIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                    w.rootViewController = nil
                    if mode == 3 { addChild(inner) }
                    inner.view.frame = view.bounds
                    view.addSubview(inner.view)
                    if mode == 3 { inner.didMove(toParent: self) }
                    w.isHidden = true
                }
            case 4:
                // Inside a plain UIKit navigation controller with its bar hidden.
                let pages = UINavigationController(rootViewController: inner)
                pages.setNavigationBarHidden(true, animated: false)
                addChild(pages); pages.view.frame = view.bounds; view.addSubview(pages.view); pages.didMove(toParent: self)
            default:
                addChild(inner); inner.view.frame = view.bounds; view.addSubview(inner.view); inner.didMove(toParent: self)
            }
        }
    }
    private struct Hold: UIViewControllerRepresentable {
        let mode: Int
        func makeUIViewController(context: Context) -> Holder { Holder(mode) }
        func updateUIViewController(_ c: Holder, context: Context) {}
    }
    private func bars(in view: UIView) -> [UINavigationBar] {
        (view as? UINavigationBar).map { [$0] } ?? view.subviews.flatMap { bars(in: $0) }
    }

    func testWhichKeepsThemApart() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for mode in 0...4 {
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: NavigationStack { Hold(mode: mode).navigationTitle("Editor") })
            window.makeKeyAndVisible()
            for _ in 0..<2 {
                try await Task.sleep(nanoseconds: 1_300_000_000)
                print("BARLAB \(mode): " + bars(in: window).map { "\($0.topItem?.title ?? "-") hidden=\($0.isHidden) y=\(Int($0.frame.minY)) h=\(Int($0.frame.height))" }.joined(separator: " | "))
            }
            window.isHidden = true
        }
    }
}
