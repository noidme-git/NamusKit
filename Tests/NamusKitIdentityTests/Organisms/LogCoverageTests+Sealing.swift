import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing

/// What a caller's log shows when ``PassphraseSealing`` fails: the error by its name alone.
///
/// Sealing is pure cryptography and writes nothing itself: it throws, and its caller logs what it threw, as these
/// tests do under "app". The messages are compared whole, so nothing but the error's name can be in them: not the
/// passphrase, the salt, the nonce, the key derived from them, the secret or its ciphertext.
extension LogCoverageTests {
    /// alice's passphrase, with accents, and the secret sealed with it.
    static let sealingPassphrase = "alice caf\u{E9} cr\u{E8}me"
    static let sealedSecret = Data("alice's 32-byte backup of a key!".utf8)

    /// Runs `work` in a task of its own, cancelled before it starts when `cancelled` is true, and logs what it throws
    /// as a caller would: "Couldn't <action> the secret: <error>".
    func logFailure(
        of action: String,
        cancelled: Bool = false,
        _ work: @escaping @Sendable () async throws(IdentityError) -> Void
    ) async {
        let log = log
        await Task {
            if cancelled {
                withUnsafeCurrentTask { $0?.cancel() }
            }
            do throws(IdentityError) {
                try await work()
            } catch {
                log.warning("Couldn't \(public: action) the secret: \(error)")
            }
        }.value
    }

    /// Opening `sealed` with `passphrase`, alice's by default, at the quick strength.
    static func opening(
        _ sealed: SealedSecret,
        with passphrase: String = sealingPassphrase
    ) -> @Sendable () async throws(IdentityError) -> Void {
        { () async throws(IdentityError) in
            _ = try await PassphraseSealing.open(sealed, passphrase: passphrase, maximumStrength: .quick)
        }
    }

    @Test("Each way opening a secret sealed with a passphrase fails is logged by its error's name, and nothing else")
    func openingFailuresLogByName() async throws {
        let sealed = try await PassphraseSealing.seal(
            Self.sealedSecret,
            passphrase: Self.sealingPassphrase,
            strength: .quick,
            associatedData: Data([2])
        )
        let otherData = SealedSecret(
            logN: sealed.logN,
            salt: sealed.salt,
            nonce: sealed.nonce,
            associatedData: Data([1]),
            ciphertext: sealed.ciphertext
        )
        let tooStrong = SealedSecret(
            logN: sealed.logN + 1,
            salt: sealed.salt,
            nonce: sealed.nonce,
            associatedData: sealed.associatedData,
            ciphertext: sealed.ciphertext
        )
        let shortNonce = SealedSecret(
            logN: sealed.logN,
            salt: sealed.salt,
            nonce: sealed.nonce.prefix(23),
            associatedData: sealed.associatedData,
            ciphertext: sealed.ciphertext
        )

        await logFailure(of: "open", Self.opening(sealed, with: "alice cafe creme"))
        await logFailure(of: "open", Self.opening(otherData))
        await logFailure(of: "open", Self.opening(tooStrong))
        await logFailure(of: "open", Self.opening(shortNonce))
        await logFailure(of: "open", cancelled: true, Self.opening(sealed))

        #expect(sink.entries.map(\.message) == [
            "Couldn't open the secret: IdentityError.authenticationFailed",
            "Couldn't open the secret: IdentityError.authenticationFailed",
            "Couldn't open the secret: IdentityError.strengthAboveLimit",
            "Couldn't open the secret: IdentityError.malformedSealedData",
            "Couldn't open the secret: IdentityError.cancelled"
        ])
    }

    @Test("A seal that's cancelled is logged by its error's name, and nothing else")
    func cancelledSealLogsByName() async {
        await logFailure(of: "seal", cancelled: true) { () async throws(IdentityError) in
            _ = try await PassphraseSealing.seal(
                Self.sealedSecret,
                passphrase: Self.sealingPassphrase,
                strength: .quick
            )
        }

        #expect(sink.entries.map(\.message) == ["Couldn't seal the secret: IdentityError.cancelled"])
    }
}
