import Foundation

/// What a relay accepts, as its information document says (NIP-11's `limitation`), with a conservative fallback for
/// each limit it leaves out that a client can safely guess.
///
/// A limit a relay doesn't publish, or publishes as a value that can't be a limit, falls back to its value in
/// ``conservative``: zero or less, a fraction, a number too large for an `Int`, or anything but a number. Where
/// ``conservative`` has no value, such as for ``maxMessageLength`` and the dates an event may have, the limit stays
/// `nil`: the relay said nothing, and the caller decides what to assume. The fallbacks are within what common relays
/// allow, so a client that keeps to them is rarely refused a request.
///
/// Beside NIP-11's own fields it reads two extensions, in the same `limitation` object: `max_filter_values`, the most
/// values one filter may hold across all its lists, and `write_buckets`, how fast one network and one key may write.
///
/// ```json
/// "limitation": {
///   "max_message_length": 131072, "max_subscriptions": 20, "max_limit": 500, "default_limit": 100, "max_filters": 50,
///   "max_filter_values": 64, "max_event_tags": 100, "max_content_length": 32768,
///   "created_at_lower_limit": 259200, "created_at_upper_limit": 900,
///   "write_buckets": {
///     "network": {"burst": 60, "refill_per_second": 3},
///     "key": {"burst": 20, "refill_per_second": 0.2}
///   }
/// }
/// ```
///
/// It encodes as that same object, so a relay written in Swift publishes its limits with `JSONEncoder`, and decodes
/// from it leniently: one field that can't be read falls back on its own, and only a `limitation` that isn't a JSON
/// object fails.
public struct RelayLimits: Sendable, Equatable, Codable {
    /// How fast one sender may write: a token bucket, as NamusKitAPI's `WriteBudget` keeps one.
    public struct WriteBucket: Sendable, Equatable, Codable {
        /// How many writes may go at once, when the bucket is full.
        public var burst: Int

        /// How many writes the bucket gains each second, never above ``burst``.
        public var refillPerSecond: Double

        /// Creates a bucket that holds `burst` writes and refills by `refillPerSecond` each second.
        ///
        /// - Parameters:
        ///   - burst: How many writes may go at once.
        ///   - refillPerSecond: How many writes the bucket gains each second.
        public init(burst: Int, refillPerSecond: Double) {
            self.burst = burst
            self.refillPerSecond = refillPerSecond
        }

