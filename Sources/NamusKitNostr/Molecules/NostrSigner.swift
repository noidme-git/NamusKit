/// Signs events for one key, and seals and opens text with it (NIP-44 version 2), wherever the key is kept: in the
/// app's memory, as a ``LocalSigner``, or with a signer of its own, such as a signer app or a remote signer that asks
/// the person first.
///
/// Code that signs or seals for a person takes a signer rather than a key, so the key can stay where it's kept. Sign
/// through ``UnsignedEvent/signed(by:)``, which checks the signer's answer; `sign(_:)` is what a signer implements.
///
/// ```swift
/// let signer = LocalSigner(key)
/// let note = try await UnsignedEvent(author: signer.publicKey, kind: .textNote, content: "Hello", createdAt: .now)
///     .signed(by: signer)
/// let reminder = try await signer.seal("Only for me", for: signer.publicKey)
/// ```
///
/// Every request may take a while, such as while a person decides, and may fail in ways a key in memory never does:
/// each throws a ``SignerError`` that says which. A request whose task is cancelled should end promptly with
/// ``SignerError/cancelled``, passing the cancellation on to what it awaits: a caller such as a relay's login doesn't
/// wait for a signer that ignores it, and drops what it gives late. A signer never gives up its key, nor the
/// conversation keys it agrees, so what it seals and opens goes through it one payload at a time.
public protocol NostrSigner: Sendable {
    /// The public key of the key that signs: the author of every event the signer signs, known before its first
    /// request.
    var publicKey: PublicKey { get }

    /// `event`, signed by the signer's key, which must be its author.
    ///
    /// Callers sign through ``UnsignedEvent/signed(by:)``, which checks that the answer is the event asked for.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/authorMismatch`` when the event's author isn't the
    ///   signer's key, and the ``SignerError`` that says why when the signer can't or won't sign.
    func sign(_ event: UnsignedEvent) async throws(SignerError) -> Event

    /// `text` sealed with NIP-44 version 2 for the owner of `publicKey`, which may be the signer's own, under the key
    /// the two share: only that owner, or this key, opens it.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/invalidPlaintextLength`` when the text is empty or too
    ///   long to seal, and the ``SignerError`` that says why when the signer can't or won't seal.
    func seal(_ text: String, for publicKey: PublicKey) async throws(SignerError) -> String

    /// The text in `payload`, sealed with NIP-44 version 2 for this key by the owner of `publicKey`, or by this key for
    /// them.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with the ``NostrError`` that says why when the payload was changed,
    ///   sealed for another pair of keys, or isn't one, and the ``SignerError`` that says why when the signer can't or
    ///   won't open it.
    func open(_ payload: String, from publicKey: PublicKey) async throws(SignerError) -> String
}

extension UnsignedEvent {
    /// The event signed by `signer`, checked to be this event: the one way to sign through a signer.
    ///
    /// Every `Event` is authentic, so an answer with this event's ID is this event, signed by its author.
    ///
    /// - Throws: ``SignerError/invalidAnswer`` when the signer gave back another event, such as one signed by another
    ///   key, and what the signer throws.
    public func signed(by signer: some NostrSigner) async throws(SignerError) -> Event {
        let event = try await signer.sign(self)
        guard event.id == id else { throw .invalidAnswer }
        return event
    }
}
