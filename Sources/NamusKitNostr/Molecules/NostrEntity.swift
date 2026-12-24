import Foundation
import NamusKitWire

/// A link to something on Nostr: a person, an event, or an addressable event's newest version, with relays where it
/// may be found (NIP-19).
///
/// Its ``bech32`` text is what people copy and share: an `nprofile`, `nevent` or `naddr`. ``init(bech32:)`` reads
/// those, and a key's `npub` or an event's `note` too. A private key's `nsec` is never a link: only
/// ``PrivateKey/init(nsec:)`` reads it, so a pasted link can never import a key.
///
/// ```swift
/// let link = try NostrEntity.address(listing, relays: [relay]).bech32   // "naddr1…"
/// if case .address(let address, let relays) = try NostrEntity(bech32: pasted) { … }
/// ```
///
/// Relays are hints: only `ws` and `wss` URLs are kept, read or written, and a link leaves out those that would take
/// its text past NIP-19's 5,000 characters.
public enum NostrEntity: Sendable, Hashable {
    /// A person, by their key: an `nprofile`, or an `npub`, which has no relays.
    case profile(PublicKey, relays: [URL] = [])

    /// An event, by its ID, with its author and kind if the link gives them: an `nevent`, or a `note`, which gives
    /// only the ID.
    case event(Event.ID, relays: [URL] = [], author: PublicKey? = nil, kind: Event.Kind? = nil)

    /// Whichever version of a replaceable or addressable event is newest at an address: an `naddr`.
    case address(Event.Address, relays: [URL] = [])

    /// Reads a link: an `nprofile`, `nevent` or `naddr`, or an `npub` or `note`, in either case but not both.
    ///
    /// Records of types NIP-19 doesn't define are skipped, as it asks, and relay hints that aren't `ws` or `wss` URLs
    /// are dropped.
    ///
    /// - Throws: ``NostrError/unsupportedEntity(prefix:)`` for valid bech32 that isn't a link, such as an `nsec`;
    ///   ``NostrError/invalidBech32`` for text that isn't bech32 or is longer than 5,000 characters, and for records
    ///   that miss what the link's kind holds, hold a record that may appear once twice, or hold a kind past 65,535;
    ///   ``NostrError/invalidKey`` and ``NostrError/invalidEventID`` for a key or an event ID that isn't one.
    public init(bech32 text: String) throws(NostrError) {
        let (prefix, data) = try Bech32.decode(text)
        switch prefix {
        case "npub":
            self = .profile(try PublicKey(rawRepresentation: data))
        case "note":
            self = .event(try Event.ID(rawRepresentation: data))
        case "nprofile":
            let records = try LinkRecords(data)
            self = .profile(try PublicKey(rawRepresentation: records.special()), relays: records.relays)
        case "nevent":
            let records = try LinkRecords(data)
            let id = try Event.ID(rawRepresentation: records.special())
            var author: PublicKey?
            if let bytes = records.author {
                author = try PublicKey(rawRepresentation: bytes)
            }
            self = .event(id, relays: records.relays, author: author, kind: try records.kind())
        case "naddr":
            let records = try LinkRecords(data)
            guard let authorBytes = records.author else { throw .invalidBech32 }
            let author = try PublicKey(rawRepresentation: authorBytes)
            guard let identifier = String(bytes: try records.special(), encoding: .utf8),
                  let kind = try records.kind(),
                  let address = Event.Address(kind: kind, author: author, identifier: identifier) else {
                throw .invalidBech32
            }
            self = .address(address, relays: records.relays)
        default:
            throw .unsupportedEntity(prefix: prefix)
        }
    }

    /// The link as people copy and share it: an `nprofile`, `nevent` or `naddr`, in lowercase, with its records in
    /// the order of their types, as NIP-19's example writes them. A key alone is ``PublicKey/npub``, and an event's
    /// ID alone ``Event/ID/note``.
    ///
    /// Relay hints that aren't `ws` or `wss` URLs, or are longer than a record's 255 bytes, are left out, and so are
    /// the hints from the first that would take the text past 5,000 characters, so ``init(bech32:)`` reads every link
    /// written. An event's kind outside 0 to 65,535, which no relay takes, is left out too.
    ///
    /// - Throws: ``NostrError/identifierTooLong`` when an address's identifier is longer than an `naddr` holds.
    public var bech32: String {
        get throws(NostrError) {
            switch self {
            case .profile(let key, let relays):
                return LinkRecords.text(prefix: "nprofile", special: key.rawRepresentation, relays: relays)
            case .event(let id, let relays, let author, let kind):
                return LinkRecords.text(
                    prefix: "nevent",
                    special: id.rawRepresentation,
                    relays: relays,
                    author: author,
                    kind: kind.flatMap { Event.Kind.validRange.contains($0.rawValue) ? $0 : nil }
                )
            case .address(let address, let relays):
                let identifier = Data(address.identifier.utf8)
                guard identifier.count <= LinkRecords.maximumValueCount else { throw .identifierTooLong }
                return LinkRecords.text(
                    prefix: "naddr", special: identifier, relays: relays, author: address.author, kind: address.kind
                )
            }
        }
    }
}

