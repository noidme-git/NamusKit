/// A person, by the identifier the app knows them by: a key's fingerprint, an account on the app's server, or whatever
/// else it tells people apart by.
///
/// Kits compare people's IDs and hand them back to the app, which keeps each person's name, photo and details: a kit
/// asks the app for those, and never shows the ID, which isn't a name. It's personal data, so a log writes it only
/// redacted, as every identifier: a short salted hash that follows the person from line to line without saying who
/// they are, the same as the hash of its text.
///
/// ```swift
/// log.info("Opened the conversation with \(redacted: person)")
/// ```
///
/// Its text is the app's own, and any text but the empty one: a kit never reads anything into it. It's coded as that
/// text, so values an app keeps by person, such as a `[PersonID: Int]`, are coded as an object keyed by it.
public struct PersonID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
    CustomStringConvertible {
    /// The app's text for the person: never empty.
    public let rawValue: String

    /// Creates a person's identifier from the app's text for them; nil for empty text.
    public init?(rawValue: String) {
        guard IdentifierLimits.device.admits(rawValue) else { return nil }
        self.rawValue = rawValue
    }
}
