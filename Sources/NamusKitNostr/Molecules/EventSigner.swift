/// Signs events for one key, wherever the key is kept: in the app's memory as a ``PrivateKey``, or with a signer of
/// its own, such as another app or a remote signer that asks the person first.
///
/// Code that signs takes a signer rather than a key, so the key can stay where it's kept. A `PrivateKey` is a signer
/// of its own events.
///
/// ```swift
/// let authorization = try await signer.sign(
///     UnsignedEvent(author: signer.publicKey, kind: .blobAuthorization, createdAt: now)
/// )
/// ```
public protocol EventSigner: Sendable {
    /// The public key of the key that signs: the author of every event the signer signs.
    var publicKey: PublicKey { get }

    /// `event`, signed by the key, which must be its author's.
    ///
    /// A caller checks that the event it gets back has the ID of the one it asked to have signed: a signer that
    /// signed something else gave the wrong answer.
    ///
    /// - Throws: Whatever the signer throws when it can't or won't sign, such as a signer the person refused.
    func sign(_ event: UnsignedEvent) async throws -> Event
}

extension PrivateKey: EventSigner {
    /// `event`, signed with this key.
    ///
    /// - Throws: ``NostrError/authorMismatch`` if this isn't the private key of the event's author.
    public func sign(_ event: UnsignedEvent) async throws(NostrError) -> Event {
        try event.signed(with: self)
    }
}
