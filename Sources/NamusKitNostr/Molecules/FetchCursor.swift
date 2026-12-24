import CryptoKit
import Foundation
import NamusKitWire

/// Where a paged fetch stopped, to go on from there: what a ``FetchPage`` gives as its ``FetchPage/next``, and a
/// fetch of the same events takes back as its cursor.
///
/// It's opaque: keep its ``text``, at most 4 KiB of base64url, and read it back with ``init(_:)``, after a relaunch
/// too. Inside, it holds the second the next page starts at and the events of that second already returned, so the
/// next page sends none of them again, and a short digest of the events its filters select. A fetch of other events
/// refuses it, as it refuses text no fetch gave, with ``NostrError/invalidCursor``; a fetch whose filters differ only
/// in their `since`, `until` or `limit` takes it.
///
/// ```swift
/// var cursor = try savedText.map(FetchCursor.init)
/// repeat {
///     let page = try await relays.fetch(filters, on: nil, pageSize: 200, after: cursor)
///     show(page.events)
///     cursor = page.next
/// } while cursor != nil
/// ```
public struct FetchCursor: Sendable, Hashable {
    /// The cursor as text: base64url, at most 4 KiB, to keep and read back with ``init(_:)``.
    public let text: String

    /// The digest of the events the filters it was given for select.
    let filtersDigest: Data
    /// The second the next page reads from, down: whole seconds since 1970.
    let until: Int
    /// The first bytes of the IDs of the events dated `until` already returned.
    let seen: Set<Data>

    /// The most characters of text a cursor holds.
    static let maximumLength = 4_096
    /// The most events of one second a cursor remembers, which keeps its text within ``maximumLength``. A fetch never
    /// returns more of one second than this, so the rest of a fuller second is skipped.
    static let capacity = 380
    /// How many bytes of an event's ID a cursor keeps: enough that two events of one second never share them.
    static let prefixLength = 8
    /// How many bytes of the filters' SHA-256 a cursor keeps.
    static let digestLength = 8
    /// The version of the records a cursor holds.
    private static let version: UInt64 = 1

    /// The tags of a cursor's TLV records.
    private enum Tag {
        static let version: UInt64 = 0
        static let filtersDigest: UInt64 = 1
        static let until: UInt64 = 2
        static let seen: UInt64 = 3
    }

    /// Reads a cursor from its ``text``.
    ///
    /// - Throws: ``NostrError/invalidCursor`` when the text is longer than 4 KiB, isn't base64url, or doesn't hold a
    ///   cursor of this version: never anything else, whatever the text.
    public init(_ text: String) throws(NostrError) {
        guard text.utf8.count <= Self.maximumLength,
              let bytes = try? Base64URL.decode(text) else {
            throw .invalidCursor
        }
        let fields = try TLVFields(decoding: bytes, repeats: .never, malformed: NostrError.invalidCursor)
        guard try fields.varint(Tag.version) == Self.version,
              let digest = try fields.data(Tag.filtersDigest),
              digest.count == Self.digestLength,
              let until = try fields.varint(Tag.until),
              let seconds = Int(exactly: until) else {
            throw .invalidCursor
        }
        let seen = try fields.data(Tag.seen) ?? Data()
        guard seen.count.isMultiple(of: Self.prefixLength), seen.count / Self.prefixLength <= Self.capacity else {
            throw .invalidCursor
        }
        let prefixes = stride(from: 0, to: seen.count, by: Self.prefixLength).map { start in
            Data(seen[seen.startIndex + start ..< seen.startIndex + start + Self.prefixLength])
        }
        self.init(text: text, filtersDigest: digest, until: seconds, seen: Set(prefixes))
    }

    /// A cursor at `until`, past the events of that second whose IDs start with `seen`, for filters of `digest`.
    init(filtersDigest digest: Data, until: Int, seen: Set<Data>) {
        var writer = TLVFieldWriter()
        writer.append(Tag.version, varints: Self.version)
        writer.append(Tag.filtersDigest, digest)
        writer.append(Tag.until, varints: UInt64(max(0, until)))
        if !seen.isEmpty {
            writer.append(Tag.seen, Data(seen.sorted { $0.lexicographicallyPrecedes($1) }.joined()))
        }
        self.init(text: Base64URL.encode(writer.encoded()), filtersDigest: digest, until: until, seen: seen)
    }

    private init(text: String, filtersDigest: Data, until: Int, seen: Set<Data>) {
        self.text = text
        self.filtersDigest = filtersDigest
        self.until = until
        self.seen = seen
    }

    /// The first bytes of `event`'s ID, as a cursor keeps them.
    static func prefix(of event: Event) -> Data {
        Data(event.id.rawRepresentation.prefix(prefixLength))
    }

    /// The digest of `filters` a cursor holds: of the events they select, by IDs, authors, kinds, tags and search, in
    /// any order. Their window and `limit` aren't in it: the cursor's second bounds the window, and a fetch sets the
    /// limit, so a reader that moves its filters' `until` on each launch keeps its place.
    static func digest(of filters: [Filter]) -> Data {
        let encoded = filters.map { filter in
            var selection = filter
            selection.since = nil
            selection.until = nil
            selection.limit = nil
            return JSONValue.encodedCanonically(selection.json)
        }
        var hash = SHA256()
        for filter in encoded.sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            hash.update(data: filter)
            hash.update(data: Data([0x0A]))
        }
        return Data(hash.finalize().prefix(digestLength))
    }
}
