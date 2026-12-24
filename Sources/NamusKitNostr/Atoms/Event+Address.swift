import Foundation

extension Event {
    /// The address of a replaceable or addressable event (NIP-01): its kind, its author and its `d` tag's value, which
    /// together name whichever version of the event is newest.
    ///
    /// A relay keeps only the newest event at an address, so an address names a thing that changes, such as a
    /// profile, a list or a classified listing, where an event's ``Event/ID`` names one version of it. Its tag value,
    /// `<kind>:<author>:<d>`, is what `a` tags carry; ``NostrEntity/address(_:relays:)`` is its `naddr` form (NIP-19),
    /// for people to copy and share.
    ///
    /// ```swift
    /// let address = Event.Address(kind: .classifiedListing, author: key.publicKey, identifier: "bike")
    /// let filter = Filter(authors: [key.publicKey], kinds: [.classifiedListing], tags: ["d": ["bike"]])
    /// ```
    public struct Address: Sendable, Hashable {
        /// The kind of the events at the address: replaceable or addressable.
        public let kind: Kind

        /// The author of the events at the address: only their events can be there.
        public let author: PublicKey

        /// The value of the `d` tag of the events at the address; empty for a replaceable kind, which has one address
        /// per author.
        public let identifier: String

        /// The address of `author`'s events of `kind` with the `d` tag `identifier`; nil when the kind has no
        /// addresses, being neither replaceable nor addressable, or when it's replaceable and `identifier` isn't
        /// empty.
        ///
        /// - Parameters:
        ///   - kind: A replaceable or addressable kind.
        ///   - author: The events' author.
        ///   - identifier: The `d` tag's value; empty by default, as a replaceable kind needs.
        public init?(kind: Kind, author: PublicKey, identifier: String = "") {
            guard kind.isAddressable || (kind.isReplaceable && identifier.isEmpty) else { return nil }
            self.kind = kind
            self.author = author
            self.identifier = identifier
        }

        /// Reads an address from its tag value, `<kind>:<author>:<d>`: the kind's number, the author's key in 64
        /// lowercase hex digits, and the `d` tag's value, which may hold colons.
        ///
        /// Gives nil for text that isn't an address, and for an address ``init(kind:author:identifier:)`` refuses.
        public init?(tagValue: some StringProtocol) {
            let parts = tagValue.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3,
                  parts[0].allSatisfy(\.isASCIIDigit), parts[0].count <= 5,
                  let number = Int(parts[0]), Kind.validRange.contains(number),
                  let author = try? PublicKey(hexEncoded: parts[1]) else {
                return nil
            }
            self.init(kind: Kind(rawValue: number), author: author, identifier: String(parts[2]))
        }

        /// The address as `a` tags carry it: `<kind>:<author>:<d>`, the author in lowercase hex.
        public var tagValue: String {
            "\(kind.rawValue):\(author.hexEncodedString()):\(identifier)"
        }
    }
}

extension Event.Address: Codable {
    /// Reads an address from its tag value.
    ///
    /// - Throws: `DecodingError.dataCorrupted` when the text isn't an address.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let address = Event.Address(tagValue: try container.decode(String.self)) else {
            // The text stays out: it names a person's key.
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an event address")
        }
        self = address
    }

    /// Writes the address as its tag value.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(tagValue)
    }
}

extension Character {
    /// Whether the character is one of the ASCII digits 0 to 9, as a kind's number is written.
    fileprivate var isASCIIDigit: Bool {
        ("0"..."9").contains(self)
    }
}
