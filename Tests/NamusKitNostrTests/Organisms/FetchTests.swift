import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// Paged fetches of stored events through the ``RelayService`` seam: pages come newest first, each event once
/// whatever page edges fall inside one second, and each page's cursor reads on from where it stopped, as text kept
/// across a relaunch. A cursor no fetch with the same filters gave is refused, never a crash.
@Suite(.timeLimit(.minutes(1)))
struct FetchTests {
    /// A note by `key`, dated `seconds` before ``fixedNow``.
    static func note(_ content: String, secondsAgo seconds: Int, by key: PrivateKey = alice) throws -> Event {
        try makeEvent(content, by: key, at: fixedNow.addingTimeInterval(-Double(seconds)))
    }

    /// A relay in memory that holds `events`, capping a filter's stored events at `maximumLimit`.
    static func relay(holding events: [Event], maximumLimit: Int = 500) async -> InMemoryRelay {
        let relay = InMemoryRelay(url: relayURL, now: { fixedNow }, maximumLimit: maximumLimit)
        for event in events {
            _ = await relay.publish(event, plan: PublishPlan())
        }
        return relay
    }

    /// Every page of a fetch of `filters` through the seam, from the newest to the one with no cursor.
    static func pages(
        of filters: [Filter],
        from service: any RelayService,
        pageSize: Int
    ) async throws -> [FetchPage] {
        var pages: [FetchPage] = []
        var cursor: FetchCursor?
        repeat {
            let page = try await service.fetch(filters, on: nil, pageSize: pageSize, after: cursor)
            pages.append(page)
            cursor = page.next
        } while cursor != nil && pages.count < 1_000
        return pages
    }

    /// `events` in the order relays send stored events (NIP-01): newest first, and of one second the lower ID first.
    static func inStoredOrder(_ events: [Event]) -> [Event] {
        events.sorted { lhs, rhs in
            lhs.createdAt != rhs.createdAt
                ? lhs.createdAt > rhs.createdAt
                : lhs.id.hexEncodedString() < rhs.id.hexEncodedString()
        }
    }

    // MARK: Paging on a relay in memory

