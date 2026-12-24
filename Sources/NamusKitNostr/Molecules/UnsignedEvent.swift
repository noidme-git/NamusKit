import CryptoKit
import Foundation
import NamusKitWire

/// An event before it's signed: its author, date, kind, tags and content, and the ID they make.
///
/// Build one, then sign it with the author's key to get an ``Event``:
///
/// ```swift
/// let note = try UnsignedEvent(author: key.publicKey, kind: .textNote, content: "Hello", createdAt: .now)
///     .signed(with: key)
/// ```
///
/// An unsigned event is also what NIP-59 calls a rumor: the innermost layer of a gift wrap, which is never signed so
/// that, if it leaks, nobody can prove who wrote it. ``GiftWrapping`` wraps and unwraps them.
///
/// Dates have whole seconds, as the protocol carries them: a date with a fraction is rounded down.
public struct UnsignedEvent: Sendable, Hashable {
    /// The public key of the event's author: the key that signs it.
    public var author: PublicKey

    /// What the event is.
    public var kind: Event.Kind

    /// The event's tags, in order.
    public var tags: [Event.Tag]

    /// The event's content: text, or JSON for some kinds.
    public var content: String

    /// When the event was made, in seconds since 1970.
    var timestamp: Int

    /// Creates an unsigned event.
    ///
    /// - Parameters:
    ///   - author: The public key of the key that will sign it.
    ///   - kind: What the event is.
    ///   - tags: Its tags, in order; none by default.
    ///   - content: Its content; empty by default.
    ///   - createdAt: When it was made, rounded down to whole seconds.
    public init(author: PublicKey, kind: Event.Kind, tags: [Event.Tag] = [], content: String = "", createdAt: Date) {
        self.author = author
        self.kind = kind
        self.tags = tags
        self.content = content
        timestamp = Self.timestamp(of: createdAt)
    }

    /// When the event was made, in whole seconds.
    public var createdAt: Date {
        get { Date(timeIntervalSince1970: TimeInterval(timestamp)) }
        set { timestamp = Self.timestamp(of: newValue) }
    }

    /// The event's ID: the SHA-256 of its serialization, `[0, author, created_at, kind, tags, content]` as JSON
    /// (NIP-01). Signing it gives an event with this ID.
    public var id: Event.ID {
        Event.ID(digest: Data(SHA256.hash(data: serialization)))
    }

    /// The tags named `name`, in order.
    public func tags(named name: String) -> [Event.Tag] {
        tags.filter { $0.name == name }
    }

    /// The event signed with `key`, its author's private key.
    ///
    /// - Throws: ``NostrError/authorMismatch`` if `key` isn't the private key of ``author``.
    public func signed(with key: PrivateKey) throws(NostrError) -> Event {
        try signed(with: key, auxiliaryRandomness: nil)
    }

    /// The event signed with `key`, with the auxiliary randomness BIP-340 mixes into the nonce: fresh when it's nil,
    /// as ``signed(with:)`` signs, or the bytes given, as ``LocalSigner``'s reproducible signing for test doubles does.
    /// The one place an event is signed with a key in memory.
    ///
    /// - Throws: ``NostrError/authorMismatch`` if `key` isn't the private key of ``author``.
    func signed(with key: PrivateKey, auxiliaryRandomness: [UInt8]?) throws(NostrError) -> Event {
        guard key.publicKey == author else { throw .authorMismatch }
        let id = id
        let signature = if let auxiliaryRandomness {
            key.signature(for: id.rawRepresentation, auxiliaryRandomness: auxiliaryRandomness)
        } else {
            key.signature(for: id.rawRepresentation)
        }
        return Event(verified: self, id: id, signature: signature)
    }

    /// The bytes the ID hashes: the JSON array NIP-01 defines, with no whitespace, and strings escaped as
    /// JavaScript's `JSON.stringify` escapes them, which RFC 8785's canonical JSON does too.
    var serialization: Data {
        let value: JSONValue = .array([
            0,
            .string(author.hexEncodedString()),
            .number(Double(timestamp)),
            .number(Double(kind.rawValue)),
            .array(tags.map { .array($0.fields.map(JSONValue.string)) }),
            .string(content)
        ])
        return JSONValue.encodedCanonically(value)
    }

    /// `date` in whole seconds since 1970, rounded down, and kept between 1970 and the latest time a JSON number
    /// carries exactly, ``JSONValue/largestExactInteger``. A date that isn't finite gives one of the two ends.
    static func timestamp(of date: Date) -> Int {
        let seconds = date.timeIntervalSince1970.rounded(.down)
        guard seconds > 0 else { return 0 }
        guard seconds < Double(JSONValue.largestExactInteger) else { return JSONValue.largestExactInteger }
        return Int(seconds)
    }
}

extension UnsignedEvent {
    /// A private chat message (NIP-17, kind 14) from `sender` to `recipients`, to be sent only gift-wrapped.
    ///
    /// Wrap it with ``GiftWrapping/wrap(_:for:sealedBy:tags:at:)-(_,_,NostrSigner,_,_)`` once for each recipient,
    /// and once for the sender, so the sender's other devices can read it too.
    ///
    /// - Parameters:
    ///   - text: The message.
    ///   - sender: The sender's public key.
    ///   - recipients: Everybody the message is for, each named in a `p` tag.
    ///   - reply: The message it answers, if any, as an `e` tag.
    ///   - createdAt: When it was written.
    public static func directMessage(
        _ text: String,
        from sender: PublicKey,
        to recipients: [PublicKey],
        replyingTo reply: Event.ID? = nil,
        createdAt: Date
    ) -> UnsignedEvent {
        var tags = recipients.map { Event.Tag.publicKey($0) }
        if let reply {
            tags.append(.event(reply))
        }
        return UnsignedEvent(author: sender, kind: .directMessage, tags: tags, content: text, createdAt: createdAt)
    }
}
