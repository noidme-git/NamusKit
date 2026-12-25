import Foundation

extension Event {
    /// One of an event's tags: a name and the values after it, such as `["p", "<public key>", "<relay URL>"]`.
    ///
    /// Single-letter names are indexed by relays, so filters can match them (``Filter/tags``). Make the common ones
    /// with ``publicKey(_:relay:)``, ``event(_:relay:)``, ``address(_:relay:)``, ``identifier(_:)``, ``kind(_:)`` and
    /// ``expiration(_:)``, and any other with ``init(_:_:)``.
    public struct Tag: Sendable, Hashable {
        /// The tag's name: its first field, such as "p" or "e".
        public let name: String

        /// The fields after the name, often a single value.
        public let values: [String]

        /// A tag from its name and its values.
        public init(_ name: String, _ values: [String] = []) {
            self.name = name
            self.values = values
        }

        /// A tag from all its fields, the first being its name.
        ///
        /// - Throws: ``NostrError/malformedEvent`` when there are no fields, as a tag has at least its name.
        public init(fields: [String]) throws(NostrError) {
            guard let name = fields.first else { throw .malformedEvent }
            self.init(name, Array(fields.dropFirst()))
        }

        /// All the tag's fields: its name, then its values.
        public var fields: [String] {
            [name] + values
        }

        /// The tag's first value, if it has one: the key, ID or date most tags carry.
        public var value: String? {
            values.first
        }

        /// A `p` tag: the event refers to, or is for, the owner of `publicKey`.
        ///
        /// - Parameter relay: A relay where the key's owner may be found, as a hint.
        public static func publicKey(_ publicKey: PublicKey, relay: URL? = nil) -> Tag {
            Tag("p", [publicKey.hexEncodedString()] + (relay.map { [$0.absoluteString] } ?? []))
        }

        /// An `e` tag: the event refers to the event with ID `id`, such as one it replies to.
        ///
        /// - Parameter relay: A relay where the event may be found, as a hint.
        public static func event(_ id: Event.ID, relay: URL? = nil) -> Tag {
            Tag("e", [id.hexEncodedString()] + (relay.map { [$0.absoluteString] } ?? []))
        }

        /// An `a` tag: the event refers to whichever version of a replaceable or addressable event is at
        /// `address`, such as the listing a deletion takes down (NIP-01, NIP-09).
        ///
        /// - Parameter relay: A relay where the event may be found, as a hint.
        public static func address(_ address: Event.Address, relay: URL? = nil) -> Tag {
            Tag("a", [address.tagValue] + (relay.map { [$0.absoluteString] } ?? []))
        }

        /// A `d` tag: the identifier that, with its kind and author, gives an addressable event its address
        /// (NIP-01).
        public static func identifier(_ identifier: String) -> Tag {
            Tag("d", [identifier])
        }

        /// A `k` tag: the event refers to events of `kind`, as a deletion names the kinds it deletes (NIP-09).
        public static func kind(_ kind: Event.Kind) -> Tag {
            Tag("k", [String(kind.rawValue)])
        }

        /// An `expiration` tag (NIP-40): relays may delete the event from `date` on, and clients should ignore it
        /// from then.
        ///
        /// The date is written in whole seconds, rounded down and kept within the range event dates have.
        public static func expiration(_ date: Date) -> Tag {
            Tag("expiration", [String(UnsignedEvent.timestamp(of: date))])
        }
    }
}

extension Event.Tag: Codable {
    /// Reads a tag from its JSON array of strings.
    public init(from decoder: any Decoder) throws {
        try self.init(fields: try decoder.singleValueContainer().decode([String].self))
    }

    /// Writes the tag as its JSON array of strings.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(fields)
    }
}
