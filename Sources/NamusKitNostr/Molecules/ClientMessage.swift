import Foundation
import NamusKitWire

/// A message a client sends a relay (NIP-01, NIP-42, NIP-45).
///
/// ``Relay`` sends these for you. Use them directly to talk to a relay some other way, or to play a relay in tests:
/// ``init(parsing:)`` reads what a client sent, and ``encoded()`` writes the text to send.
public enum ClientMessage: Sendable, Hashable {
    /// The message's verb, such as "REQ", for logs: never its content.
    var kind: String {
        switch self {
        case .event: "EVENT"
        case .request: "REQ"
        case .close: "CLOSE"
        case .challengeResponse: "AUTH"
        case .count: "COUNT"
        }
    }

    /// `["EVENT", event]`: publish an event. The relay answers with
    /// ``RelayMessage/eventResult(eventID:isAccepted:reason:)``.
    case event(Event)

    /// `["REQ", id, filters…]`: subscribe to the events matching any of the filters, stored and new. Sending it again
    /// with the same ID replaces the subscription.
    case request(subscriptionID: String, filters: [Filter])

    /// `["CLOSE", id]`: end a subscription.
    case close(subscriptionID: String)

    /// `["AUTH", event]`: present a credential, a signed kind 22242 event that answers a relay's challenge (NIP-42).
    /// The relay answers with ``RelayMessage/eventResult(eventID:isAccepted:reason:)``.
    case challengeResponse(Event)

    /// `["COUNT", id, filters…]`: ask how many stored events match any of the filters (NIP-45). The relay answers with
    /// ``RelayMessage/count(subscriptionID:_:)``, or refuses with ``RelayMessage/closed(subscriptionID:reason:)``.
    case count(subscriptionID: String, filters: [Filter])

    /// Reads a message a client sent.
    ///
    /// - Throws: ``NostrError/unsupportedMessage(type:)`` for a type this kit doesn't read, such as `NEG-OPEN`;
    ///   ``NostrError/malformedMessage`` for text that isn't a message; ``NostrError/malformedFilter`` for a filter
    ///   that isn't one; ``NostrError/invalidSubscriptionID`` for an empty or overlong subscription ID; and what
    ///   ``Event/init(parsing:)`` throws for an event that isn't authentic.
    public init(parsing text: some StringProtocol) throws(NostrError) {
        let (type, fields) = try MessageFields.split(text)
        switch type {
        case "EVENT":
            guard fields.count == 1 else { throw .malformedMessage }
            self = .event(try Event(json: fields[0]))
        case "REQ":
            let (id, filters) = try Self.subscription(fields)
            self = .request(subscriptionID: id, filters: filters)
        case "COUNT":
            let (id, filters) = try Self.subscription(fields)
            self = .count(subscriptionID: id, filters: filters)
        case "CLOSE":
            guard fields.count == 1 else { throw .malformedMessage }
            let id = try MessageFields.string(fields[0])
            try SubscriptionID.validate(id)
            self = .close(subscriptionID: id)
        case "AUTH":
            guard fields.count == 1 else { throw .malformedMessage }
            self = .challengeResponse(try Event(json: fields[0]))
        default:
            throw .unsupportedMessage(type: type)
        }
    }

    /// A `REQ` or `COUNT` message's fields: its subscription ID, then one filter or more.
    private static func subscription(_ fields: [JSONValue]) throws(NostrError) -> (String, [Filter]) {
        guard fields.count >= 2 else { throw .malformedMessage }
        let id = try MessageFields.string(fields[0])
        try SubscriptionID.validate(id)
        var filters: [Filter] = []
        for field in fields.dropFirst() {
            filters.append(try Filter(json: field))
        }
        return (id, filters)
    }

    /// The message as the JSON text to send.
    public func encoded() -> String {
        let value: JSONValue = switch self {
        case .event(let event):
            ["EVENT", event.json]
        case .request(let id, let filters):
            .array(["REQ", .string(id)] + filters.map(\.json))
        case .close(let id):
            ["CLOSE", .string(id)]
        case .challengeResponse(let event):
            ["AUTH", event.json]
        case .count(let id, let filters):
            .array(["COUNT", .string(id)] + filters.map(\.json))
        }
        return JSONValue.canonicalText(value)
    }
}

/// The parts of a protocol message: a JSON array whose first element is the message's type.
enum MessageFields {
    /// The type and the fields after it.
    ///
    /// - Throws: ``NostrError/malformedMessage`` when the text isn't a JSON array that starts with a string.
    static func split(_ text: some StringProtocol) throws(NostrError) -> (type: String, fields: [JSONValue]) {
        guard let value = try? JSONValue(parsing: Array(text.utf8)),
              case .array(let elements) = value,
              case .string(let type)? = elements.first else {
            throw .malformedMessage
        }
        return (type, Array(elements.dropFirst()))
    }

    /// The one field of a message that has only a string.
    static func onlyString(_ fields: [JSONValue]) throws(NostrError) -> String {
        guard fields.count == 1 else { throw .malformedMessage }
        return try string(fields[0])
    }

    /// A field that should hold a string.
    static func string(_ field: JSONValue) throws(NostrError) -> String {
        guard case .string(let text) = field else { throw .malformedMessage }
        return text
    }
}

/// Subscription IDs: non-empty, at most 64 characters (NIP-01).
enum SubscriptionID {
    static let maximumLength = 64

    /// Checks that `id` may name a subscription.
    ///
    /// - Throws: ``NostrError/invalidSubscriptionID`` when it's empty or longer than 64 characters.
    static func validate(_ id: String) throws(NostrError) {
        guard !id.isEmpty, id.count <= maximumLength else { throw .invalidSubscriptionID }
    }

    /// A new random ID: 16 lowercase hex digits.
    static func random() -> String {
        var generator = SystemRandomNumberGenerator()
        return Hex.encode((0..<8).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}