/// A link's records (NIP-19), read by type: what the link names (type 0), relay hints (1), an author's key (2) and a
/// kind, as four bytes, big-endian (3). Other types are skipped.
private struct LinkRecords {
    private static let specialType: UInt64 = 0
    private static let relayType: UInt64 = 1
    private static let authorType: UInt64 = 2
    private static let kindType: UInt64 = 3

    /// The most bytes a record's value holds: its length is one byte.
    static let maximumValueCount = 255

    /// The value of the record of type 2, if there is one.
    let author: Data?

    /// The relay hints that are `ws` or `wss` URLs, in order.
    let relays: [URL]

    private let specialValue: Data?
    private let kindValue: Data?

    /// Reads the records in `data`.
    ///
    /// - Throws: ``NostrError/invalidBech32`` when a record is cut short, or one of types 0, 2 or 3 appears twice.
    init(_ data: Data) throws(NostrError) {
        let records: [TLVRecord]
        do {
            records = try Bech32.tlv.decode(data)
        } catch {
            throw .invalidBech32
        }
        var once: [UInt64: Data] = [:]
        var relays: [URL] = []
        for record in records {
            switch record.tag {
            case Self.relayType:
                if let relay = String(bytes: record.value, encoding: .utf8).flatMap(URL.init(string:)),
                   Self.isRelayHint(relay) {
                    relays.append(relay)
                }
            case Self.specialType, Self.authorType, Self.kindType:
                guard once.updateValue(record.value, forKey: record.tag) == nil else { throw .invalidBech32 }
            default:
                continue
            }
        }
        specialValue = once[Self.specialType]
        author = once[Self.authorType]
        kindValue = once[Self.kindType]
        self.relays = relays
    }

    /// The value of the record of type 0, which every link holds.
    ///
    /// - Throws: ``NostrError/invalidBech32`` when it's missing.
    func special() throws(NostrError) -> Data {
        guard let specialValue else { throw .invalidBech32 }
        return specialValue
    }

    /// The kind the link gives, if it gives one.
    ///
    /// - Throws: ``NostrError/invalidBech32`` when it isn't four bytes, or is past the last kind, 65,535.
    func kind() throws(NostrError) -> Event.Kind? {
        guard let kindValue else { return nil }
        guard kindValue.count == 4 else { throw .invalidBech32 }
        let number = kindValue.reduce(0) { $0 << 8 | Int($1) }
        guard Event.Kind.validRange.contains(number) else { throw .invalidBech32 }
        return Event.Kind(rawValue: number)
    }

    /// A link's text under `prefix`: its records in the order of their types, and of the relay hints a link keeps, as
    /// many of the first as fit within the text's limit.
    ///
    /// - Precondition: `special` is at most 255 bytes, and `kind` within 0...65,535.
    static func text(
        prefix: String, special: Data, relays: [URL], author: PublicKey? = nil, kind: Event.Kind? = nil
    ) -> String {
        var records = [TLVRecord(tag: specialType, value: special)]
        var room = Bech32.maximumDataCount(prefix: prefix) - 2 - special.count - (author == nil ? 0 : 34)
            - (kind == nil ? 0 : 6)
        for relay in relays where isRelayHint(relay) {
            let value = Data(relay.absoluteString.utf8)
            guard value.count <= maximumValueCount else { continue }
            guard 2 + value.count <= room else { break }
            room -= 2 + value.count
            records.append(TLVRecord(tag: relayType, value: value))
        }
        if let author {
            records.append(TLVRecord(tag: authorType, value: author.rawRepresentation))
        }
        if let kind {
            let bytes = (0..<4).map { UInt8(truncatingIfNeeded: kind.rawValue >> (24 - 8 * $0)) }
            records.append(TLVRecord(tag: kindType, value: Data(bytes)))
        }
        do {
            return Bech32.encode(try Bech32.tlv.encode(records), prefix: prefix)
        } catch {
            preconditionFailure("Every record's value fits its one-byte length.")
        }
    }

    /// Whether `url` is a relay hint a link keeps: a `ws` or `wss` URL with a host.
    private static func isRelayHint(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host(percentEncoded: true) else { return false }
        return (scheme == "ws" || scheme == "wss") && !host.isEmpty
    }
}
