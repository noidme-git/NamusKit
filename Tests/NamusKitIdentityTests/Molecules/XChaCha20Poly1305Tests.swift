import Foundation
@testable import NamusKitIdentity
import Testing

/// XChaCha20-Poly1305 against the XChaCha draft (draft-irtf-cfrg-xchacha-03), appendix A.3.1.
struct XChaCha20Poly1305Tests {
    static let key = "808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f"
    static let nonce = "404142434445464748494a4b4c4d4e4f5051525354555657"
    static let associatedData = "50515253c0c1c2c3c4c5c6c7"
    static let plaintext = "Ladies and Gentlemen of the class of '99: "
        + "If I could offer you only one tip for the future, sunscreen would be it."
    static let ciphertext = "bd6d179d3e83d43b9576579493c0e939572a1700252bfaccbed2902c21396cbb"
        + "731c7f1b0b4aa6440bf3a82f4eda7e39ae64c6708c54c216cb96b72e1213b452"
        + "2f8c9ba40db5d945b11b69b982c1bb9e3f3fac2bc369488f76b2383565d3fff9"
        + "21f9664c97637da9768812f615c68b13b52e"
    static let tag = "c0875924c1c7987947deafd8780acf49"

    /// A part of a sealed message a test changes one byte of.
    enum Part: CaseIterable {
        case ciphertext, tag, nonceStart, nonceEnd, associatedData
    }

    @Test("XChaCha20-Poly1305 seals the draft's text to its ciphertext and tag", .tags(.knownAnswer))
    func sealsTheDraftsText() throws {
        let sealed = try XChaCha20Poly1305.seal(
            Data(Self.plaintext.utf8),
            key: Data(hex: Self.key),
            nonce: Data(hex: Self.nonce),
            authenticating: Data(hex: Self.associatedData)
        )
        #expect(sealed == (try Data(hex: Self.ciphertext + Self.tag)))
    }

    @Test("XChaCha20-Poly1305 opens the draft's ciphertext and tag to its text", .tags(.knownAnswer))
    func opensTheDraftsCiphertext() throws {
        let opened = try XChaCha20Poly1305.open(
            Data(hex: Self.ciphertext + Self.tag),
            key: Data(hex: Self.key),
            nonce: Data(hex: Self.nonce),
            authenticating: Data(hex: Self.associatedData)
        )
        #expect(opened == Data(Self.plaintext.utf8))
    }

    @Test("A changed byte of the ciphertext, the tag, the nonce or the associated data fails to open",
          arguments: Part.allCases)
    func aChangedByteFails(part: Part) throws {
        var sealed = try Data(hex: Self.ciphertext + Self.tag)
        var nonce = try Data(hex: Self.nonce)
        var associatedData = try Data(hex: Self.associatedData)
        switch part {
        case .ciphertext: sealed[0] ^= 1
        case .tag: sealed[sealed.count - 1] ^= 1
        case .nonceStart: nonce[0] ^= 1
        case .nonceEnd: nonce[23] ^= 1
        case .associatedData: associatedData[0] ^= 1
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try XChaCha20Poly1305.open(sealed, key: Data(hex: Self.key), nonce: nonce, authenticating: associatedData)
        }
    }

    @Test("Sealed data shorter than a tag doesn't open")
    func shorterThanATagFails() throws {
        #expect(throws: IdentityError.malformedSealedData) {
            try XChaCha20Poly1305.open(Data(count: 15), key: Data(hex: Self.key), nonce: Data(hex: Self.nonce),
                                       authenticating: Data())
        }
    }
}
