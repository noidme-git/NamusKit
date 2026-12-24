/// An event's warning that its content may be sensitive, such as nudity or violence, so a client hides it until the
/// person chooses to see it (NIP-36): a `content-warning` tag, with an optional reason.
///
/// Read an event's with ``Event/contentWarning``, and write one with ``Event/Tag/contentWarning(_:)``.
public struct ContentWarningTag: Sendable, Hashable {
    /// Why the content may be sensitive, in the author's words; nil when they gave none, never empty.
    public let reason: String?

    /// A warning, with the author's reason when they gave one; an empty reason counts as none.
    public init(reason: String? = nil) {
        self.reason = reason?.isEmpty == true ? nil : reason
    }
}
