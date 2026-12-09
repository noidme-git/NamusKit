/// How a data channel delivers what's sent on it.
///
/// A channel is named by its label, which both sides use for it. By default it delivers everything, in order, as a
/// stream over TCP would; a channel for live state, where only the latest message matters, can give that up.
public struct DataChannelConfiguration: Sendable, Hashable {
    /// The channel's label, the same on both sides. It's the app's own word, never personal data.
    public var label: String
    /// Whether messages arrive in the order they were sent.
    public var isOrdered: Bool
    /// How many times a lost message is sent again before it's given up; nil to send it until it arrives.
    public var maximumRetransmits: Int?

    /// Creates a channel's configuration.
    ///
    /// - Parameters:
    ///   - label: The channel's label, the same on both sides.
    ///   - isOrdered: Whether messages arrive in order; true by default.
    ///   - maximumRetransmits: How many times a lost message is sent again; nil, the default, until it arrives.
    public init(label: String, isOrdered: Bool = true, maximumRetransmits: Int? = nil) {
        self.label = label
        self.isOrdered = isOrdered
        self.maximumRetransmits = maximumRetransmits
    }
}
