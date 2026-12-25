extension Event {
    /// What an event is, as a number from 0 to 65,535: a note, a reaction, a seal, a gift wrap…
    ///
    /// This is the kit's one table of kinds: the kinds its codecs and an app's adapters name are here, each with the
    /// number its NIP gives it. Write any other as a number, such as `Event.Kind(rawValue: 30023)` or just `30023`.
    /// The number's range also says how relays keep the event (NIP-01): see ``isReplaceable``, ``isEphemeral`` and
    /// ``isAddressable``.
    public struct Kind: RawRepresentable, Sendable, Hashable, Comparable, ExpressibleByIntegerLiteral {
        /// The kinds that exist: 0 to 65,535.
        static let validRange = 0...65_535

        /// The kind's number.
        public let rawValue: Int

        /// A kind from its number, which should be within 0...65,535; relays refuse events of other kinds.
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// A kind from its number.
        public init(integerLiteral value: Int) {
            rawValue = value
        }

        /// Whether `lhs` has a lower number than `rhs`.
        public static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        /// 0: a profile's metadata, as JSON content (NIP-01).
        public static let metadata: Kind = 0
        /// 1: a short text note (NIP-01).
        public static let textNote: Kind = 1
        /// 3: the keys a person follows (NIP-02).
        public static let followList: Kind = 3
        /// 5: a request to delete earlier events (NIP-09).
        public static let deletion: Kind = 5
        /// 7: a reaction to an event (NIP-25).
        public static let reaction: Kind = 7
        /// 13: a seal, an event encrypted to one recipient and signed by its real author (NIP-59).
        public static let seal: Kind = 13
        /// 14: a private chat message, sent only as a gift-wrapped rumor (NIP-17).
        public static let directMessage: Kind = 14
        /// 62: a request that relays delete everything its author published to them before it (NIP-62).
        public static let requestToVanish: Kind = 62
        /// 1059: a gift wrap, a seal encrypted again under a one-time key (NIP-59).
        public static let giftWrap: Kind = 1059
        /// 1984: a report of a person or of what they published, to whoever moderates it (NIP-56).
        public static let report: Kind = 1984
        /// 1985: a label about other events, people or things, in a namespace (NIP-32), as moderators publish.
        public static let label: Kind = 1985
        /// 10000: the people, words, topics and threads a person mutes, as a list (NIP-51).
        public static let muteList: Kind = 10000
        /// 10002: the relays a person reads from and writes to (NIP-65).
        public static let relayList: Kind = 10002
        /// 10003: the things a person bookmarked, such as notes and listings, as a list (NIP-51).
        public static let bookmarks: Kind = 10003
        /// 10050: the relays a person receives private messages on (NIP-17).
        public static let directMessageRelays: Kind = 10050
        /// 22242: a client's response to a relay's challenge, presenting the key that signs it (NIP-42).
        public static let challengeResponse: Kind = 22242
        /// 24242: an authorization for a Blossom server to take or delete one blob, by the key that signs it
        /// (BUD-01).
        public static let blobAuthorization: Kind = 24242
        /// 27235: an authorization for one HTTP request, by the key that signs it (NIP-98).
        public static let httpAuthorization: Kind = 27235
        /// 30078: an app's own data, kept on relays under a `d` tag the app chooses (NIP-78).
        public static let applicationData: Kind = 30078
        /// 30402: a classified listing, something offered for sale or wanted (NIP-99).
        public static let classifiedListing: Kind = 30402
        /// 30403: a classified listing that's a draft, or no longer on offer (NIP-99).
        public static let inactiveClassifiedListing: Kind = 30403

        /// Whether a relay keeps only the newest event of this kind for each author: 0, 3 and 10000–19999.
        public var isReplaceable: Bool {
            rawValue == 0 || rawValue == 3 || (10_000..<20_000).contains(rawValue)
        }

        /// Whether a relay passes events of this kind on without keeping them: 20000–29999.
        public var isEphemeral: Bool {
            (20_000..<30_000).contains(rawValue)
        }

        /// Whether a relay keeps only the newest event of this kind for each author and `d` tag: 30000–39999.
        public var isAddressable: Bool {
            (30_000..<40_000).contains(rawValue)
        }
    }
}

extension Event.Kind: CustomStringConvertible {
    /// The kind's number.
    public var description: String {
        String(rawValue)
    }
}

extension Event.Kind: Codable {
    /// Reads a kind from its number.
    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(Int.self)
    }

    /// Writes the kind as its number.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
