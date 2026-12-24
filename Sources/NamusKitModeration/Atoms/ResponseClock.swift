import NamusKitCore

/// How soon an operator promises to answer reports of a kind: to acknowledge them, and to resolve them.
///
/// The catalogue names its clocks, and each reason names the clock its reports run on. A clock is coded with its
/// times in whole seconds, as the operator's server writes them. Pure value code: it doesn't log.
public struct ResponseClock: Sendable, Hashable, Identifiable {
    /// The clock's identifier, which reasons name.
    public var id: ID
    /// How soon the operator acknowledges a report; nil when it promises nothing.
    public var acknowledgeWithin: Duration?
    /// How soon the operator resolves a report; nil when it promises nothing.
    public var resolveWithin: Duration?

    /// Creates a clock.
    ///
    /// - Parameters:
    ///   - id: Its identifier.
    ///   - acknowledgeWithin: How soon a report is acknowledged; nil for no promise.
    ///   - resolveWithin: How soon a report is resolved; nil for no promise.
    public init(id: ID, acknowledgeWithin: Duration? = nil, resolveWithin: Duration? = nil) {
        self.id = id
        self.acknowledgeWithin = acknowledgeWithin
        self.resolveWithin = resolveWithin
    }

    /// Whether every time the clock promises is after a report is filed: one of zero or less would make the report
    /// due as, or before, it's filed.
    var keepsTheRules: Bool {
        [acknowledgeWithin, resolveWithin].compactMap { $0 }.allSatisfy { $0 > .zero }
    }
}

extension ResponseClock: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, acknowledgeWithin, resolveWithin
    }

    /// Reads a clock, its times in whole seconds.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ID.self, forKey: .id)
        acknowledgeWithin = try container.decodeIfPresent(Int64.self, forKey: .acknowledgeWithin).map(Duration.seconds)
        resolveWithin = try container.decodeIfPresent(Int64.self, forKey: .resolveWithin).map(Duration.seconds)
    }

    /// Writes a clock, its times in whole seconds.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(acknowledgeWithin?.components.seconds, forKey: .acknowledgeWithin)
        try container.encodeIfPresent(resolveWithin?.components.seconds, forKey: .resolveWithin)
    }
}

extension ResponseClock {
    /// A clock's identifier, as the operator names it: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    /// It's coded as that text.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a clock's identifier from the operator's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
