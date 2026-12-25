import NamusKitCore

/// The identifier of what a report or a label is about, or of where it sits: a person's, an item's address, a
/// message's or a conversation's, or a photo's content hash, as the app or its server names it.
///
/// It holds 1 to 128 bytes of UTF-8, compared as it is and never shown, and it's coded as that text. It's personal
/// data: code that logs writes it only redacted. Pure value code: it doesn't log.
public struct ContentID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
    CustomStringConvertible {
    /// The identifier's text.
    public let rawValue: String

    /// Creates an identifier from the app's or server's text; nil for empty text or text over 128 bytes.
    public init?(rawValue: String) {
        guard IdentifierLimits.wire.admits(rawValue) else { return nil }
        self.rawValue = rawValue
    }
}
