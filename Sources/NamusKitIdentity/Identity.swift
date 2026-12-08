import Foundation

/// An identity: a signing key and an agreement key, kept together, with a stable fingerprint.
///
/// It's secret, because it holds both private keys. Share its ``publicIdentity``, and keep the identity itself in an
/// ``IdentityStore``.
///
/// ```swift
/// let identity = Identity()
/// let signature = try identity.signingKey.signature(for: message)
/// let opened = try identity.agreementKey.open(sealedMessage)
/// ```
public struct Identity: Sendable {
    /// The private key that signs for this identity.
    public let signingKey: SigningKey

    /// The private key that opens messages sealed to this identity and agrees shared keys.
    public let agreementKey: PrivateAgreementKey

    /// The public half, for others: the verifying key and the public agreement key.
    public let publicIdentity: PublicIdentity

    /// Creates a new identity with random keys.
    public init() {
        self.init(signingKey: SigningKey(), agreementKey: PrivateAgreementKey())
    }

    /// Creates an identity from existing keys, for example ones kept before this kit stored them.
    public init(signingKey: SigningKey, agreementKey: PrivateAgreementKey) {
        self.signingKey = signingKey
        self.agreementKey = agreementKey
        publicIdentity = PublicIdentity(verifyingKey: signingKey.verifyingKey, agreementKey: agreementKey.publicKey)
    }

    /// The fingerprint of the public half, the same as ``PublicIdentity/fingerprint``.
    public var fingerprint: Fingerprint {
        publicIdentity.fingerprint
    }

    /// Keys for messages between this identity and `other`: one seals what this identity sends them, the other opens
    /// what they send back.
    ///
    /// Both sides get the same pair, crossed: this identity's `sending` key is the other's `receiving` key. Each is
    /// HKDF-SHA256 over the X25519 secret of the two agreement keys, with an info that names both fingerprints in the
    /// direction of travel, then `info`. So a message reflected back to its sender doesn't open, and a public identity
    /// that pairs someone's agreement key with another verifying key gets other keys than theirs.
    ///
    /// The keys stay the same for as long as both identities do, so they offer no forward secrecy: whoever later learns
    /// either private agreement key can open everything sealed with them. Use a different `info` for each purpose.
    ///
    /// ```swift
    /// let keys = try identity.sharedKeys(with: contact, info: Data("chat".utf8))
    /// let sealed = try keys.sending.seal(message)
    /// // On the contact's device, with their keys for this identity:
    /// let opened = try theirKeys.receiving.open(sealed)
    /// ```
    ///
    /// - Parameters:
    ///   - other: The other side's public identity.
    ///   - info: What the keys are for, such as `Data("chat".utf8)`.
    /// - Returns: The key that seals what this identity sends to `other`, and the key that opens what `other` sends.
    /// - Throws: ``IdentityError/invalidKey`` if the agreement gives an all-zero secret, which a valid
    ///   ``PublicAgreementKey`` never does.
    public func sharedKeys(
        with other: PublicIdentity,
        info: some DataProtocol
    ) throws(IdentityError) -> (sending: SecretKey, receiving: SecretKey) {
        let own = fingerprint.rawRepresentation
        let theirs = other.fingerprint.rawRepresentation
        let info = Data(info)
        let sending = try agreementKey.sharedKey(
            with: other.agreementKey,
            info: Self.sharedKeysLabel + own + theirs + info
        )
        let receiving = try agreementKey.sharedKey(
            with: other.agreementKey,
            info: Self.sharedKeysLabel + theirs + own + info
        )
        return (sending, receiving)
    }

    /// The label that starts the HKDF info of ``sharedKeys(with:info:)``.
    static let sharedKeysLabel = Data("identity-shared-keys-v1".utf8)
}
