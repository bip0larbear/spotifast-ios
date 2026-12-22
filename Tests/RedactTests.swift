import XCTest
@testable import Spotifast

/// Messages shown on screen never quote a computer's address, a link or a key.
final class RedactTests: XCTestCase {
    func testHidesAddressesLinksAndKeys() {
        let secrets = [
            "http://my-pc.tail1234.ts.net:8765/pair?key=abc",
            "192.168.1.20:8765",
            "10.0.0.5",
            "my-pc.local",
            "desktop.example.com:8765",
            "0123456789abcdef0123456789abcdef",          // a client ID
            "AQBx9-very_long_token_value_123456789",       // a token
        ]
        for secret in secrets {
            let shown = Redact.text("Couldn't sign in: \(secret) didn't answer")
            XCTAssertFalse(shown.contains(secret), "still shows \(secret): \(shown)")
            XCTAssertTrue(shown.contains("•••"), shown)
        }
    }

    func testLeavesOrdinaryMessagesAlone() {
        for plain in ["Signed in", "Couldn't sign in: The request timed out.", "No connection. Trying again in 5 s…",
                      "Spotifast core 0.1.0 · librespot 0.6.0 (abc1234) · signs in as desktop on ios · 320 kbps"] {
            XCTAssertEqual(Redact.text(plain), plain)
        }
    }
}
