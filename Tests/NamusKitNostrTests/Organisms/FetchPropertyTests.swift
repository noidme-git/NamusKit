import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// Paged fetches over generated stores whose events crowd into a few seconds: whatever the page size, the relay's cap
/// on a limit and the filters, the pages hold every matching event once, newest first, and end, as long as a relay can
/// send a whole second in one request. They follow the order relays keep within a second too, unless the relay's cap
/// cut a page's limit.
@Suite(.timeLimit(.minutes(2)))
struct FetchPropertyTests {
    /// The authors, kinds and words generated events and filters draw on.
    static let keys = (0..<4).map { PrivateKey(testSeed: "fetch property \($0)") }
    static let kinds: [Event.Kind] = [.textNote, .reaction, .label]
    static let words = ["a", "b", "c", "d"]

    /// `count` events, each of a random author, kind and word, dated within the `seconds` seconds before ``fixedNow``.
    static func events(
        _ count: Int,
        within seconds: Int,
        using random: inout SeededRandomNumberGenerator
    ) throws -> [Event] {
        try (0..<count).map { index in
            try makeEvent(
                "event \(index)",
                by: keys[Int.random(in: 0..<keys.count, using: &random)],
                kind: kinds[Int.random(in: 0..<kinds.count, using: &random)],
                tags: [Event.Tag("t", [words[Int.random(in: 0..<words.count, using: &random)]])],
                at: fixedNow.addingTimeInterval(-Double(Int.random(in: 0..<seconds, using: &random)))
            )
        }
    }

    /// One to three filters over some of the authors, kinds and words, some with a window or a limit of their own.
    static func filters(within seconds: Int, using random: inout SeededRandomNumberGenerator) -> [Filter] {
        (0..<Int.random(in: 1...3, using: &random)).map { _ in
            var filter = Filter()
            if Int.random(in: 0..<3, using: &random) == 0 {
                filter.authors = Set(keys.filter { _ in Bool.random(using: &random) }.map(\.publicKey))
            }
            if Int.random(in: 0..<3, using: &random) == 0 {
                filter.kinds = Set(kinds.filter { _ in Bool.random(using: &random) })
            }
            if Int.random(in: 0..<3, using: &random) == 0 {
                filter.tags["t"] = Set(words.filter { _ in Bool.random(using: &random) })
            }
            if Int.random(in: 0..<4, using: &random) == 0 {
                filter.since = fixedNow.addingTimeInterval(-Double(Int.random(in: 0..<seconds, using: &random)))
            }
            if Int.random(in: 0..<4, using: &random) == 0 {
                filter.until = fixedNow.addingTimeInterval(-Double(Int.random(in: 0..<seconds, using: &random)))
            }
            if Int.random(in: 0..<4, using: &random) == 0 {
                filter.limit = Int.random(in: 0...3, using: &random)
            }
            return filter
        }
    }

    /// The most events that share one second.
    static func crowd(_ events: [Event]) -> Int {
        Dictionary(grouping: events, by: \.createdAt).values.map(\.count).max() ?? 0
    }

    /// The events `oracle` holds that match any of `filters`, in the order it keeps them.
    static func expected(_ filters: [Filter], in oracle: InMemoryRelay) async -> [Event] {
        await oracle.storedEvents.filter { event in filters.contains { $0.matches(event) } }
    }

    @Test func aRelayGivesEveryMatchingEventOnceWhateverThePageSizeAndCap() async throws {
        var random = SeededRandomNumberGenerator(seed: 2_026)
        for _ in 0..<150 {
            let seconds = Int.random(in: 1...4, using: &random)
            let events = try Self.events(Int.random(in: 0...36, using: &random), within: seconds, using: &random)
            let crowd = max(1, Self.crowd(events))
            let cap = crowd + Int.random(in: 0...4, using: &random)
            let relay = await FetchTests.relay(holding: events, maximumLimit: cap)
            let filters = Self.filters(within: seconds, using: &random)
            let pageSize = Int.random(in: 1...(crowd + 3), using: &random)

            let pages = try await FetchTests.pages(of: filters, from: relay, pageSize: pageSize)

            let expected = await Self.expected(filters, in: relay)
            let fetched = pages.flatMap(\.events)
            let context = "page size \(pageSize), cap \(cap), \(events.count) events in \(seconds) second(s)"
            #expect(fetched.count == expected.count, "\(context)")
            #expect(Set(fetched) == Set(expected), "\(context)")
            #expect(fetched.map(\.createdAt) == expected.map(\.createdAt), "newest first: \(context)")
            if cap >= pageSize + crowd {
                #expect(fetched == expected, "in the stored order, with no limit cut by the cap: \(context)")
            }
            #expect(pages.allSatisfy { $0.events.count <= pageSize }, "\(context)")
            #expect(pages.dropLast().allSatisfy { !$0.events.isEmpty }, "\(context)")
            #expect(pages.last?.next == nil, "\(context)")
        }
    }

    @Test func aPoolGivesEveryMatchingEventOnceFromRelaysThatEachHoldSome() async throws {
        var random = SeededRandomNumberGenerator(seed: 1_501)
        for _ in 0..<12 {
            let seconds = Int.random(in: 1...3, using: &random)
            let events = try Self.events(Int.random(in: 0...24, using: &random), within: seconds, using: &random)
            let first = events.filter { _ in Bool.random(using: &random) }
            let second = events.filter { _ in Bool.random(using: &random) }
            let oracle = await FetchTests.relay(holding: first + second)
            let filters = Self.filters(within: seconds, using: &random)
            let pageSize = Int.random(in: 1...6, using: &random)

            let pages = try await FetchTests.pages(
                of: filters,
                pageSize: pageSize,
                from: [
                    FetchTests.ScriptedRelay(url: relayURL, store: await FetchTests.relay(holding: first)),
                    FetchTests.ScriptedRelay(url: otherRelayURL, store: await FetchTests.relay(holding: second))
                ]
            )

            let expected = await Self.expected(filters, in: oracle)
            let context = "page size \(pageSize), \(first.count) and \(second.count) events in \(seconds) second(s)"
            #expect(pages.flatMap(\.events) == expected, "\(context)")
            #expect(pages.allSatisfy { $0.events.count <= pageSize }, "\(context)")
            #expect(pages.last?.next == nil, "\(context)")
        }
    }
}
