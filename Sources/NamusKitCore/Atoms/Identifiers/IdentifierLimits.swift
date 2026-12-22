/// The text an identifier may hold, by where it goes: the one check of every identifier an app or a peer gives a kit,
/// which an identifier type makes when it's created from text and, through that, when it's decoded.
///
/// An identifier sent to other devices or to servers holds 1 to 128 bytes of UTF-8, so whatever a peer sends, a reader
/// keeps and compares no more than that. One kept only on this device holds any text but the empty one: it can be made
/// of other identifiers, as one for a conversation about a subject holds a person's key and the subject's identifier.
/// Neither limit asks more of the text, which is compared as it is and never shown.
///
/// Pure value code: it doesn't log.
package enum IdentifierLimits: Sendable {
    /// For an identifier sent to other devices or to servers: 1 to 128 bytes of UTF-8.
    case wire
    /// For an identifier kept only on this device: any text but the empty one.
    case device

    /// The most bytes of UTF-8 an identifier sent on a wire holds.
    private static let maximumWireByteCount = 128

    /// Whether `text` can be an identifier that goes where these limits are for.
    package func admits(_ text: String) -> Bool {
        switch self {
        case .wire: !text.isEmpty && text.utf8.count <= Self.maximumWireByteCount
        case .device: !text.isEmpty
        }
    }
}
