import Foundation

/// The one shape of the identifiers apps and peers give a kit: text, checked once, and written as it is.
///
/// A type takes the shape by conforming: it keeps its text as `rawValue`, and checks it with ``IdentifierLimits`` in
/// `init?(rawValue:)`, which every way of making one goes through. This protocol gives it the rest:
///
/// - it's `Codable` as its bare text, decoded through that same initialiser, so text the type refuses doesn't decode;
/// - a dictionary keyed by it is coded as an object keyed by the text, through that initialiser too;
/// - its `description` is the text.
///
/// So the shape has no string literal and no initialiser from text that can't fail: every identifier passed its type's
/// check. Only a type whose identifiers are made on this device also has `init()`, which makes a random one with
/// ``random()``; one an app or a peer names has none.
///
/// ```swift
/// public struct OrderID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
///     CustomStringConvertible {
///     public let rawValue: String
///
///     /// Creates a new, random identifier.
///     public init() {
///         self = .random()
///     }
///
///     public init?(rawValue: String) {
///         guard IdentifierLimits.wire.admits(rawValue) else { return nil }
///         self.rawValue = rawValue
///     }
/// }
/// ```
///
/// A public type names the protocols this one refines as well, although conforming to this one brings them: an app
/// doesn't see this protocol, so the type's declaration and documentation say what it is. Pure value code: it doesn't
/// log, and the code that logs an identifier writes it with `redacted:`.
package protocol TextIdentifier: RawRepresentable<String>, Sendable, Hashable, Codable, CodingKeyRepresentable,
    CustomStringConvertible {}

extension TextIdentifier {
    /// A new identifier, for the `init()` of a type whose identifiers are made on this device: a random UUID's text,
    /// in lowercase, made through `init?(rawValue:)` like any other.
    ///
    /// Its 36 bytes pass every ``IdentifierLimits``. A type that refused them would stop the process here, as the
    /// programming error it is, instead of holding an identifier its check refuses.
    package static func random() -> Self {
        guard let identifier = Self(rawValue: UUID().uuidString.lowercased()) else {
            preconditionFailure("\(Self.self) refuses a random UUID's text, which every identifier limit admits.")
        }
        return identifier
    }

    /// Decodes the identifier from its bare text, checked as `init?(rawValue:)` checks it.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the type refuses the text, and the decoder's error when the value
    ///   isn't text.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let identifier = Self(rawValue: try container.decode(String.self)) else {
            // The text itself stays out: an error's description can reach a log.
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(Self.self) refuses this text")
        }
        self = identifier
    }

    /// Encodes the identifier as its bare text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The identifier's text.
    public var description: String {
        rawValue
    }
}
