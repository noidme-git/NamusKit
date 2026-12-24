/// Signs events for one key, and seals and opens text with it (NIP-44), wherever the key is kept: in the app's memory
/// as a ``PrivateKey``, or with a signer of its own, such as another app or a remote signer that asks the person
/// first.
///
/// Code that signs or seals takes a signer rather than a key, so the key can stay where it's kept. A `PrivateKey` is a
/// signer of its own.
///
/// ```swift
/// let authorization = try await signer.sign(
///     UnsignedEvent(author: signer.publicKey, kind: .blobAuthorization, createdAt: now)
/// )
/// let note = try await signer.seal("Only for me", for: signer.publicKey)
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

    /// `text` sealed with NIP-44 version 2 for the owner of `publicKey`, which may be the signer's own, under the key
    /// the two share: only that owner, or this key, opens it.
    ///
    /// - Throws: ``NostrError`` when the text is empty or too long to seal, and whatever the signer throws when it
    ///   can't or won't seal.
    func seal(_ text: String, for publicKey: PublicKey) async throws -> String

    /// The text in `payload`, sealed with NIP-44 version 2 for this key by the owner of `publicKey`, or by this key
    /// for them.
    ///
    /// - Throws: ``NostrError`` when the payload was changed, sealed for another pair of keys, or isn't one, and
    ///   whatever the signer throws when it can't or won't open it.
    func open(_ payload: String, from publicKey: PublicKey) async throws -> String
}

extension PrivateKey: EventSigner {
    /// `event`, signed with this key.
    ///
    /// - Throws: ``NostrError/authorMismatch`` if this isn't the private key of the event's author.
    public func sign(_ event: UnsignedEvent) async throws(NostrError) -> Event {
        try event.signed(with: self)
    }

    /// `text` sealed for the owner of `publicKey` under the ``ConversationKey`` the two keys share.
    ///
    /// - Throws: ``NostrError/invalidKey`` for a key no conversation key comes from, and
    ///   ``NostrError/invalidPlaintextLength`` for empty or too long text.
    public func seal(_ text: String, for publicKey: PublicKey) async throws(NostrError) -> String {
        try ConversationKey(privateKey: self, publicKey: publicKey).seal(text)
    }

    /// The text in `payload`, opened under the ``ConversationKey`` this key shares with `publicKey`.
    ///
    /// - Throws: As ``ConversationKey/open(_:)`` does.
    public func open(_ payload: String, from publicKey: PublicKey) async throws(NostrError) -> String {
        try ConversationKey(privateKey: self, publicKey: publicKey).open(payload)
    }
}
