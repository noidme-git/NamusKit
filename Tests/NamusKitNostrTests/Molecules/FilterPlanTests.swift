import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// A plan of filters for a relay: each filter split to the values the relay takes in one, the filters grouped into
/// the requests it takes, and each `limit` kept to the relay's, so together the requests match exactly what the
/// filters match.
struct FilterPlanTests {
    /// `count` distinct tag values, such as cells or topics.
    static func values(_ count: Int, prefix: String = "v") -> Set<String> {
        Set((0..<count).map { "\(prefix)\($0)" })
    }

    /// How many values a filter holds across its lists.
    static func valueCount(_ filter: Filter) -> Int {
        (filter.ids?.count ?? 0) + (filter.authors?.count ?? 0) + (filter.kinds?.count ?? 0)
            + filter.tags.values.reduce(0) { $0 + $1.count }
    }

    @Test func aFilterWithinTheLimitsIsOneRequestAsItIs() {
        let filter = Filter(kinds: [.textNote], tags: ["t": ["swift"]], since: fixedNow)

        #expect(FilterPlan([filter]).requests == [[filter]])
    }

    @Test func noFiltersIsNoRequest() {
        #expect(FilterPlan([]).requests.isEmpty)
    }

    @Test func aLongListSplitsIntoFiltersWithinTheLimitAndLosesNothing() {
        let cells = Self.values(64, prefix: "tdr")
        let filter = Filter(kinds: [.classifiedListing], tags: ["g": cells], since: fixedNow, limit: 20)

        let pieces = FilterPlan([filter]).requests.flatMap { $0 }

        #expect(pieces.count == 2)
        #expect(pieces.allSatisfy { Self.valueCount($0) <= RelayLimits.conservative.maxValuesPerFilter })
        #expect(pieces.allSatisfy { $0.kinds == [.classifiedListing] && $0.since == fixedNow && $0.limit == 20 })
        #expect(pieces.reduce(into: Set<String>()) { $0.formUnion($1.tags["g"] ?? []) } == cells)
        let cellCount: Int = pieces.reduce(0) { total, piece in total + (piece.tags["g"]?.count ?? 0) }
        #expect(cellCount == 64)
    }

    @Test func thePublishedValuesPerFilterWinOverTheConservativeOnes() throws {
        var limits = RelayLimits.conservative
        limits.maxValuesPerFilter = 64
        let authors = Set((0..<300).map { PrivateKey(testSeed: "author \($0)").publicKey })

        let pieces = FilterPlan([Filter(authors: authors, kinds: [.textNote, .reaction])], limits: limits)
            .requests.flatMap { $0 }

        #expect(pieces.allSatisfy { Self.valueCount($0) <= 64 })
        #expect(pieces.allSatisfy { $0.kinds == [.textNote, .reaction] })
        #expect(pieces.count == 5)
        #expect(pieces.reduce(into: Set<PublicKey>()) { $0.formUnion($1.authors ?? []) } == authors)
    }

    @Test func listsThatFillTheRoomTogetherSplitInTurn() throws {
        var limits = RelayLimits.conservative
        limits.maxValuesPerFilter = 2
        let filter = Filter(kinds: [1, 2, 3], tags: ["t": ["a", "b", "c"]])

        let pieces = FilterPlan([filter], limits: limits).requests.flatMap { $0 }

        #expect(pieces.allSatisfy { Self.valueCount($0) <= 2 })
        #expect(pieces.count == 9)
        let pairs = Set(pieces.flatMap { piece in
            (piece.kinds ?? []).flatMap { kind in (piece.tags["t"] ?? []).map { "\(kind.rawValue)\($0)" } }
        })
        #expect(pairs == ["1a", "1b", "1c", "2a", "2b", "2c", "3a", "3b", "3c"])
    }

