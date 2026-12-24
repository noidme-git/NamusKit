import Foundation
import NamusKitWire

/// A signed Nostr event (NIP-01): who wrote it, when, what kind it is, its tags and content, its ID and its
/// signature.
///
/// An `Event` is always authentic. Every way of making one checks it: signing an ``UnsignedEvent``, reading one
/// with ``init(parsing:)`` or `Codable`, or receiving one from a ``Relay``. Its ``id`` is the SHA-256 of its
/// serialization, and its ``signature`` is a valid BIP-340 signature of that ID by its ``author``; an event that
/// fails either check is never made.
///
/// ```swift
/// let event = try UnsignedEvent(author: key.publicKey, kind: .textNote, content: "Hello", createdAt: .now)
///     .signed(with: key)
/// let result = await pool.publish(event, plan: PublishPlan())
/// ```
public struct Event: Sendable, Hashable, Identifiable {
    /// The SHA-256 of the event's serialization.
    public let id: ID

    /// The author's signature of ``id``.
    public let signature: SchnorrSignature

    /// Everything the author signed: the event without its signature.
    public let unsignedEvent: UnsignedEvent

    /// Wraps parts already known to belong together.
    init(verified unsignedEvent: UnsignedEvent, id: ID, signature: SchnorrSignature) {
        self.unsignedEvent = unsignedEvent
        self.id = id
        self.signature = signature
    }

    /// An event from its unsigned parts and a signature made elsewhere, such as by a signer app.
    ///
    /// - Throws: ``NostrError/invalidSignature`` if `signature` isn't the author's signature of the event's ID.
    public init(_ unsignedEvent: UnsignedEvent, signature: SchnorrSignature) throws(NostrError) {
        let id = unsignedEvent.id
        guard unsignedEvent.author.isValidSignature(signature, for: id.rawRepresentation) else {
            throw .invalidSignature
        }
        self.init(verified: unsignedEvent, id: id, signature: signature)
    }

    /// The public key of the event's author.
    public var author: PublicKey {
        unsignedEvent.author
    }

    /// When the author says the event was made, in whole seconds.
    public var createdAt: Date {
        unsignedEvent.createdAt
    }

    /// What the event is.
    public var kind: Kind {
        unsignedEvent.kind
    }

    /// The event's tags, in order.
    public var tags: [Tag] {
        unsignedEvent.tags
    }

    /// The event's content.
    public var content: String {
        unsignedEvent.content
    }

    /// The tags named `name`, in order.
    public func tags(named name: String) -> [Tag] {
        unsignedEvent.tags(named: name)
    }
}

extension Event {
    /// Reads an event from its JSON, strictly, and checks its ID and signature.
    ///
    /// Reading is strict (see NamusKitWire's `JSONValue(parsing:)`): a repeated key or a number a double can't
    /// carry is refused, so the event checked is the event every other reader sees. Unknown fields are ignored.
    ///
    /// - Throws: ``NostrError/malformedEvent`` for JSON that isn't an event, ``NostrError/invalidKey`` for an author
    ///   that isn't a public key, ``NostrError/invalidEventID`` when the ID doesn't match the event, and
    ///   ``NostrError/invalidSignature`` when the signature doesn't verify.
    public init(parsing data: some DataProtocol) throws(NostrError) {
        guard let value = try? JSONValue(parsing: data) else { throw .malformedEvent }
        try self.init(json: value)
    }

    /// Reads an event from a JSON value, and checks its ID and signature.
    init(json: JSONValue) throws(NostrError) {
        guard case .object(let object) = json,
              case .string(let idText)? = object["id"],
              case .string(let signatureText)? = object["sig"] else {
            throw .malformedEvent
        }
        let unsignedEvent = try UnsignedEvent(fields: object)
        let id = unsignedEvent.id
        guard (try? ID(hexEncoded: idText)) == id else { throw .invalidEventID }
        guard let signature = try? SchnorrSignature(hexEncoded: signatureText) else { throw .invalidSignature }
        guard unsignedEvent.author.isValidSignature(signature, for: id.rawRepresentation) else {
            throw .invalidSignature
        }
        self.init(verified: unsignedEvent, id: id, signature: signature)
    }

    /// The event as a JSON object with all seven fields.
    var json: JSONValue {
        var object = unsignedEvent.jsonFields
        object["id"] = .string(id.hexEncodedString())
        object["sig"] = .string(signature.hexEncodedString())
        return .object(object)
    }

    /// The event as compact JSON text, its keys sorted.
    var jsonText: String {
        JSONValue.canonicalText(json)
    }
}

extension Event: Codable {
    /// Reads an event and checks its ID and signature.
    ///
    /// The checks are those of ``init(parsing:)``, but the JSON is read as the decoder reads it: Foundation's
    /// `JSONDecoder` keeps the last of two repeated keys and accepts numbers strict reading refuses. Read text from
    /// relays or other untrusted sources with ``init(parsing:)``.
    public init(from decoder: any Decoder) throws {
        try self.init(json: JSONValue(from: decoder))
    }

