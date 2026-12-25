import Foundation
@testable import NamusKitIdentity
import Testing

/// The bare ChaCha20 cipher against RFC 8439.
struct ChaCha20Tests {
    /// Section 2.4.2: block 1 onwards encrypts the sunscreen text.
    @Test("ChaCha20 encrypts RFC 8439's text from block 1 to its ciphertext", .tags(.knownAnswer))
    func matchesRFC8439() throws {
        let cipher = ChaCha20(key: Data(0 ..< 32), nonce: try Data(hex: "000000000000004a00000000"))
        let text = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, "
            + "sunscreen would be it."
        let expected = "6e2e359a2568f98041ba0728dd0d6981e97e7aec1d4360c20a27afccfd9fae0b"
            + "f91b65c5524733ab8f593dabcd62b3571639d624e65152ab8f530c359f0861d8"
            + "07ca0dbf500d6a6156a38e088a22b65e52bc514d16ccf806818ce91ab7793736"
            + "5af90bbf74a35be6b40b8eedf2785e42874d"
        #expect(cipher.apply(to: Data(text.utf8), counter: 1) == (try Data(hex: expected)))
    }
}
