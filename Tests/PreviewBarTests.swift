import SwiftUI
import XCTest
@testable import Spotifast

/// The editor's small screens keep the top bar the real ones have.
@MainActor final class PreviewBarTests: XCTestCase {
    private func tree(_ controller: UIViewController, _ depth: Int = 0) -> String {
        var line = String(repeating: "  ", count: depth) + "\(type(of: controller))".prefix(60) + " \(controller.view.frame) safe \(controller.view.safeAreaInsets)"
        if let pages = controller as? UINavigationController {
            line += " BAR hidden=\(pages.isNavigationBarHidden) \(pages.navigationBar.frame) title=\(pages.topViewController?.navigationItem.title ?? "-") right=\(pages.topViewController?.navigationItem.trailingItemGroups.count ?? 0) window=\(pages.navigationBar.window != nil)"
        }
        return ([line] + controller.children.map { tree($0, depth + 1) }).joined(separator: "\n")
    }

    private func bars(in view: UIView) -> [UINavigationBar] {
        (view as? UINavigationBar).map { [$0] } ?? view.subviews.flatMap { bars(in: $0) }
    }

    func testTheSmallLibraryHasItsOwnBar() async throws {
        let auth = SpotifyAuth()
        let page = NavigationStack {
            PhonePreview(look: .midnight, screen: .library) { _ in }
                .navigationTitle("Editor").navigationBarTitleDisplayMode(.inline)
        }
        .environmentObject(AppModel.sample).environmentObject(auth).environmentObject(SpotifyAPI(auth: auth)).environmentObject(Library())
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: page)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 2_500_000_000)
        let all = bars(in: window)
        print("PREVIEW TREE\n" + tree(window.rootViewController!))
        for bar in all { print("PREVIEW BAR \(bar.topItem?.title ?? "-") hidden=\(bar.isHidden) alpha=\(bar.alpha) \(bar.frame) next=\(String(describing: bar.delegate).prefix(70))") }
        XCTAssertTrue(all.contains { !$0.isHidden && $0.topItem?.title == "Your Library" }, "the small Library has no bar of its own")
        XCTAssertEqual(all.first { $0.topItem?.title == "Editor" }?.topItem?.title, "Editor", "the editor lost its title")
    }
}
