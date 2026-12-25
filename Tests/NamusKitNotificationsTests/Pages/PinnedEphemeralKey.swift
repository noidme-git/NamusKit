import CryptoKit
import Foundation
import NamusKitIdentity

/// An X25519 recipient whose ephemeral key, which CryptoKit's HPKE makes from the recipient key's type, is always
/// ``PinnedEphemeralKey``: sealing to it makes the same encapsulated key, and so the same bytes, every time. Only the
/// vectors seal to it, their requests and their passes; a real one's encapsulated key is fresh.
struct PinnedEphemeralRecipient: HPKEDiffieHellmanPublicKey {
    typealias EphemeralPrivateKey = PinnedEphemeralKey

    let key: Curve25519.KeyAgreement.PublicKey

    init(_ key: Curve25519.KeyAgreement.PublicKey) {
        self.key = key
    }

    init(_ key: PublicAgreementKey) throws {
        self.key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: key.rawRepresentation)
    }

    init<Bytes: ContiguousBytes>(_ serialization: Bytes, kem: HPKE.KEM) throws {
        key = try Curve25519.KeyAgreement.PublicKey(serialization, kem: kem)
    }

    func hpkeRepresentation(kem: HPKE.KEM) throws -> Data {
        try key.hpkeRepresentation(kem: kem)
    }
}

/// The one ephemeral key the vectors' requests and passes are sealed with: its private half is in every case, so
/// anyone can make the sealed bytes again.
struct PinnedEphemeralKey: HPKEDiffieHellmanPrivateKeyGeneration {
    static let rawRepresentation = Data(SHA256.hash(data: Data("push-envelope/ephemeral-key".utf8)))

    let key: Curve25519.KeyAgreement.PrivateKey

    init() {
        // swiftlint:disable:next force_try
        key = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Self.rawRepresentation)
    }

    var publicKey: PinnedEphemeralRecipient {
        PinnedEphemeralRecipient(key.publicKey)
    }

    func sharedSecretFromKeyAgreement(with publicKeyShare: PinnedEphemeralRecipient) throws -> SharedSecret {
        try key.sharedSecretFromKeyAgreement(with: publicKeyShare.key)
    }
}
