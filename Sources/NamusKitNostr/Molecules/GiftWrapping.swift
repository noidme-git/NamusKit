import Foundation

/// Wraps events for one recipient so that relays see neither who sent them, nor what they say, nor when (NIP-59), and
/// unwraps what was wrapped for you.
///
/// A gift wrap has three layers. The rumor is the event itself, unsigned, so it proves nothing if it leaks. The seal
/// (kind 13) holds the rumor encrypted to the recipient, signed by the real sender. The wrap (kind 1059) holds the
/// seal encrypted again under a random one-time key, and names only the recipient. Both outer layers carry a random
/// date from the recent past, so their dates don't tell when the rumor was written.
///
/// ```swift
/// let wrapping = GiftWrapping()
/// let message = UnsignedEvent.directMessage("Hi", from: me.publicKey, to: [friend], createdAt: .now)
/// let forFriend = try wrapping.wrap(message, for: friend, sealedBy: me, at: .now)
/// let forMyOtherDevices = try wrapping.wrap(message, for: me.publicKey, sealedBy: me, at: .now)
///
/// // The friend's side:
/// let rumor = try wrapping.unwrap(forFriend, with: friendsKey)
/// // rumor.author is the sender, checked against the seal's signature.
/// ```
///
/// Each layer is encrypted with NIP-44 version 2, within ``limits``, this kit's own. By default it seals at most
/// 65,535 bytes a layer, which every version 2 reader opens; the outer layer holds the seal's JSON, which takes about
/// four thirds of the rumor's, so a rumor can be roughly 40 KB. It opens layers up to 1 MiB by default, so it unwraps
/// the larger gift wraps newer clients seal with NIP-44's six-byte length.
public struct GiftWrapping: Sendable {
    /// How far into the past the seal's and the wrap's dates may be set, each at random; two days by default, as
    /// NIP-59 suggests.
    ///
    /// Dates are never set in the future, which relays refuse. Some relays refuse events older than a limit of their
    /// own: keep the spread below it.
    public var dateSpread: Duration

    /// The kind of the outermost layer: ``Event/Kind/giftWrap`` by default. An app can use another, such as an
    /// ephemeral kind that relays pass on without keeping, if the other side unwraps that kind too.
    public var wrapKind: Event.Kind

    /// How long a text each layer may be, sealed and opened: 65,535 bytes sealed and 1 MiB opened by default.
    ///
    /// Raise its ``ConversationKey/Limits/maximumSealedLength`` to wrap larger rumors, for recipients whose clients
    /// open NIP-44's six-byte length.
    public var limits: ConversationKey.Limits

    /// Creates a gift wrapping.
    ///
    /// - Parameters:
    ///   - dateSpread: How far into the past the outer layers' dates may be set; two days by default.
    ///   - wrapKind: The kind of the outermost layer; 1059 by default.
    ///   - limits: How long a text each layer may be; 65,535 bytes sealed and 1 MiB opened by default.
    public init(
        dateSpread: Duration = .seconds(2 * 24 * 60 * 60),
        wrapKind: Event.Kind = .giftWrap,
        limits: ConversationKey.Limits = ConversationKey.Limits()
    ) {
        self.dateSpread = dateSpread
        self.wrapKind = wrapKind
        self.limits = limits
    }

    /// Wraps `rumor` for `recipient`: seals it with the sender's key, then wraps the seal under a new one-time key.
    ///
    /// - Parameters:
    ///   - rumor: The event to send, unsigned. Its author must be `sender`'s public key.
    ///   - recipient: Who can unwrap it.
    ///   - sender: The sender's private key, which signs the seal.
    ///   - tags: Tags for the outer wrap, after the recipient's `p` tag, such as an expiration. Relays see them.
    ///   - now: The current date, from which the outer layers' dates are set back.
    /// - Returns: The wrap: an event signed by a one-time key, ready to publish.
    /// - Throws: ``NostrError/authorMismatch`` if the rumor's author isn't `sender`, and
    ///   ``NostrError/invalidPlaintextLength`` if a layer is longer than ``limits`` lets it seal.
    public func wrap(
        _ rumor: UnsignedEvent,
        for recipient: PublicKey,
        sealedBy sender: PrivateKey,
        tags: [Event.Tag] = [],
        at now: Date
    ) throws(NostrError) -> Event {
        guard rumor.author == sender.publicKey else { throw .authorMismatch }
        let rumorJSON = rumor.jsonText
        let seal = try UnsignedEvent(
            author: sender.publicKey,
            kind: .seal,
            content: ConversationKey(privateKey: sender, publicKey: recipient, limits: limits).seal(rumorJSON),
            createdAt: randomDate(before: now)
        ).signed(with: sender)

        let wrapKey = PrivateKey()
        let sealJSON = seal.jsonText
        return try UnsignedEvent(
            author: wrapKey.publicKey,
            kind: wrapKind,
            tags: [.publicKey(recipient)] + tags,
            content: ConversationKey(privateKey: wrapKey, publicKey: recipient, limits: limits).seal(sealJSON),
            createdAt: randomDate(before: now)
        ).signed(with: wrapKey)
    }

    /// Unwraps a gift wrap sent to `recipient`, and returns the rumor inside, whose author is checked to be the
    /// seal's signer.
    ///
    /// - Throws: ``NostrError/unexpectedKind(_:)`` when the wrap isn't of ``wrapKind`` or the seal isn't kind 13;
    ///   ``NostrError/authenticationFailed`` when it wasn't wrapped for `recipient`, or was changed;
    ///   ``NostrError/invalidPlaintextLength`` when a layer is longer than ``limits`` lets it open;
    ///   ``NostrError/malformedEvent`` when a layer isn't an event, or the seal has tags; what
    ///   ``Event/init(parsing:)`` throws when the seal isn't authentic; and ``NostrError/senderMismatch`` when the
    ///   rumor names an author other than the seal's signer.
    public func unwrap(_ giftWrap: Event, with recipient: PrivateKey) throws(NostrError) -> UnsignedEvent {
        guard giftWrap.kind == wrapKind else { throw .unexpectedKind(giftWrap.kind) }
        let sealJSON = try ConversationKey(privateKey: recipient, publicKey: giftWrap.author, limits: limits)
            .open(giftWrap.content)
        let seal = try Event(parsing: Data(sealJSON.utf8))
        guard seal.kind == .seal else { throw .unexpectedKind(seal.kind) }
        guard seal.tags.isEmpty else { throw .malformedEvent }
        let rumorJSON = try ConversationKey(privateKey: recipient, publicKey: seal.author, limits: limits)
            .open(seal.content)
        let rumor = try UnsignedEvent(parsing: Data(rumorJSON.utf8))
        guard rumor.author == seal.author else { throw .senderMismatch }
        return rumor
    }

    /// A random date between `now` and ``dateSpread`` before it.
    private func randomDate(before now: Date) -> Date {
        let spread = Double(dateSpread.components.seconds) + Double(dateSpread.components.attoseconds) * 1e-18
        guard spread > 0 else { return now }
        return now.addingTimeInterval(-Double.random(in: 0...spread))
    }
}
