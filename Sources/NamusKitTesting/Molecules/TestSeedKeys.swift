import CryptoKit
import Foundation
import NamusKitIdentity
import NamusKitNostr

// Keys worked out from a short seed, for tests only: the same seed gives the same key on every run and every device,
// so a test can name its people ("alice", "bob") and compare keys, signatures' verifiers and fingerprints across runs.
// Anyone who knows a seed has its key, so these keys must never protect real data. Each kind of key comes from the
// seed through HKDF-SHA256 with a label of its own, so one seed gives unrelated keys of different kinds.

extension SigningKey {
    /// A signing key worked out from `testSeed`, the same one every time. For tests only: anyone who knows the seed
    /// has the key.
    ///
    /// - Parameter testSeed: A name for the key, such as "alice".
    public init(testSeed: String) {
        do {
            try self.init(rawRepresentation: TestSeed.keyBytes(from: testSeed, for: "signing key"))
        } catch {
            preconditionFailure("Any 32 bytes make an Ed25519 signing key.")
        }
    }
}

extension PrivateAgreementKey {
    /// An agreement key worked out from `testSeed`, the same one every time. For tests only: anyone who knows the
    /// seed has the key.
    ///
    /// - Parameter testSeed: A name for the key, such as "alice".
    public init(testSeed: String) {
        do {
            try self.init(rawRepresentation: TestSeed.keyBytes(from: testSeed, for: "agreement key"))
        } catch {
            preconditionFailure("Any 32 bytes make an X25519 private key.")
        }
    }
}

extension SecretKey {
    /// A secret key worked out from `testSeed`, the same one every time. For tests only: anyone who knows the seed
    /// has the key.
    ///
    /// Data it seals still differs from seal to seal, since every seal picks a random nonce.
    ///
    /// - Parameter testSeed: A name for the key, such as "shared".
    public init(testSeed: String) {
        do {
            try self.init(rawRepresentation: TestSeed.keyBytes(from: testSeed, for: "secret key"))
        } catch {
            preconditionFailure("Any 32 bytes make a secret key.")
        }
    }
}

extension PrivateKey {
    /// A Nostr private key worked out from `testSeed`, the same one every time, so its public key, its signatures'
    /// author and the conversation keys it agrees are the same on every run. For tests only: anyone who knows the
    /// seed has the key.
    ///
    /// Events it signs still differ from signature to signature, since every signature takes fresh randomness.
    ///
    /// - Parameter testSeed: A name for the key, such as "alice".
    public init(testSeed: String) {
        do {
            try self.init(rawRepresentation: TestSeed.keyBytes(from: testSeed, for: "nostr private key"))
        } catch {
            // The chance that 32 bytes aren't a secp256k1 scalar is below 2⁻¹²⁷; a seed that hit it would fail here.
            preconditionFailure("The seed doesn't make a secp256k1 key; choose another.")
        }
    }
}

extension Identity {
    /// An identity worked out from `testSeed`: the same keys, public identity and fingerprint every time. For tests
    /// only: anyone who knows the seed has the identity.
    ///
    /// ```swift
    /// let alice = Identity(testSeed: "alice")
    /// let bob = Identity(testSeed: "bob")
    /// let sealed = try alice.seal(message, to: bob.publicIdentity)
    /// ```
    ///
    /// Its keys are ``SigningKey/init(testSeed:)`` and ``PrivateAgreementKey/init(testSeed:)`` from the same seed.
    ///
    /// - Parameter testSeed: A name for the identity, such as "alice".
    public init(testSeed: String) {
        self.init(signingKey: SigningKey(testSeed: testSeed), agreementKey: PrivateAgreementKey(testSeed: testSeed))
    }
}

/// How test keys are worked out from their seeds.
enum TestSeed {
    /// 32 bytes worked out from `seed` for one kind of key.
    static func keyBytes(from seed: String, for kind: String) -> Data {
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(seed.utf8)),
            salt: Data("test seed".utf8),
            info: Data(kind.utf8),
            outputByteCount: 32
        )
        return key.withUnsafeBytes { Data($0) }
    }
}
