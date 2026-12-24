import Synchronization

/// A signer for a key kept in the app's memory: it signs as ``UnsignedEvent/signed(with:)`` does, and seals and opens
/// as the ``ConversationKey`` it shares with each peer does.
///
/// Agreeing a conversation key takes an elliptic-curve multiplication, so the signer keeps the keys of the peers it
/// used most recently, up to a bound, and agrees the others again when it needs them. Copies of a signer share those
/// keys. It has no states: it answers at once, and never refuses.
///
/// ```swift
/// let signer = LocalSigner(key)
/// let wrap = try await GiftWrapping().wrap(message, for: friend, sealedBy: signer, at: .now)
/// ```
///
/// Keep the key it's made with in a secret store, never in settings or logs. Neither the signer's description nor a
/// mirror of it shows its key or the conversation keys it keeps. Unlike a signer kept elsewhere, which never gives up a
/// conversation key, it can give one to the kits in this package that need it to reveal what one payload held; it
/// gives none to an app.
public struct LocalSigner: NostrSigner {
    /// How many peers' conversation keys a signer keeps.
    static let cachedPeerLimit = 64

    private let key: PrivateKey
    private let limits: ConversationKey.Limits
    private let conversationKeys: ConversationKeyCache

    /// Creates a signer for `key`.
    ///
    /// - Parameters:
    ///   - key: The private key that signs, seals and opens.
    ///   - limits: How long a text the signer seals and opens may be; 65,535 bytes sealed and 1 MiB opened by default,
    ///     as for a ``ConversationKey``.
    public init(_ key: PrivateKey, limits: ConversationKey.Limits = ConversationKey.Limits()) {
        self.key = key
        self.limits = limits
        conversationKeys = ConversationKeyCache(limit: Self.cachedPeerLimit)
    }

    /// The key's public key: the author of every event the signer signs.
    public var publicKey: PublicKey {
        key.publicKey
    }

    /// `event`, signed with the signer's key.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/authorMismatch`` when the event's author isn't the
    ///   signer's key.
    public func sign(_ event: UnsignedEvent) async throws(SignerError) -> Event {
        try SignerError.malformedIfThrows { () throws(NostrError) in try signed(event) }
    }

    /// `text` sealed for the owner of `publicKey` under the ``ConversationKey`` the two keys share.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/invalidKey`` for a key no conversation key comes
    ///   from, and with ``NostrError/invalidPlaintextLength`` for empty text or text longer than the signer seals.
    public func seal(_ text: String, for publicKey: PublicKey) async throws(SignerError) -> String {
        try SignerError.malformedIfThrows { () throws(NostrError) in try sealed(text, for: publicKey) }
    }

    /// The text in `payload`, opened under the ``ConversationKey`` this key shares with `publicKey`.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with what ``ConversationKey/open(_:)`` throws.
    public func open(_ payload: String, from publicKey: PublicKey) async throws(SignerError) -> String {
        try SignerError.malformedIfThrows { () throws(NostrError) in try opened(payload, from: publicKey) }
    }

    /// The conversation key the signer's key shares with `peer`, agreed once and kept while `peer` is among the
    /// peers it used most recently. For this package's kits only: an app never holds a conversation key.
    ///
    /// - Throws: ``NostrError/invalidKey`` if the keys can't agree one, which valid keys always do.
    package func conversationKey(with peer: PublicKey) throws(NostrError) -> ConversationKey {
        try conversationKeys.key(for: peer) { () throws(NostrError) in
            try ConversationKey(privateKey: key, publicKey: peer, limits: limits)
        }
    }

    /// `event` signed at once, as ``sign(_:)`` signs it.
    func signed(_ event: UnsignedEvent) throws(NostrError) -> Event {
        try event.signed(with: key)
    }

    /// `event` signed at once with fixed auxiliary randomness, 32 zero bytes, which BIP-340 allows: the nonce still
    /// comes from the key and the event's ID, so the same key and event always give the same valid signature. For
    /// this package's test doubles only, whose signatures land in files that mustn't change from run to run, such as
    /// relay vectors; an app signs through ``sign(_:)``, with fresh randomness.
    ///
    /// - Throws: ``NostrError/authorMismatch`` when the event's author isn't the signer's key.
    package func signedReproducibly(_ event: UnsignedEvent) throws(NostrError) -> Event {
        guard event.author == key.publicKey else { throw .authorMismatch }
        let id = event.id
        let signature = key.signature(for: id.rawRepresentation, auxiliaryRandomness: Self.fixedAuxiliaryRandomness)
        return Event(verified: event, id: id, signature: signature)
    }

    /// The auxiliary randomness of ``signedReproducibly(_:)``: BIP-340's first test vector's.
    private static let fixedAuxiliaryRandomness = [UInt8](repeating: 0, count: 32)

    /// `text` sealed at once for `peer`, as ``seal(_:for:)`` seals it.
    func sealed(_ text: String, for peer: PublicKey) throws(NostrError) -> String {
        try conversationKey(with: peer).seal(text)
    }

    /// The text in `payload` opened at once, as ``open(_:from:)`` opens it.
    func opened(_ payload: String, from peer: PublicKey) throws(NostrError) -> String {
        try conversationKey(with: peer).open(payload)
    }

    /// The peers whose conversation keys the signer keeps, the least recently used first.
    var cachedPeers: [PublicKey] {
        conversationKeys.peers
    }
}

/// The conversation keys a signer agreed, for the peers it used most recently: one store that its copies share.
private final class ConversationKeyCache: Sendable {
    private struct State {
        var keys: [PublicKey: ConversationKey] = [:]
        /// The peers in `keys`, the least recently used first.
        var order: [PublicKey] = []

        /// Moves `peer` to the end of the order, as the one used last.
        mutating func markUsed(_ peer: PublicKey) {
            order.removeAll { $0 == peer }
            order.append(peer)
        }
    }

    private let limit: Int
    private let state = Mutex(State())

    init(limit: Int) {
        self.limit = limit
    }

    /// The peers whose keys are kept, the least recently used first.
    var peers: [PublicKey] {
        state.withLock { $0.order }
    }

    /// The key for `peer`: the one kept, or the one `agree` gives, which is kept in place of the least recently used
    /// once there are `limit` keys. Agreeing runs outside the lock.
    func key(
        for peer: PublicKey,
        agreeing agree: () throws(NostrError) -> ConversationKey
    ) throws(NostrError) -> ConversationKey {
        let kept = state.withLock { state -> ConversationKey? in
            guard let key = state.keys[peer] else { return nil }
            state.markUsed(peer)
            return key
        }
        if let kept {
            return kept
        }
        let agreed = try agree()
        state.withLock { state in
            state.keys[peer] = agreed
            state.markUsed(peer)
            while state.order.count > limit {
                state.keys[state.order.removeFirst()] = nil
            }
        }
        return agreed
    }
}

extension LocalSigner: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A description that leaves the keys out.
    public var description: String {
        "LocalSigner(redacted)"
    }

    /// The same as ``description``: it leaves the keys out.
    public var debugDescription: String {
        description
    }

    /// A mirror without children, so `dump` and debuggers that use mirrors don't show the keys.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}
