/// One entry of a peer connection's statistics report, as plain values: what an engine reads from WebRTC's report.
///
/// The types and names are the W3C WebRTC statistics ones: an entry of type `candidate-pair` with a `state` of
/// `succeeded`, `remote-inbound-rtp` with `fractionLost`, and so on. ``CallQuality`` reads a report of them.
public struct StatisticsEntry: Sendable, Hashable {
    /// The entry's identifier, which other entries refer to, such as a pair's `localCandidateId`.
    public var id: String
    /// The entry's type, such as `candidate-pair` or `inbound-rtp`.
    public var type: String
    /// Its text values, such as `state` or `kind`.
    public var strings: [String: String]
    /// Its numeric values, such as `bytesReceived` or `currentRoundTripTime`, with Booleans as 0 or 1.
    public var numbers: [String: Double]

    /// Creates an entry.
    public init(id: String, type: String, strings: [String: String] = [:], numbers: [String: Double] = [:]) {
        self.id = id
        self.type = type
        self.strings = strings
        self.numbers = numbers
    }
}
