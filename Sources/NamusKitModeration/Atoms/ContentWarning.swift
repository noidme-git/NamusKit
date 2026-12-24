/// A warning that something may upset a person, so the app can ask before showing it: from its author, or from the
/// operator.
///
/// Its reason is the author's or the operator's own words, never logged. Pure value code: it doesn't log.
public struct ContentWarning: Sendable, Hashable, Codable {
    /// Why it warns, in the words of whoever set it; nil when they gave none.
    public var reason: String?
    /// Who set it.
    public var source: Source

    /// Creates a warning.
    ///
    /// - Parameters:
    ///   - reason: Why it warns, in the words of whoever set it; nil for none.
    ///   - source: Who set it.
    public init(reason: String? = nil, source: Source) {
        self.reason = reason
        self.source = source
    }
}

extension ContentWarning {
    /// Who set a warning.
    public enum Source: String, Sendable, Hashable, Codable, CaseIterable {
        /// The person who made the thing.
        case author
        /// The operator, after moderation.
        case `operator`
    }
}
