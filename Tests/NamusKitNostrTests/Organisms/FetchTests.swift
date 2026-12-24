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

    /// A field of a cursor's TLV records, as a test writes it.
    enum Field {
        case varint(UInt64)
        case bytes(Data)
    }

    /// Base64url of TLV records holding `fields`, in order, as a cursor's text holds its records.
    static func text(_ fields: [(tag: UInt64, value: Field)]) -> String {
        var writer = TLVFieldWriter()
        for field in fields {
            switch field.value {
            case .varint(let integer): writer.append(field.tag, varints: integer)
            case .bytes(let data): writer.append(field.tag, data)
            }
        }
        return Base64URL.encode(writer.encoded())
    }

    /// Cursor texts no fetch gives: too long, not base64url, or records that aren't a cursor's.
    static let foreignTexts: [String] = {
        let digest = Field.bytes(Data(repeating: 7, count: 8))
        let version = (tag: UInt64(0), value: Field.varint(1))
        return [
            "",
            "not a cursor!",
            String(repeating: "A", count: 4_097),
            Base64URL.encode(Data([0xFF, 0xFF, 0xFF])),
            text([(0, .varint(2)), (1, digest), (2, .varint(1_700_000_000))]),
            text([(1, digest), (2, .varint(1_700_000_000))]),
            text([version, (1, digest)]),
            text([version, (1, .bytes(Data([1, 2, 3]))), (2, .varint(9))]),
            text([version, (1, digest), (2, .varint(UInt64.max))]),
            text([version, (1, digest), (2, .varint(9)), (2, .varint(9))]),
            text([version, (1, digest), (2, .varint(9)), (3, .bytes(Data([1, 2])))]),
            text([version, (1, digest), (2, .varint(9)), (3, .bytes(Data(repeating: 1, count: 381 * 8)))])
        ]
    }()

    @Test(arguments: foreignTexts)
    func textNoFetchGaveIsRefused(_ text: String) {
        #expect(throws: NostrError.invalidCursor) { try FetchCursor(text) }
    }

    @Test func anyTextIsReadOrRefusedNeverACrash() async throws {
        let relay = await Self.relay(holding: try (1...3).map { try Self.note("note \($0)", secondsAgo: 1) })
        let cursor = try #require(try await relay.fetch([Filter()], pageSize: 1).next)
        let valid = try Base64URL.decode(cursor.text)
        var random = SeededRandomNumberGenerator(seed: 4_096)
        for round in 0..<2_000 {
            var bytes = valid
            if round.isMultiple(of: 2) {
                bytes = Data((0..<Int.random(in: 0..<48, using: &random)).map { _ in
                    UInt8.random(in: 0...255, using: &random)
                })
            } else {
                bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
            }
            do throws(NostrError) {
                _ = try FetchCursor(Base64URL.encode(bytes))
            } catch {
                #expect(error == .invalidCursor)
            }
        }
    }
}
