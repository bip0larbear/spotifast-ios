import XCTest
import SwiftUI
import UIKit
@testable import Spotifast

/// Words on bar buttons and pills stay on one line in every theme's font and
/// at large text sizes: a wide serif once wrapped Settings' Done into
/// "Don / e" inside its toolbar pill.
@MainActor
final class BarButtonTests: XCTestCase {
    private let titles = ["Done", "Close", "Save", "Cancel", "Edit", "Add", "Clear upcoming"]
    private let sizes: [DynamicTypeSize] = [.large, .xxxLarge, .accessibility2]

    private func height<V: View>(_ view: V, width: CGFloat) -> CGSize {
        let host = UIHostingController(rootView: view)
        return host.sizeThatFits(in: CGSize(width: width, height: 1000))
    }

    func testBarButtonsNeverWrap() {
        for theme in Theme.builtIn {
            for size in sizes {
                for title in titles {
                    func make() -> some View {
                        BarButton(title, bold: true) {}
                            .fontDesign(theme.fontDesign)
                            .dynamicTypeSize(size)
                    }
                    let free = height(make(), width: 2000)
                    // A toolbar offers a narrow slot; the words must not wrap in it.
                    let squeezed = height(make().frame(width: 44), width: 44)
                    XCTAssertLessThanOrEqual(squeezed.height, free.height + 0.5,
                        "\(theme.name), \(size), \"\(title)\": wraps onto more lines when the bar is tight")
                }
            }
        }
    }
}
