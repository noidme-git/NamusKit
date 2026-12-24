import Foundation
@testable import NamusKitIdentity
import Testing

extension PassphraseStrength {
    /// 2^4: 16 KiB of memory, so a test seals and opens in an instant. Apps can't seal this weakly.
    static let quick = PassphraseStrength(uncheckedLogN: 4)
}

/// Sealing a secret with a passphrase and opening it again, at the quick strength; PassphraseSealingSlowTests opens
/// one at the real strength.
@Suite(.timeLimit(.minutes(1)))
struct PassphraseSealingTests {
    let secret = Data((0 ..< 32).map { UInt8($0) })

    // MARK: Sealing and opening

    @Test("A secret sealed with a passphrase opens with it, and carries its strength, salt, nonce and associated data")
    func sealThenOpen() async throws {
        let associatedData = Data([2])
        let sealed = try await PassphraseSealing.seal(
            secret,
            passphrase: "correct horse battery staple",
            strength: .quick,
            associatedData: associatedData
        )
        #expect(sealed.logN == 4)
        #expect(sealed.salt.count == 16)
        #expect(sealed.nonce.count == 24)
        #expect(sealed.associatedData == associatedData)
        #expect(sealed.ciphertext.count == secret.count + 16)
        let opened = try await PassphraseSealing.open(
            sealed,
            passphrase: "correct horse battery staple",
            maximumStrength: .quick
        )
        #expect(opened == secret)
    }

    @Test("Each seal picks its own salt and nonce, so one secret sealed twice looks unrelated")
    func eachSealIsFresh() async throws {
        let first = try await PassphraseSealing.seal(secret, passphrase: "passphrase", strength: .quick)
        let second = try await PassphraseSealing.seal(secret, passphrase: "passphrase", strength: .quick)
        #expect(first.salt != second.salt)
        #expect(first.nonce != second.nonce)
        #expect(first.ciphertext != second.ciphertext)
    }

    @Test("A wrong passphrase doesn't open the secret")
    func wrongPassphraseFails() async throws {
        let sealed = try await PassphraseSealing.seal(secret, passphrase: "correct horse", strength: .quick)
        await #expect(throws: IdentityError.authenticationFailed) {
            try await PassphraseSealing.open(sealed, passphrase: "correct hors", maximumStrength: .quick)
        }
    }

    @Test("Other associated data doesn't open the secret")
    func otherAssociatedDataFails() async throws {
        let sealed = try await PassphraseSealing.seal(
            secret,
            passphrase: "passphrase",
            strength: .quick,
            associatedData: Data([1])
        )
        let changed = SealedSecret(
            logN: sealed.logN,
            salt: sealed.salt,
            nonce: sealed.nonce,
            associatedData: Data([2]),
            ciphertext: sealed.ciphertext
        )
        await #expect(throws: IdentityError.authenticationFailed) {
            try await PassphraseSealing.open(changed, passphrase: "passphrase", maximumStrength: .quick)
        }
    }

    /// Pairs of one passphrase in two Unicode forms: composed and decomposed, with compatibility characters, and
    /// Devanagari's precomposed qa beside ka and a nukta.
    static let unicodeForms = [
        ("caf\u{E9} cr\u{E8}me", "cafe\u{301} cre\u{300}me"),
        ("\u{FB01}nal \u{FF30}\u{FF21}\u{FF33}\u{FF33}", "final PASS"),
        ("\u{958}\u{93E}", "\u{915}\u{93C}\u{93E}")
    ]

    @Test("One passphrase in two Unicode forms opens alike", arguments: unicodeForms)
    func unicodeFormsOpenAlike(sealedWith: String, openedWith: String) async throws {
        #expect(Array(sealedWith.utf8) != Array(openedWith.utf8))
        let sealed = try await PassphraseSealing.seal(secret, passphrase: sealedWith, strength: .quick)
        let opened = try await PassphraseSealing.open(sealed, passphrase: openedWith, maximumStrength: .quick)
        #expect(opened == secret)
    }

    // MARK: Cancellation

    @Test("A task that's cancelled stops sealing and opening, with the cancelled error")
    func cancelledTaskStops() async throws {
        let sealed = try await PassphraseSealing.seal(secret, passphrase: "passphrase", strength: .quick)
        let sealing = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PassphraseSealing.seal(secret, passphrase: "passphrase", strength: .quick)
        }
        let opening = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PassphraseSealing.open(sealed, passphrase: "passphrase", maximumStrength: .quick)
        }
        await #expect(throws: IdentityError.cancelled) { try await sealing.value }
        await #expect(throws: IdentityError.cancelled) { try await opening.value }
    }

    // MARK: The strength opening allows

    @Test("Opening refuses a strength above .strong's before any work, so sealed data can't ask for gigabytes")
    func refusesAStrengthAboveTheLimit() async throws {
        for logN: UInt8 in [19, 31, .max] {
            let hostile = SealedSecret(
                logN: logN,
                salt: Data(count: 16),
                nonce: Data(count: 24),
                associatedData: Data(),
                ciphertext: Data(count: 48)
            )
            await #expect(throws: IdentityError.strengthAboveLimit) {
                try await PassphraseSealing.open(hostile, passphrase: "passphrase")
            }
        }
    }

    @Test("A caller that raises the limit opens what the default limit refuses")
    func theLimitIsTheCallers() async throws {
        let sealed = try await PassphraseSealing.seal(
            secret,
            passphrase: "passphrase",
            strength: PassphraseStrength(uncheckedLogN: 6)
        )
        await #expect(throws: IdentityError.strengthAboveLimit) {
            try await PassphraseSealing.open(sealed, passphrase: "passphrase", maximumStrength: .quick)
        }
        let opened = try await PassphraseSealing.open(
            sealed,
            passphrase: "passphrase",
            maximumStrength: PassphraseStrength(uncheckedLogN: 6)
        )
        #expect(opened == secret)
    }

    // MARK: Values

    @Test("Strengths an app picks run from .standard's 2^16 to 2^24")
    func strengthsAnAppPicks() {
        #expect(PassphraseStrength.standard.logN == 16)
        #expect(PassphraseStrength.strong.logN == 18)
        #expect(PassphraseStrength(logN: 16) == .standard)
        #expect(PassphraseStrength(logN: 24)?.logN == 24)
        #expect(PassphraseStrength(logN: 15) == nil)
        #expect(PassphraseStrength(logN: 25) == nil)
    }

    @Test("Opening refuses a strength of 2^0, a nonce of other than 24 bytes, or a ciphertext shorter than its tag",
          arguments: [(UInt8(0), 24, 16), (1, 23, 16), (1, 25, 16), (1, 24, 15)])
    func malformedSealedSecretsAreRefused(logN: UInt8, nonceCount: Int, ciphertextCount: Int) async {
        let malformed = SealedSecret(
            logN: logN,
            salt: Data(count: 16),
            nonce: Data(count: nonceCount),
            associatedData: Data(),
            ciphertext: Data(count: ciphertextCount)
        )
        await #expect(throws: IdentityError.malformedSealedData) {
            try await PassphraseSealing.open(malformed, passphrase: "passphrase")
        }
    }
}