        /// Reads a bucket from its JSON object.
        ///
        /// - Throws: `DecodingError` when the object lacks a whole burst above zero or a refill above zero.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: WriteBucketKeys.self)
            guard let burst = RelayLimits.count(container, .burst),
                  let refill = try? container.decode(Double.self, forKey: .refillPerSecond),
                  refill.isFinite, refill > 0 else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Not a write bucket")
                )
            }
            self.init(burst: burst, refillPerSecond: refill)
        }

        /// Writes the bucket as its JSON object.
        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: WriteBucketKeys.self)
            try container.encode(burst, forKey: .burst)
            try container.encode(refillPerSecond, forKey: .refillPerSecond)
        }
    }

    /// The most bytes one message to the relay may hold (`max_message_length`), or `nil` when it isn't published.
    public var maxMessageLength: Int?

    /// The most subscriptions one connection may keep open (`max_subscriptions`): 20 when it isn't published.
    public var maxSubscriptions: Int

    /// The most events one filter may ask for with its `limit` (`max_limit`): 500 when it isn't published.
    public var maxLimit: Int

    /// The most stored events the relay sends for a filter without a `limit` (`default_limit`), or `nil` when it isn't
    /// published.
    public var defaultLimit: Int?

    /// The most filters one request may hold (`max_filters`): 10 when it isn't published.
    public var maxFiltersPerRequest: Int

    /// The most values one filter may hold across all its lists, its IDs, authors, kinds and tag values together
    /// (the extension `max_filter_values`): 50 when it isn't published.
    public var maxValuesPerFilter: Int

    /// The most tags one event may have (`max_event_tags`), or `nil` when it isn't published.
    public var maxEventTags: Int?

    /// The most characters an event's content may hold (`max_content_length`), or `nil` when it isn't published.
    public var maxContentLength: Int?

    /// The fewest leading zero bits an event's ID must have (`min_pow_difficulty`), or `nil` when the relay asks for
    /// no proof of work.
    public var minPowDifficulty: Int?

    /// Whether the relay asks a client to log in (NIP-42) before it accepts anything (`auth_required`).
    public var authRequired: Bool

    /// Whether the relay accepts events only from some authors or of some kinds (`restricted_writes`).
    public var restrictedWrites: Bool

    /// How long before the relay's present time an event may be dated, in whole seconds (`created_at_lower_limit`),
    /// or `nil` when it isn't published.
    public var oldestAccepted: Duration?

    /// How long after the relay's present time an event may be dated, in whole seconds (`created_at_upper_limit`),
    /// or `nil` when it isn't published.
    public var newestAccepted: Duration?

    /// How fast the devices behind one network address, which the relay counts as one sender, may write together
    /// (the extension `write_buckets.network`), or `nil` when it isn't published.
    public var writesPerNetwork: WriteBucket?

    /// How fast one author's key may write, from any network (the extension `write_buckets.key`), or `nil` when it
    /// isn't published.
    public var writesPerKey: WriteBucket?

    /// The limits a client keeps to when a relay publishes none: 10 filters a request, 50 values a filter, a `limit`
    /// of 500, 20 subscriptions, and no other limit known, the dates an event may have among them.
    public static let conservative = RelayLimits(
        maxSubscriptions: 20,
        maxLimit: 500,
        maxFiltersPerRequest: 10,
        maxValuesPerFilter: 50
    )

    private init(maxSubscriptions: Int, maxLimit: Int, maxFiltersPerRequest: Int, maxValuesPerFilter: Int) {
        self.maxSubscriptions = maxSubscriptions
        self.maxLimit = maxLimit
        self.maxFiltersPerRequest = maxFiltersPerRequest
        self.maxValuesPerFilter = maxValuesPerFilter
        authRequired = false
        restrictedWrites = false
    }

    /// The most stored events a relay keeping to these limits sends for `filter`: its `limit`, within ``maxLimit``;
    /// for a filter without one, ``defaultLimit`` within it, or as many as ``conservative`` asks for at most when the
    /// relay doesn't publish one.
    func mostStoredEvents(for filter: Filter) -> Int {
        min(filter.limit ?? defaultLimit ?? Self.conservative.maxLimit, maxLimit)
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey {
        case maxMessageLength = "max_message_length"
        case maxSubscriptions = "max_subscriptions"
        case maxLimit = "max_limit"
        case defaultLimit = "default_limit"
        case maxFiltersPerRequest = "max_filters"
        case maxValuesPerFilter = "max_filter_values"
        case maxEventTags = "max_event_tags"
        case maxContentLength = "max_content_length"
        case minPowDifficulty = "min_pow_difficulty"
        case authRequired = "auth_required"
        case restrictedWrites = "restricted_writes"
        case oldestAccepted = "created_at_lower_limit"
        case newestAccepted = "created_at_upper_limit"
        case writeBuckets = "write_buckets"
    }

    private enum BucketKeys: String, CodingKey {
        case network, key
    }

    /// Reads the limits a `limitation` object publishes, each one it leaves out or that can't be a limit falling
    /// back as the type describes.
    ///
    /// - Throws: `DecodingError` only when the value isn't a JSON object.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.conservative
        self = fallback
        maxMessageLength = Self.count(container, .maxMessageLength)
        maxSubscriptions = Self.count(container, .maxSubscriptions) ?? fallback.maxSubscriptions
        maxLimit = Self.count(container, .maxLimit) ?? fallback.maxLimit
        defaultLimit = Self.count(container, .defaultLimit)
        maxFiltersPerRequest = Self.count(container, .maxFiltersPerRequest) ?? fallback.maxFiltersPerRequest
        maxValuesPerFilter = Self.count(container, .maxValuesPerFilter) ?? fallback.maxValuesPerFilter
        maxEventTags = Self.count(container, .maxEventTags)
        maxContentLength = Self.count(container, .maxContentLength)
        minPowDifficulty = Self.count(container, .minPowDifficulty)
        authRequired = (try? container.decode(Bool.self, forKey: .authRequired)) ?? fallback.authRequired
        restrictedWrites = (try? container.decode(Bool.self, forKey: .restrictedWrites)) ?? fallback.restrictedWrites
        oldestAccepted = Self.count(container, .oldestAccepted).map { .seconds($0) }
        newestAccepted = Self.count(container, .newestAccepted).map { .seconds($0) }
        let buckets = try? container.nestedContainer(keyedBy: BucketKeys.self, forKey: .writeBuckets)
        writesPerNetwork = try? buckets?.decode(WriteBucket.self, forKey: .network)
        writesPerKey = try? buckets?.decode(WriteBucket.self, forKey: .key)
    }

    /// Writes the limits as a `limitation` object, the extensions included, leaving out each limit that's `nil`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(maxMessageLength, forKey: .maxMessageLength)
        try container.encode(maxSubscriptions, forKey: .maxSubscriptions)
        try container.encode(maxLimit, forKey: .maxLimit)
        try container.encodeIfPresent(defaultLimit, forKey: .defaultLimit)
        try container.encode(maxFiltersPerRequest, forKey: .maxFiltersPerRequest)
        try container.encode(maxValuesPerFilter, forKey: .maxValuesPerFilter)
        try container.encodeIfPresent(maxEventTags, forKey: .maxEventTags)
        try container.encodeIfPresent(maxContentLength, forKey: .maxContentLength)
        try container.encodeIfPresent(minPowDifficulty, forKey: .minPowDifficulty)
        try container.encode(authRequired, forKey: .authRequired)
        try container.encode(restrictedWrites, forKey: .restrictedWrites)
        try container.encodeIfPresent(oldestAccepted?.components.seconds, forKey: .oldestAccepted)
        try container.encodeIfPresent(newestAccepted?.components.seconds, forKey: .newestAccepted)
        if writesPerNetwork != nil || writesPerKey != nil {
            var buckets = container.nestedContainer(keyedBy: BucketKeys.self, forKey: .writeBuckets)
            try buckets.encodeIfPresent(writesPerNetwork, forKey: .network)
            try buckets.encodeIfPresent(writesPerKey, forKey: .key)
        }
    }

    /// The whole number above zero at `key`, or `nil` when there's none: the field is missing, or holds anything else.
    fileprivate static func count<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> Int? {
        guard let number = try? container.decode(Double.self, forKey: key),
              let count = Int(exactly: number), count > 0 else {
            return nil
        }
        return count
    }
}

/// The fields of a write bucket's JSON object.
private enum WriteBucketKeys: String, CodingKey {
    case burst
    case refillPerSecond = "refill_per_second"
}
