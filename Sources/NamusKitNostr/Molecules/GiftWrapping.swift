import Foundation

/// Wraps events for one recipient so that relays see neither who sent them, nor what they say, nor when (NIP-59), and
/// unwraps what was wrapped for you.
///
/// A gift wrap has three layers. The rumor is the event itself, unsigned, so it proves nothing if it leaks. The seal
/// (kind 13) holds the rumor encrypted to the recipient, signed by the real sender. The wrap (kind 1059) holds the
/// seal encrypted again under a random one-time key, and names only the recipient. Both outer layers carry a random
/// date from the recent past, so their dates don't tell when the rumor was written.
///
/// The sender's ``NostrSigner`` seals the rumor and signs the seal, and the recipient's opens both layers, so either
/// key can be kept elsewhere, such as in a signer app that asks the person first. Only the wrap's one-time key is made
/// and used here: it's random for each wrap and never a person's.
///
/// ```swift
/// let wrapping = GiftWrapping()
/// let signer = LocalSigner(myKey)
/// let message = UnsignedEvent.directMessage("Hi", from: signer.publicKey, to: [friend], createdAt: .now)
/// let forFriend = try await wrapping.wrap(message, for: friend, sealedBy: signer, at: .now)
/// let forMyOtherDevices = try await wrapping.wrap(message, for: signer.publicKey, sealedBy: signer, at: .now)
///
/// // The friend's side:
/// let rumor = try await wrapping.unwrap(forFriend, with: friendsSigner)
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
    /// open NIP-44's six-byte length. They hold for every layer, and a signer holds the layers it seals and opens to
    /// its own limits too: give a ``LocalSigner`` the same limits to seal a rumor longer than 65,535 bytes.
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

    /// Wraps `rumor` for `recipient`: has the sender's signer seal it and sign the seal, then wraps the seal under a
    /// new one-time key, mining the wrap first when `work` asks for it.
    ///
    /// The signer is asked only once the rumor and the seal that will hold it are known to fit the ``limits``. A wrap
    /// is made only when both of its answers come, and its signature is checked to be the seal's.
    ///
    /// Work for relays that ask for it (NIP-13) is done on the wrap, the one event they see: it's mined under its
    /// one-time key, which then signs it once. Mining settles for a lower target when time runs out, as
    /// ``ProofOfWork/mine(_:clock:)`` does, and the wrap's nonce tag commits the target its ID met; the rumor and the
    /// seal are as they are without it. The sender's signer is never asked again while the wrap is mined, and a task
    /// cancelled while it's mined gets the wrap signed without the work.
    ///
    /// - Parameters:
    ///   - rumor: The event to send, unsigned. Its author must be the sender's public key.
    ///   - recipient: Who can unwrap it.
    ///   - sender: The sender's signer, which seals the rumor and signs the seal.
    ///   - tags: Tags for the outer wrap, after the recipient's `p` tag, such as an expiration. Relays see them.
    ///   - now: The current date, from which the outer layers' dates are set back.
    ///   - work: The work to do on the wrap; nil, for none, by default.
    ///   - clock: The clock mining is timed on: the system's by default. Tests pass one they move by hand.
    /// - Returns: The wrap: an event signed by a one-time key, ready to publish.
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/authorMismatch`` if the rumor's author isn't the
    ///   sender's, and with ``NostrError/invalidPlaintextLength`` if a layer is longer than ``limits`` lets it seal;
    ///   ``SignerError/invalidAnswer`` if the signer signed something other than the seal; and what the signer throws,
    ///   such as ``SignerError/refused``.
    public func wrap(
        _ rumor: UnsignedEvent,
        for recipient: PublicKey,
        sealedBy sender: some NostrSigner,
        tags: [Event.Tag] = [],
        at now: Date,
        mining work: ProofOfWork? = nil,
        clock: some Clock<Duration> = ContinuousClock()
    ) async throws(SignerError) -> Event {
        let text = try SignerError.malformedIfThrows { () throws(NostrError) in
            try rumorText(rumor, sealedBy: sender.publicKey, before: now)
        }
        let content = try await sender.seal(text, for: recipient)
        let seal = try await unsignedSeal(holding: content, by: sender.publicKey, before: now).signed(by: sender)
        let (wrap, wrapKey) = try SignerError.malformedIfThrows { () throws(NostrError) in
            try unsignedWrap(seal, for: recipient, tags: tags, before: now)
        }
        let mined = await work?.mine(wrap, clock: clock) ?? wrap
        return try SignerError.malformedIfThrows { () throws(NostrError) in try mined.signed(with: wrapKey) }
    }

    /// Unwraps a gift wrap sent to the recipient's key, opening both layers through its signer, and returns the
    /// rumor inside, whose author is checked to be the seal's signer.
    ///
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/unexpectedKind(_:)`` when the wrap isn't of
    ///   ``wrapKind`` or the seal isn't kind 13; with ``NostrError/invalidPlaintextLength`` when a layer opens to text
    ///   longer than ``limits`` lets it open; with ``NostrError/malformedEvent`` when a layer isn't an event, or the
    ///   seal has tags; with what ``Event/init(parsing:)`` throws when the seal isn't authentic; and with
    ///   ``NostrError/senderMismatch`` when the rumor names an author other than the seal's signer. What the signer
    ///   throws, such as ``SignerError/malformed(_:)`` with ``NostrError/authenticationFailed`` when the wrap wasn't
    ///   for its key, or was changed.
    public func unwrap(_ giftWrap: Event, with recipient: some NostrSigner) async throws(SignerError) -> UnsignedEvent {
        guard giftWrap.kind == wrapKind else { throw .malformed(.unexpectedKind(giftWrap.kind)) }
        let sealJSON = try await recipient.open(giftWrap.content, from: giftWrap.author)
        let seal = try SignerError.malformedIfThrows { () throws(NostrError) in try parsedSeal(sealJSON) }
        let rumorJSON = try await recipient.open(seal.content, from: seal.author)
        return try SignerError.malformedIfThrows { () throws(NostrError) in try parsedRumor(rumorJSON, in: seal) }
    }

    /// Wraps `rumor` for `recipient`, sealed with the sender's private key, as
    /// ``wrap(_:for:sealedBy:tags:at:mining:clock:)`` does through a ``LocalSigner`` for that key with these
    /// ``limits``, unmined.
    ///
    /// - Throws: ``NostrError/authorMismatch`` if the rumor's author isn't `sender`, and
    ///   ``NostrError/invalidPlaintextLength`` if a layer is longer than ``limits`` lets it seal.
    @available(
        *, deprecated,
        message: "Pass a NostrSigner, such as LocalSigner(key), to the async form; this form goes before 0.1.0."
    )
    public func wrap(
        _ rumor: UnsignedEvent,
        for recipient: PublicKey,
        sealedBy sender: PrivateKey,
        tags: [Event.Tag] = [],
        at now: Date
    ) throws(NostrError) -> Event {
        let signer = LocalSigner(sender, limits: limits)
        let content = try signer.sealed(rumorText(rumor, sealedBy: signer.publicKey, before: now), for: recipient)
        let seal = try signer.signed(unsignedSeal(holding: content, by: signer.publicKey, before: now))
        let (wrap, wrapKey) = try unsignedWrap(seal, for: recipient, tags: tags, before: now)
        return try wrap.signed(with: wrapKey)
    }

    /// Unwraps a gift wrap sent to `recipient`, as ``unwrap(_:with:)-(_,NostrSigner)`` does through a ``LocalSigner``
    /// for that key with these ``limits``.
    ///
    /// - Throws: As the signer's form does, with its ``NostrError`` alone.
    @available(
        *, deprecated,
        message: "Pass a NostrSigner, such as LocalSigner(key), to the async form; this form goes before 0.1.0."
    )
    public func unwrap(_ giftWrap: Event, with recipient: PrivateKey) throws(NostrError) -> UnsignedEvent {
        guard giftWrap.kind == wrapKind else { throw .unexpectedKind(giftWrap.kind) }
        let signer = LocalSigner(recipient, limits: limits)
        let seal = try parsedSeal(signer.opened(giftWrap.content, from: giftWrap.author))
        return try parsedRumor(signer.opened(seal.content, from: seal.author), in: seal)
    }

    /// The text of `rumor` to seal: its JSON, once its author is known to be `author` and the seal that will hold it,
    /// dated at most `now`, fits ``limits``. The seal holds the rumor's payload, which is longer than the rumor, so a
    /// seal that fits means the rumor does too.
    private func rumorText(
        _ rumor: UnsignedEvent,
        sealedBy author: PublicKey,
        before now: Date
    ) throws(NostrError) -> String {
        guard rumor.author == author else { throw .authorMismatch }
        let text = rumor.jsonText
        let payloadLength = ConversationKey.payloadLength(sealing: text.utf8.count)
        guard Self.sealLength(holding: payloadLength, before: now) <= limits.maximumSealedLength else {
            throw .invalidPlaintextLength
        }
        return text
    }

    /// The length of the JSON of a seal whose content is `payloadLength` characters of base64, dated at most `now`.
    ///
    /// Its other fields have fixed lengths: 64 hexadecimal digits each for the ID and the author's key, 128 for the
    /// signature, kind 13 and no tags. A date before `now` never has more digits than `now`.
    private static func sealLength(holding payloadLength: Int, before now: Date) -> Int {
        let fixedFields = #"{"content":"","created_at":,"id":"","kind":13,"pubkey":"","sig":"","tags":[]}"#
        let hexDigits = 64 + 64 + 128
        let dateDigits = String(UnsignedEvent.timestamp(of: now)).utf8.count
        return fixedFields.utf8.count + hexDigits + dateDigits + payloadLength
    }

    /// The seal holding `content`, for `author` to sign, dated at random before `now`.
    private func unsignedSeal(holding content: String, by author: PublicKey, before now: Date) -> UnsignedEvent {
        UnsignedEvent(author: author, kind: .seal, content: content, createdAt: randomDate(before: now))
    }

    /// `seal` wrapped for `recipient` under a new one-time key, for that key to sign, and the key.
    private func unsignedWrap(
        _ seal: Event,
        for recipient: PublicKey,
        tags: [Event.Tag],
        before now: Date
    ) throws(NostrError) -> (wrap: UnsignedEvent, key: PrivateKey) {
        let wrapKey = PrivateKey()
        let wrap = try UnsignedEvent(
            author: wrapKey.publicKey,
            kind: wrapKind,
            tags: [.publicKey(recipient)] + tags,
            content: ConversationKey(privateKey: wrapKey, publicKey: recipient, limits: limits).seal(seal.jsonText),
            createdAt: randomDate(before: now)
        )
        return (wrap, wrapKey)
    }

    /// The seal in a wrap's opened text: an authentic kind-13 event without tags, within ``limits``.
    private func parsedSeal(_ text: String) throws(NostrError) -> Event {
        guard text.utf8.count <= limits.maximumOpenedLength else { throw .invalidPlaintextLength }
        let seal = try Event(parsing: Data(text.utf8))
        guard seal.kind == .seal else { throw .unexpectedKind(seal.kind) }
        guard seal.tags.isEmpty else { throw .malformedEvent }
        return seal
    }

    /// The rumor in a seal's opened text, within ``limits``, whose author must be the seal's signer.
    private func parsedRumor(_ text: String, in seal: Event) throws(NostrError) -> UnsignedEvent {
        guard text.utf8.count <= limits.maximumOpenedLength else { throw .invalidPlaintextLength }
        let rumor = try UnsignedEvent(parsing: Data(text.utf8))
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
