import Foundation
import NamusKitIdentity
import Testing

/// The real strength, once: a secret another implementation sealed at ``PassphraseStrength/standard``'s 2^16, which
/// takes 64 MiB to open. Every other test seals and opens at small strengths, so the everyday run stays quick.
@Suite(.serialized, .timeLimit(.minutes(2)))
struct PassphraseSealingSlowTests {
    /// NIP-49's published vector, its encoding taken apart into the parts it holds: the strength, salt, nonce, the
    /// one associated byte, and the ciphertext with its tag.
    @Test("A key sealed at the standard strength by another implementation opens with its passphrase",
          .tags(.knownAnswer))
    func opensAKnownSecretAtTheStandardStrength() async throws {
        let sealed = SealedSecret(
            logN: 16,
            salt: try Data(hex: "52d7c3f8580e7b41953381e5bc49646b"),
            nonce: try Data(hex: "c33f02a7dcaac8bdd8da23cd449783240b6ebc12edeea7bf"),
            associatedData: Data([0]),
            ciphertext: try Data(hex: "b8e8803440de7b3e9519c3e734cb2ac9a211ea2dc52312e5117a11a3022d813a"
                + "b438719ca0b504a1193be510c3aee776")
        )
        #expect(sealed.logN == PassphraseStrength.standard.logN)
        let opened = try await PassphraseSealing.open(sealed, passphrase: "nostr", maximumStrength: .standard)
        #expect(opened == (try Data(hex: "3501454135014541350145413501453fefb02227e449e57cf4d3a3ce05378683")))
    }
}
