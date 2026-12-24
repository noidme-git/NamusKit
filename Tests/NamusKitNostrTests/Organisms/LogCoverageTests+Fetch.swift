import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a pool logs as it fetches pages of stored events: counts of events and relays, a refused cursor, the relays
/// it leaves out of a page, a cancelled fetch, and a second whose rest it skips; never a URL, an ID or an event's
/// content.
extension LogCoverageTests {
    /// Opens `harness`'s two relays, each answering from its store as it says, and fetches every page of `filters`.
    func fetchEveryPage(
        of filters: [Filter],
        pageSize: Int,
        from harness: LoggedPool,
        answering: [(InMemoryRelay, FetchTests.Answering)]
    ) async throws -> [FetchPage] {
        let sockets = try await harness.open()
        return try await withThrowingTaskGroup(of: Void.self) { group in
            for (socket, (store, answer)) in zip(sockets, answering) {
                group.addTask { await FetchTests.serve(socket, from: store, answer) }
            }
            defer { group.cancelAll() }
            return try await FetchTests.pages(of: filters, from: harness.pool, pageSize: pageSize)
        }
    }

    @Test func aPoolLogsItsFetchesByCountOnly() async throws {
        let notes = try (1...2).map { try FetchTests.note("alice's note \($0)", secondsAgo: $0) }
        let store = await FetchTests.relay(holding: notes)
        let harness = LoggedPool(log: log)
        let othersCursor = try await store.fetch([Filter(kinds: [.textNote])], pageSize: 1).next
        await #expect(throws: NostrError.noRelayAnswered) { try await harness.pool.fetch([Filter()]) }

        let pages = try await fetchEveryPage(
            of: [Filter(authors: [alice.publicKey])],
            pageSize: 1,
            from: harness,
            answering: [(store, .asStored), (store, .asStored)]
        )
        await #expect(throws: NostrError.invalidCursor) {
            try await harness.pool.fetch([Filter(kinds: [.reaction])], after: othersCursor)
        }

        #expect(pages.flatMap(\.events) == notes)
        let category = "nostr.pool"
        expectEntry(.warning, category, "Didn't fetch: none of the relays to read is connected")
        expectEntry(.info, category, "Fetched 1 event(s) from 2 relay(s), with a cursor for more")
        expectEntry(.info, category, "Fetched 0 event(s) from 2 relay(s), to the end")
        expectEntry(.warning, category, "Refused a fetch's cursor: no fetch of these events gave it")
        expectNothingPersonal(revealing: notes)
    }

    @Test func aPoolLogsTheRelaysThatCloseAFetchsRequest() async throws {
        let notes = try (1...2).map { try FetchTests.note("alice's note \($0)", secondsAgo: $0) }
        let store = await FetchTests.relay(holding: notes)

        let pages = try await fetchEveryPage(
            of: [Filter()],
            pageSize: 5,
            from: LoggedPool(log: log),
            answering: [(store, .asStored), (store, .closing)]
        )
        await #expect(throws: NostrError.noRelayAnswered) {
            try await fetchEveryPage(
                of: [Filter()],
                pageSize: 5,
                from: LoggedPool(log: log),
                answering: [(store, .closing), (store, .closing)]
            )
        }

        #expect(pages.flatMap(\.events) == notes)
        let category = "nostr.pool"
        let leftOut = "out of a fetch's page: it closed a request or went away"
        expectEntry(.warning, category, "Left \(token(otherRelayURL)) \(leftOut)")
        expectEntry(.warning, category, "Didn't fetch: each of the 2 relay(s) closed the request or went away")
        expectNothingPersonal(revealing: notes)
    }

    @Test func aPoolLogsACancelledFetchAsStoppedNotAsClosed() async throws {
        let notes = try (1...2).map { try FetchTests.note("alice's note \($0)", secondsAgo: $0) }
        let harness = LoggedPool(log: log)
        let sockets = try await harness.open()

        let result = try await FetchTests.cancelledFetch(on: harness.pool, sockets: sockets, answeringWith: notes)

        #expect(throws: NostrError.cancelled) { try result.get() }
        expectEntry(.debug, "nostr.pool", "Stopped a fetch: its task was cancelled")
        #expect(entries(saying: "out of a fetch's page").isEmpty)
        #expect(entries(saying: "closed the request").isEmpty)
        expectNothingPersonal(revealing: notes)
    }

    @Test func aPoolLogsTheRestOfASecondItSkips() async throws {
        let crowded = try (0..<381).map { try FetchTests.note("alice's note \($0)", secondsAgo: 1) }
        let store = await FetchTests.relay(holding: crowded)

        let pages = try await fetchEveryPage(
            of: [Filter()],
            pageSize: 380,
            from: LoggedPool(log: log),
            answering: [(store, .asStored), (store, .asStored)]
        )

        #expect(pages.map(\.events.count) == [380, 0])
        expectEntry(.warning, "nostr.pool", "A second's events fill a whole request: skipped the rest of that second")
        expectNothingPersonal(revealing: crowded)
    }
}