    /// Writes the event as its JSON object.
    public func encode(to encoder: any Encoder) throws {
        try json.encode(to: encoder)
    }
}

extension UnsignedEvent {
    /// Reads an unsigned event, such as a rumor, from its JSON, strictly.
    ///
    /// The `id` field may be left out. When it's there, it must match the event; any `sig` field is ignored.
    ///
    /// - Throws: ``NostrError/malformedEvent`` for JSON that isn't an event, ``NostrError/invalidKey`` for an author
    ///   that isn't a public key, and ``NostrError/invalidEventID`` when the ID doesn't match.
    public init(parsing data: some DataProtocol) throws(NostrError) {
        guard let value = try? JSONValue(parsing: data) else { throw .malformedEvent }
        try self.init(json: value)
    }

    /// Reads an unsigned event from a JSON value, checking its ID when it has one.
    init(json: JSONValue) throws(NostrError) {
        guard case .object(let object) = json else { throw .malformedEvent }
        try self.init(fields: object)
        if let idField = object["id"] {
            guard case .string(let idText) = idField, (try? Event.ID(hexEncoded: idText)) == id else {
                throw .invalidEventID
            }
        }
    }

    /// Reads the five signed fields of an event object.
    init(fields object: [String: JSONValue]) throws(NostrError) {
        guard case .string(let authorText)? = object["pubkey"],
              case .number(let createdAt)? = object["created_at"],
              let timestamp = Int(exactly: createdAt), (0...JSONValue.largestExactInteger).contains(timestamp),
              case .number(let kindNumber)? = object["kind"],
              let kind = Int(exactly: kindNumber), Event.Kind.validRange.contains(kind),
              case .array(let tagValues)? = object["tags"],
              case .string(let content)? = object["content"] else {
            throw .malformedEvent
        }
        var tags: [Event.Tag] = []
        tags.reserveCapacity(tagValues.count)
        for tagValue in tagValues {
            guard case .array(let fieldValues) = tagValue else { throw .malformedEvent }
            var fields: [String] = []
            fields.reserveCapacity(fieldValues.count)
            for fieldValue in fieldValues {
                guard case .string(let field) = fieldValue else { throw .malformedEvent }
                fields.append(field)
            }
            tags.append(try Event.Tag(fields: fields))
        }
        author = try PublicKey(hexEncoded: authorText)
        self.timestamp = timestamp
        self.kind = Event.Kind(rawValue: kind)
        self.tags = tags
        self.content = content
    }

    /// The five signed fields as JSON object members.
    var jsonFields: [String: JSONValue] {
        [
            "pubkey": .string(author.hexEncodedString()),
            "created_at": .number(Double(timestamp)),
            "kind": .number(Double(kind.rawValue)),
            "tags": .array(tags.map { .array($0.fields.map(JSONValue.string)) }),
            "content": .string(content)
        ]
    }

    /// The unsigned event as a JSON object with its ID, as a rumor is sent.
    var json: JSONValue {
        var object = jsonFields
        object["id"] = .string(id.hexEncodedString())
        return .object(object)
    }

    /// The unsigned event as compact JSON text with its ID, its keys sorted.
    var jsonText: String {
        JSONValue.canonicalText(json)
    }
}

extension UnsignedEvent: Codable {
    /// Reads an unsigned event, checking its ID when it has one.
    ///
    /// The JSON is read as the decoder reads it, not strictly as ``init(parsing:)`` reads it: use that for untrusted
    /// text.
    public init(from decoder: any Decoder) throws {
        try self.init(json: JSONValue(from: decoder))
    }

    /// Writes the unsigned event as its JSON object, with its ID.
    public func encode(to encoder: any Encoder) throws {
        try json.encode(to: encoder)
    }
}

extension JSONValue {
    /// The largest whole number a JSON number carries exactly, 2⁵³ − 1: the bound of every timestamp and count this
    /// kit writes.
    static let largestExactInteger = (1 << 53) - 1

    /// `value` as compact JSON with sorted keys. Only values this kit builds come here, whose numbers are whole and
    /// within ±2⁵³, so encoding can't fail.
    static func encodedCanonically(_ value: JSONValue) -> Data {
        do {
            return try CanonicalJSONEncoder().encode(value)
        } catch {
            preconditionFailure("A protocol value failed to encode")
        }
    }

    /// `value` as compact JSON text with sorted keys.
    static func canonicalText(_ value: JSONValue) -> String {
        guard let text = String(bytes: encodedCanonically(value), encoding: .utf8) else {
            preconditionFailure("Canonical JSON is always UTF-8")
        }
        return text
    }
}
