import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing

/// The order updates arrive in doesn't change which versions are current: the same versions, replays, deletions by
/// their authors and by others, versions dated too far ahead and expired ones, shuffled, give the same set.
struct LatestVersionsPropertyTests {
    /// The moment every update arrives at.
    static let now = Date(timeIntervalSince1970: 1_000)

    /// A later moment the set is advanced to, so versions expire while they're there.
    static let later = Date(timeIntervalSince1970: 1_030)

    @Test("Any order of the same updates gives the same versions, for things keyed by address or by their own ID")
    func eventLikeOrderDoesNotMatter() {
        let outcome = Self.check(seeds: 1...150) { random in
            Self.updates(using: &random) { id, author, date, expiry, random in
                let name = Bool.random(using: &random) ? ["profile", "list"].randomElement(using: &random) : nil
                return EventLike(id: id, author: author, name: name, date: date, expirationDate: expiry)
            }
        }
        #expect(outcome.kept > 0)
        #expect(outcome.deleted > 0)
    }

    @Test("Any order of the same updates gives the same versions, for posts keyed by their author and name")
    func postLikeOrderDoesNotMatter() {
        let outcome = Self.check(seeds: 1_001...1_150) { random in
            Self.updates(using: &random) { id, author, date, expiry, random in
                let name = ["bike", "lamp", "desk"].randomElement(using: &random) ?? "bike"
                let id = String(id, radix: 16)
                return PostLike(id: id, author: "author \(author)", name: name, date: date, expirationDate: expiry)
            }
        }
        #expect(outcome.kept > 0)
        #expect(outcome.deleted > 0)
    }

    /// Applies each seed's updates in their own order and in shuffled ones, and expects the same versions from each,
    /// at arrival and after time passes. Returns how many versions and deletions the first orders kept and made, to
    /// show the updates exercised both.
    static func check<Version: Versioned & Equatable>(
        seeds: ClosedRange<UInt64>,
        updates: (inout SeededRandomNumberGenerator) -> [LatestVersions<Version>.Update]
    ) -> (kept: Int, deleted: Int) {
        var kept = 0
        var deleted = 0
        for seed in seeds {
            var random = SeededRandomNumberGenerator(seed: seed)
            let updates = updates(&random)
            var reference = LatestVersions<Version>()
            let changes = updates.flatMap { reference.apply($0, at: now) }
            deleted += changes.filter { if case .removed(_, .deleted) = $0 { true } else { false } }.count
            kept += reference.versions.count
            let arrived = reference.versions
            _ = reference.advance(to: later)
            for _ in 0..<5 {
                var shuffled = LatestVersions<Version>()
                for update in updates.shuffled(using: &random) {
                    _ = shuffled.apply(update, at: now)
                }
                #expect(shuffled.versions == arrived, "seed \(seed)")
                _ = shuffled.advance(to: later)
                #expect(shuffled.versions == reference.versions, "seed \(seed), after time passed")
            }
        }
        return (kept, deleted)
    }

    /// Random versions of a few things by two authors, with replays, deletions by the authors and by others, and dates
    /// that tie, run too far ahead, or have expired. `make` makes a version from its ID, author, date and expiry.
    static func updates<Version: Versioned>(
        using random: inout SeededRandomNumberGenerator,
        make: (Int, Int, Date, Date?, inout SeededRandomNumberGenerator) -> Version
    ) -> [LatestVersions<Version>.Update] {
        var versions: [Version] = []
        for id in (1...12).shuffled(using: &random) {
            let author = Int.random(in: 1...2, using: &random)
            // A few dates, so some tie; now is 1,000 and the allowed skew 900 s, so 1,950 is too far ahead.
            let dates: [TimeInterval] = [100, 200, 200, 300, 1_950]
            let date = Date(timeIntervalSince1970: dates.randomElement(using: &random) ?? 100)
            // No expiry, one past before arrival, one between arrival and later, or one after later.
            let expiries: [TimeInterval?] = [nil, 990, 1_020, 2_000]
            let expiry = (expiries.randomElement(using: &random) ?? nil).map(Date.init(timeIntervalSince1970:))
            versions.append(make(id, author, date, expiry, &random))
        }
        var updates = versions.map { LatestVersions<Version>.Update.version($0) }
        for _ in 0..<4 {
            guard let target = versions.randomElement(using: &random),
                let anyone = versions.randomElement(using: &random) else { break }
            // Half by the target's author, half by whoever made another version, which may be the same author.
            let author = Bool.random(using: &random) ? target.versionAuthor : anyone.versionAuthor
            let dates: [TimeInterval] = [150, 200, 250, 1_950]
            let date = Date(timeIntervalSince1970: dates.randomElement(using: &random) ?? 150)
            let deletion = Bool.random(using: &random)
                ? LatestVersions<Version>.Deletion(ids: [target.versionID], by: author, at: date)
                : LatestVersions<Version>.Deletion(keys: [target.versionKey], by: author, at: date)
            updates.append(.deletion(deletion))
        }
        for _ in 0..<3 {
            if let replay = updates.randomElement(using: &random) {
                updates.append(replay)
            }
        }
        return updates
    }
}

/// An event-like thing: one that's replaced by its author's newer versions under an address, or, with no name, one
/// keyed by its own ID that never changes.
struct EventLike: Versioned, Hashable {
    /// An address, which names its author, or a version's own ID.
    enum Key: Hashable, Sendable {
        case address(author: Int, name: String)
        case id(Int)
    }

    var id: Int
    var author: Int
    var name: String?
    var date: Date
    var expirationDate: Date?

    var versionKey: Key { name.map { .address(author: author, name: $0) } ?? .id(id) }
    var versionID: Int { id }
    var versionAuthor: Int { author }
    var versionDate: Date { date }
    var versionExpirationDate: Date? { expirationDate }
}

/// A post-like thing: an author's post under a name of theirs, with a text ID, that may expire.
struct PostLike: Versioned, Hashable {
    /// The author and the name they gave the post.
    struct Key: Hashable, Sendable {
        var author: String
        var name: String
    }

    var id: String
    var author: String
    var name: String
    var date: Date
    var expirationDate: Date?

    var versionKey: Key { Key(author: author, name: name) }
    var versionID: String { id }
    var versionAuthor: String { author }
    var versionDate: Date { date }
    var versionExpirationDate: Date? { expirationDate }
}