    @Test func pagesComeNewestFirstUntilOneHasNoCursor() async throws {
        let notes = try (1...7).map { try Self.note("note \($0)", secondsAgo: $0) }
        let relay = await Self.relay(holding: notes.reversed())

        let pages = try await Self.pages(of: [Filter(kinds: [.textNote])], from: relay, pageSize: 3)

        #expect(pages.map { $0.events.map(\.content) } == [
            ["note 1", "note 2", "note 3"], ["note 4", "note 5", "note 6"], ["note 7"]
        ])
        #expect(pages.map { $0.next == nil } == [false, false, true])
    }

    @Test func eventsSharingASecondAcrossAPageEdgeEachComeOnce() async throws {
        let newest = try Self.note("newest", secondsAgo: 1)
        let shared = try (1...3).map { try Self.note("shared \($0)", secondsAgo: 2) }
        let oldest = try Self.note("oldest", secondsAgo: 3)
        let relay = await Self.relay(holding: [oldest] + shared + [newest])

        let pages = try await Self.pages(of: [Filter(kinds: [.textNote])], from: relay, pageSize: 2)

        #expect(pages.map(\.events.count) == [2, 2, 1])
        #expect(pages.flatMap(\.events) == [newest] + Self.inStoredOrder(shared) + [oldest])
    }

    @Test func aPageTheRelaysCapCutsShortReadsOnFromItsLastSecond() async throws {
        let older = try (1...2).map { try Self.note("older \($0)", secondsAgo: 3) }
        let middle = try (1...3).map { try Self.note("middle \($0)", secondsAgo: 2) }
        let newest = try Self.note("newest", secondsAgo: 1)
        let relay = await Self.relay(holding: older + middle + [newest], maximumLimit: 3)

        let pages = try await Self.pages(of: [Filter(kinds: [.textNote])], from: relay, pageSize: 5)

        #expect(pages.allSatisfy { $0.events.count <= 3 })
        #expect(pages.flatMap(\.events) == [newest] + Self.inStoredOrder(middle) + Self.inStoredOrder(older))
    }

    @Test func theFiltersOwnSinceAndUntilBoundTheFetch() async throws {
        let notes = try (1...6).map { try Self.note("note \($0)", secondsAgo: $0) }
        let relay = await Self.relay(holding: notes)
        let filter = Filter(
            kinds: [.textNote],
            since: fixedNow.addingTimeInterval(-5),
            until: fixedNow.addingTimeInterval(-2),
            limit: 1
        )

        let pages = try await Self.pages(of: [filter], from: relay, pageSize: 2)

        #expect(pages.flatMap(\.events).map(\.content) == ["note 2", "note 3", "note 4", "note 5"])
    }

    @Test func eachFilterGivesItsEventsOnceThoughTheyOverlap() async throws {
        let notes = try (1...5).map { try Self.note("note \($0)", secondsAgo: $0) }
        let reaction = try makeEvent("+", kind: .reaction, at: fixedNow.addingTimeInterval(-3))
        let relay = await Self.relay(holding: notes + [reaction])
        let filters = [Filter(kinds: [.textNote]), Filter(authors: [alice.publicKey])]

        let pages = try await Self.pages(of: filters, from: relay, pageSize: 2)

        #expect(pages.flatMap(\.events) == Self.inStoredOrder(notes + [reaction]))
    }

    @Test func aSecondFullerThanACursorRemembersIsSkippedPastItsRest() async throws {
        let crowded = try (0..<400).map { try Self.note("crowded \($0)", secondsAgo: 1) }
        let older = try Self.note("older", secondsAgo: 2)
        let relay = await Self.relay(holding: crowded + [older])
        let service: any RelayService = relay
        let filters = [Filter(kinds: [.textNote])]

        let first = try await service.fetch(filters, on: nil, pageSize: 380, after: nil)
        let cursor = try #require(first.next)
        let second = try await service.fetch(filters, on: nil, pageSize: 380, after: cursor)

        #expect(first.events == Array(Self.inStoredOrder(crowded).prefix(380)))
        #expect(cursor.text.utf8.count <= 4_096)
        #expect(second.events == [older])
        #expect(second.next == nil)
    }

    @Test func aRelayNobodyReachesAnswersNoFetch() async throws {
        let relay = await Self.relay(holding: [try Self.note("note", secondsAgo: 1)])
        let service: any RelayService = relay

        await #expect(throws: NostrError.noRelayAnswered) {
            try await service.fetch([Filter()], on: [otherRelayURL], pageSize: 10, after: nil)
        }
        await relay.setReachable(false)
        await #expect(throws: NostrError.noRelayAnswered) {
            try await service.fetch([Filter()], on: nil, pageSize: 10, after: nil)
        }
    }

    // MARK: The cursor

    @Test func aCursorReadFromItsTextReadsOnAsTheCursorItself() async throws {
        let notes = try (1...5).map { try Self.note("note \($0)", secondsAgo: $0 / 2) }
        let relay = await Self.relay(holding: notes)
        let filters = [Filter(kinds: [.textNote])]
        let first = try await relay.fetch(filters, pageSize: 2)
        let cursor = try #require(first.next)

        let readBack = try FetchCursor(cursor.text)
        let afterReadBack = try await relay.fetch(filters, pageSize: 2, after: readBack)
        let afterCursor = try await relay.fetch(filters, pageSize: 2, after: cursor)

        #expect(readBack == cursor)
        #expect(afterReadBack == afterCursor)
    }

    @Test func aCursorOutlivesAFiltersMovedWindowAndLimit() async throws {
        let notes = try (1...4).map { try Self.note("note \($0)", secondsAgo: $0) }
        let relay = await Self.relay(holding: notes)
        let first = try await relay.fetch([Filter(kinds: [.textNote], until: fixedNow)], pageSize: 2)
        let moved = Filter(kinds: [.textNote], until: fixedNow.addingTimeInterval(60), limit: 7)

        let next = try await relay.fetch([moved], pageSize: 2, after: first.next)

        #expect(next.events.map(\.content) == ["note 3", "note 4"])
    }

    @Test func aCursorFromAFetchOfOtherEventsIsRefused() async throws {
        let notes = try (1...4).map { try Self.note("note \($0)", secondsAgo: $0) }
        let relay = await Self.relay(holding: notes)
        let first = try await relay.fetch([Filter(kinds: [.textNote])], pageSize: 2)

        await #expect(throws: NostrError.invalidCursor) {
            try await relay.fetch([Filter(kinds: [.reaction])], pageSize: 2, after: first.next)
        }
        await #expect(throws: NostrError.invalidCursor) {
            try await relay.fetch([Filter(kinds: [.textNote]), Filter(kinds: [.reaction])], after: first.next)
        }
    }
}
