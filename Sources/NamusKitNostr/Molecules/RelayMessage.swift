import Foundation
import NamusKitWire

/// A message a relay sends a client (NIP-01, NIP-42, NIP-45).
///
/// ``Relay`` reads these for you. Use them directly to read a relay's text some other way, or to play a relay in
/// tests: ``init(parsing:)`` reads what a relay sent, and ``encoded()`` writes the text a relay sends.
public enum RelayMessage: Sendable, Hashable {
    /// `["EVENT", id, event]`: an event for the subscription. Reading the message checks the event's ID and
    /// signature.
    case event(subscriptionID: String, Event)

    /// `["OK", event ID, accepted, message]`: the relay's answer to a published event or a challenge response.
    case eventResult(eventID: Event.ID, isAccepted: Bool, reason: RelayReason)

    /// `["EOSE", id]`: the relay has sent every stored event the subscription asked for; what comes next is new.
    case endOfStoredEvents(subscriptionID: String)

    /// `["CLOSED", id, message]`: the relay ended the subscription, or refused it.
    case closed(subscriptionID: String, reason: RelayReason)

    /// `["NOTICE", message]`: a message from the relay for people, not for code to act on.
    case notice(String)

    /// `["AUTH", challenge]`: the relay asks the client for credentials: a response to this challenge (NIP-42).
    case challenge(String)

    /// `["COUNT", id, {"count": n}]`: how many stored events match a count's filters (NIP-45), with
    /// `"approximate": true` when the number is an estimate.
    case count(subscriptionID: String, CountResult)

    /// Reads a message a relay sent.
    ///
    /// - Throws: ``NostrError/unsupportedMessage(type:)`` for a type this kit doesn't read, such as `NEG-MSG`;
    ///   ``NostrError/malformedMessage`` for text that isn't a message; and, for an event, what
    ///   ``Event/init(parsing:)`` throws when it isn't authentic.
    public init(parsing text: some StringProtocol) throws(NostrError) {
        let (type, fields) = try MessageFields.split(text)
        switch type {
        case "EVENT":
            guard fields.count == 2 else { throw .malformedMessage }
            self = .event(subscriptionID: try MessageFields.string(fields[0]), try Event(json: fields[1]))
        case "OK":
            self = try Self.eventResult(fields)
        case "EOSE":
            self = .endOfStoredEvents(subscriptionID: try MessageFields.onlyString(fields))
        case "CLOSED":
            self = try Self.closed(fields)
        case "NOTICE":
            self = .notice(try MessageFields.onlyString(fields))
        case "AUTH":
            let challenge = try MessageFields.onlyString(fields)
            guard !challenge.isEmpty else { throw .malformedMessage }
            self = .challenge(challenge)
        case "COUNT":
            self = try Self.count(fields)
        default:
            throw .unsupportedMessage(type: type)
        }
    }

    /// A `COUNT` message's fields: the subscription ID, and the count.
    private static func count(_ fields: [JSONValue]) throws(NostrError) -> RelayMessage {
        guard fields.count == 2 else { throw .malformedMessage }
        return .count(subscriptionID: try MessageFields.string(fields[0]), try CountResult(json: fields[1]))
    }

    /// A `CLOSED` message's fields: the subscription ID, and the message, which some relays leave out.
    private static func closed(_ fields: [JSONValue]) throws(NostrError) -> RelayMessage {
        guard (1...2).contains(fields.count) else { throw .malformedMessage }
        let message = fields.count == 2 ? try MessageFields.string(fields[1]) : ""
        return .closed(subscriptionID: try MessageFields.string(fields[0]), reason: RelayReason(message))
    }

    /// An `OK` message's fields: the event ID, whether it was accepted, and the message, which is required but some
    /// relays leave out.
    private static func eventResult(_ fields: [JSONValue]) throws(NostrError) -> RelayMessage {
        guard (2...3).contains(fields.count),
              let eventID = try? Event.ID(hexEncoded: MessageFields.string(fields[0])),
              case .bool(let isAccepted) = fields[1] else {
            throw .malformedMessage
        }
        let message = fields.count == 3 ? try MessageFields.string(fields[2]) : ""
        return .eventResult(eventID: eventID, isAccepted: isAccepted, reason: RelayReason(message))
    }

    /// The message as the JSON text a relay sends.
    public func encoded() -> String {
        let value: JSONValue = switch self {
        case .event(let id, let event):
            ["EVENT", .string(id), event.json]
        case .eventResult(let eventID, let isAccepted, let reason):
            ["OK", .string(eventID.hexEncodedString()), .bool(isAccepted), .string(reason.message)]
        case .endOfStoredEvents(let id):
            ["EOSE", .string(id)]
        case .closed(let id, let reason):
            ["CLOSED", .string(id), .string(reason.message)]
        case .notice(let message):
            ["NOTICE", .string(message)]
        case .challenge(let challenge):
            ["AUTH", .string(challenge)]
        case .count(let id, let result):
            ["COUNT", .string(id), result.json]
        }
        return JSONValue.canonicalText(value)
    }
}
