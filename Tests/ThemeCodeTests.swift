import CoreImage
import XCTest
@testable import Spotifast

/// Themes as a code to scan: the same theme comes back, and nothing else gets in.
final class ThemeCodeTests: XCTestCase {
    /// One made elsewhere: codes already shared must stay readable.
    private let sea = URL(string: "spotifast-theme://add/Hc3BDsIgDAbgVzH1ymEyQohHdLyAvkCFqmSOGWBqYnx3y27t9_9Nv1Cec41XLPV8p4lgvxOQsA1w8pgShU0hBAEX9OMtz0sKHG07LaW0zDU-aIVjr1TXgD61wWCcdoYhxKntxtnetgv0ntJakcNBWc2UMcSl8G8poBCNFjPnb3wR_P4")!

    private func link(_ word: String, scheme: String = "spotifast-theme", host: String = "add") -> URL { URL(string: "\(scheme)://\(host)/\(word)")! }

    private func squeezed(_ text: String) throws -> String {
        (try (Data(text.utf8) as NSData).compressed(using: .zlib) as Data).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// What a camera reads in the picture.
    private func scanned(_ image: UIImage) throws -> String {
        let reader = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let found = reader.features(in: try XCTUnwrap(CIImage(image: image)))
        return try XCTUnwrap((found.first as? CIQRCodeFeature)?.messageString, "a camera can't read it")
    }

    func testACodeMadeElsewhereOpens() throws {
        let spec = try XCTUnwrap(ThemeCode.read(sea))
        XCTAssertEqual(spec.name, "Scanned sea")
        XCTAssertEqual(spec.accent.uppercased(), "#2EC4B6")
        XCTAssertEqual(spec.seekBar, "wave")
        XCTAssertTrue(spec.id.hasPrefix("own-"), "it could take the place of another theme")
    }

    /// Every gallery theme goes through the picture and comes back the same.
    func testThePictureHoldsTheWholeTheme() throws {
        let specs = Gallery.packed()
        XCTAssertFalse(specs.isEmpty)
        for spec in specs {
            let link = try XCTUnwrap(ThemeCode.link(for: spec), spec.name)
            let read = try scanned(try XCTUnwrap(ThemeCode.picture(link)))
            let back = try XCTUnwrap(ThemeCode.read(try XCTUnwrap(URL(string: read))), spec.name)
            XCTAssertEqual(ThemeFile.text(for: back), ThemeFile.text(for: spec), spec.name)
        }
    }

    func testYourPictureStaysOnThePhone() throws {
        var spec = try XCTUnwrap(ThemeCode.read(sea))
        spec.picture = "secret.jpg"; spec.pictureX = 0.3
        let back = try XCTUnwrap(ThemeCode.read(try XCTUnwrap(ThemeCode.link(for: spec))))
        XCTAssertNil(back.picture)
        XCTAssertNil(back.pictureX)
    }

    /// With as many layers as a theme can have, it fits or says it doesn't: never a code nobody can scan.
    func testABusyThemeFitsOrSaysNo() throws {
        var spec = try XCTUnwrap(ThemeCode.read(sea))
        let shapes = LayerShape.allCases
        spec.layers = (0..<ThemeLayer.most).map { n in
            var layer = ThemeLayer(shape: shapes[n % shapes.count].rawValue)
            layer.x = Double(n) * 0.0713; layer.y = 0.917 - Double(n) * 0.0531; layer.size = 0.113 + Double(n) * 0.037
            return layer
        }
        if let link = ThemeCode.link(for: spec) {
            XCTAssertEqual(try scanned(try XCTUnwrap(ThemeCode.picture(link))), link.absoluteString)
            XCTAssertEqual(ThemeCode.read(link)?.layers?.count, ThemeLayer.most)
        }
    }

    func testAnythingElseIsRefused() throws {
        let word = sea.lastPathComponent
        XCTAssertNotNil(ThemeCode.read(link(word)))
        XCTAssertNil(ThemeCode.read(link(word, scheme: "spotifast")), "another kind of link")
        XCTAssertNil(ThemeCode.read(link(word, scheme: "https")))
        XCTAssertNil(ThemeCode.read(link(word, host: "widget")))
        XCTAssertNil(ThemeCode.read(link(word + "/more")))
        XCTAssertNil(ThemeCode.read(link("")))
        XCTAssertNil(ThemeCode.read(link("hello")))
        XCTAssertNil(ThemeCode.read(link(String(word.dropLast(20)))), "half a code")
        XCTAssertNil(ThemeCode.read(link(try squeezed("{\"name\":\"no marker\"}"))))
        XCTAssertNil(ThemeCode.read(link(try squeezed("[Base]\nmain = 000000\ntext = ffffff"))), "a colour file isn't a code")
        // Tiny here, huge once opened up.
        XCTAssertNil(ThemeCode.read(link(try squeezed("{" + String(repeating: " ", count: 400_000) + "}"))))
        XCTAssertNil(ThemeCode.read(link(String(repeating: "A", count: 5000))))
    }

    /// The app's own links and a theme's never mix.
    func testLinksDontMix() {
        XCTAssertNil(WidgetLink(sea))
        for link in WidgetLink.allCases { XCTAssertFalse(ThemeCode.isOne(link.url)) }
    }
}