    @Test func aFilterThatCantBeSplitSmallerGoesWhole() {
        var limits = RelayLimits.conservative
        limits.maxValuesPerFilter = 1
        let filter = Filter(authors: [alice.publicKey], kinds: [.textNote])

        #expect(FilterPlan([filter], limits: limits).requests == [[filter]])
    }

    @Test func filtersBeyondOneRequestGoInSeveral() {
        let filters = (0..<25).map { Filter(kinds: [Event.Kind(rawValue: $0)]) }

        let requests = FilterPlan(filters).requests

        #expect(requests.map(\.count) == [10, 10, 5])
        #expect(requests.flatMap { $0 } == filters)
    }

    @Test func thePublishedFiltersPerRequestWin() {
        var limits = RelayLimits.conservative
        limits.maxFiltersPerRequest = 2
        let filters = (0..<5).map { Filter(kinds: [Event.Kind(rawValue: $0)]) }

        #expect(FilterPlan(filters, limits: limits).requests.map(\.count) == [2, 2, 1])
    }

    @Test func aLimitAboveTheRelaysIsKeptToIt() {
        var limits = RelayLimits.conservative
        limits.maxLimit = 300
        let plan = FilterPlan([Filter(kinds: [.textNote], limit: 1_000), Filter(kinds: [.reaction], limit: 40)],
                              limits: limits)

        #expect(plan.requests.flatMap { $0 }.map(\.limit) == [300, 40])
        #expect(FilterPlan([Filter(limit: 1_000)]).requests.first?.first?.limit == 500)
    }

    @Test func togetherTheRequestsMatchExactlyWhatTheFiltersMatch() throws {
        var random = SeededRandomNumberGenerator(seed: 1_313)
        let keys = (0..<6).map { PrivateKey(testSeed: "plan \($0)") }
        let kinds: [Event.Kind] = [.textNote, .reaction, .classifiedListing, .label]
        let words = Self.values(12).sorted()
        let events = try (0..<120).map { index in
            try makeEvent(
                "event \(index)",
                by: keys[Int.random(in: 0..<keys.count, using: &random)],
                kind: kinds[Int.random(in: 0..<kinds.count, using: &random)],
                tags: [Event.Tag("t", [words[Int.random(in: 0..<words.count, using: &random)]])],
                at: fixedNow.addingTimeInterval(Double(Int.random(in: 0..<40, using: &random)))
            )
        }
        for _ in 0..<200 {
            var limits = RelayLimits.conservative
            limits.maxValuesPerFilter = Int.random(in: 1...6, using: &random)
            limits.maxFiltersPerRequest = Int.random(in: 1...4, using: &random)
            let filters = (0..<Int.random(in: 1...4, using: &random)).map { _ in
                Self.randomFilter(keys: keys, kinds: kinds, words: words, using: &random)
            }

            let pieces = FilterPlan(filters, limits: limits).requests.flatMap { $0 }

            for event in events {
                #expect(pieces.contains { $0.matches(event) } == filters.contains { $0.matches(event) })
            }
        }
    }

    /// A filter over some of `keys`, `kinds` and `words`, and maybe a time window.
    static func randomFilter(
        keys: [PrivateKey],
        kinds: [Event.Kind],
        words: [String],
        using random: inout SeededRandomNumberGenerator
    ) -> Filter {
        var filter = Filter()
        if Bool.random(using: &random) {
            filter.authors = Set(keys.filter { _ in Bool.random(using: &random) }.map(\.publicKey))
        }
        if Bool.random(using: &random) {
            filter.kinds = Set(kinds.filter { _ in Bool.random(using: &random) })
        }
        if Bool.random(using: &random) {
            filter.tags["t"] = Set(words.filter { _ in Bool.random(using: &random) })
        }
        if Bool.random(using: &random) {
            filter.since = fixedNow.addingTimeInterval(Double(Int.random(in: 0..<20, using: &random)))
        }
        if Bool.random(using: &random) {
            filter.until = fixedNow.addingTimeInterval(Double(Int.random(in: 20..<40, using: &random)))
        }
        return filter
    }
}
