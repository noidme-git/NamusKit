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
}
