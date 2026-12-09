import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSync

/// Every operation of the outbox that sends, saves, changes an item's state, makes a decision or fails writes to the
/// log it's given: at the level docs/KITS.md sets, under "sync", with item IDs and destinations redacted and never a
/// payload.
///
/// Each test sends items whose IDs, destinations and payloads name "alice", and checks that no message shows them.
/// The tests drive the outbox, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = TestClock()

    /// The log the outbox is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The item every test sends, unless it says otherwise.
    static let message = item("message-alice", to: "alice")

    /// The token of the item's ID, and of its destination.
    var id: String { redactor.redact("message-alice") }
    var alice: String { redactor.redact("alice") }

    func makeOutbox(
        _ transports: [any Outbox.Transport],
        store: any FileStore = InMemoryFileStore(),
        policy: Outbox.Policy = .exact
    ) -> Outbox {
        NamusKitSyncTests.makeOutbox(transports, store: store, policy: policy, clock: clock, log: log)
    }

    // MARK: Running and items

    @Test func anOutboxLogsWhatItIsAskedToDoAndWhatComesOfIt() async throws {
        let outbox = makeOutbox([FakeTransport()])
        let reading = Task { for await _ in await outbox.updates() {} }
        await waitUntil { sink.entries.contains { $0.message.hasPrefix("A reader follows") } }
        try await outbox.start()
        try await outbox.start()
        await outbox.add(Self.message)
        await outbox.add(Self.message)
        await outbox.settle()
        await outbox.acknowledge("message-alice", from: "alice", as: .delivered)
        await outbox.acknowledge("message-alice", from: "alice", as: .delivered)
        await outbox.add(Self.message)
        reading.cancel()
        await waitUntil { sink.entries.contains { $0.message.hasPrefix("A reader stopped") } }
        await outbox.stop()
        var registry = Registry()
        outbox.register(into: &registry)

        expectEntry(.debug, "A reader follows the updates: 1 in all")
        expectEntry(.info, "Started, holding 0 items")
        expectEntry(.debug, "Asked to start while running: nothing to do")
        expectEntry(.info, "Added \(id) for \(alice), normal priority")
        expectEntry(.debug, "Already holds \(id) for \(alice): left as it is")
        expectEntry(.debug, "Sending \(id) for \(alice) by FakeTransport")
        expectEntry(.info, "FakeTransport accepted \(id) for \(alice)")
        expectEntry(.info, "\(id) for \(alice) is delivered")
        expectEntry(.debug, "A delivered receipt for \(id) from \(alice) changes nothing: it's delivered already")
        expectEntry(.debug, "\(id) for \(alice) is delivered already: not sending it")
        expectEntry(.debug, "A reader stopped following the updates: 0 left")
        expectEntry(.info, "Stopped, holding 0 items")
        expectEntry(.debug, "Added the step that removes every item to the registry")
        expectNothingPersonal()
    }

    @Test func cancellingRetryingAndResendingAreLogged() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(Self.message)
        await outbox.add(item("other-alice", to: "alice"))
        await outbox.settle()
        await outbox.retry(for: "alice")
        await outbox.settle()
        await outbox.retry()
        await outbox.settle()
        await outbox.resend(to: "alice")
        await outbox.cancel("message-alice", to: "alice")
        await outbox.cancel("message-alice", to: "alice")
        await outbox.cancelAll(to: "alice")

        expectEntry(.debug, "No transport can carry \(id) for \(alice) now")
        expectEntry(.debug, "Trying \(id) for \(alice) again in 1.0 seconds")
        expectEntry(.info, "Trying 2 waiting items for \(alice) at once")
        expectEntry(.info, "Trying 2 waiting items at once")
        expectEntry(.info, "Sending again what's undelivered for \(alice)")
        expectEntry(.info, "Cancelled \(id) for \(alice)")
        expectEntry(.debug, "Doesn't hold \(id) for \(alice): nothing to cancel")
        expectEntry(.info, "Cancelled 1 items for \(alice)")
        expectNothingPersonal()
    }

    // MARK: Transports

    @Test func refusalsRateLimitsAndUnavailableTransportsAreLogged() async throws {
        let server = FakeTransport(outcomes: [.refused, .rateLimited(retryAfter: .seconds(3)), .unavailable])
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(Self.message)
        await outbox.settle()
        clock.advance(by: .seconds(1))
        await outbox.settle()
        clock.advance(by: .seconds(3))
        await outbox.settle()

        expectEntry(.warning, "FakeTransport refused \(id) for \(alice)")
        expectEntry(.debug, "Trying \(id) for \(alice) again in 1.0 seconds, after 1 refusal(s)")
        expectEntry(.warning, "FakeTransport is rate limited for 3.0 seconds")
        expectEntry(.debug, "FakeTransport couldn't send \(id) now")
        expectNothingPersonal()
    }

    @Test func aTransportThatDoesntAnswerInTimeIsAWarning() async throws {
        let stuck = FakeTransport()
        stuck.hold(answersCancellation: true)
        var policy = Outbox.Policy.exact
        policy.sendTimeout = .seconds(10)
        let outbox = makeOutbox([stuck, FakeTransport()], policy: policy)
        try await outbox.start()
        await outbox.add(Self.message)
        await waitUntil { stuck.heldCount == 1 }
        clock.advance(by: .seconds(10))
        await waitUntil { sink.entries.contains { $0.message.contains("accepted") } }

        expectEntry(.warning, "FakeTransport didn't answer within 10.0 seconds")
        expectNothingPersonal()
    }

    @Test func aFallbackAndARedeliveryAreNoticed() async throws {
        var policy = Outbox.Policy.exact
        policy.redeliveryDelay = .seconds(3 * 86_400)
        let link = FakeTransport(keepsAcceptedItems: false)
        let outbox = makeOutbox([link, FakeTransport()], policy: policy)
        try await outbox.start()
        await outbox.add(Self.message)
        await outbox.settle()
        clock.advance(by: .seconds(30))
        await outbox.settle()
        clock.advance(by: .seconds(3 * 86_400))
        await outbox.settle()

        expectEntry(.notice, "No receipt for \(id) for \(alice) from the link that took it: falling back")
        expectEntry(.notice, "No receipt for \(id) for \(alice) for long: sending it once more")
        expectNothingPersonal()
    }

    // MARK: Failures

    @Test func anItemTheOutboxGivesUpOnIsAnError() async throws {
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        policy.maximumItemsPerDestination = 1
        policy.lifetime = .seconds(60)
        let refusing = makeOutbox([FakeTransport(otherwise: .refused)], policy: policy)
        try await refusing.start()
        await refusing.add(Self.message)
        await refusing.settle()

        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        let crowded = makeOutbox([unreachable], policy: policy)
        try await crowded.start()
        await crowded.add(item("other-alice", to: "alice"))
        await crowded.add(Self.message)
        await crowded.settle()
        clock.advance(by: .seconds(60))
        await crowded.settle()

        expectEntry(.error, "\(id) for \(alice) failed: failed (refused)")
        expectEntry(.warning, "2 items wait for \(alice), over the 1 allowed: pushing out 1")
        expectEntry(.error, "\(redactor.redact("other-alice")) for \(alice) failed: failed (evicted)")
        expectEntry(.error, "\(id) for \(alice) failed: failed (expired)")
        expectNothingPersonal()
    }

    // MARK: Saving

    @Test func aStoreThatCantBeReadOrWrittenIsLogged() async throws {
        let store = LockableFileStore()
        let outbox = makeOutbox([FakeTransport()], store: store)
        await #expect(throws: CoreError.deviceLocked) { try await outbox.start() }
        await outbox.add(Self.message)
        await outbox.cancel("message-alice", to: "alice")
        store.unlock()
        try await outbox.start()
        store.lock()
        await outbox.add(Self.message)
        await #expect(throws: CoreError.deviceLocked) { try await outbox.removeAll() }
        store.unlock()
        try await outbox.removeAll()

        expectEntry(.error, "Couldn't start: the saved items can't be read: CoreError.deviceLocked")
        expectEntry(.warning, "Couldn't read the saved \(id) for \(alice) yet: CoreError.deviceLocked")
        expectEntry(.error, "Couldn't remove the saved \(id) for \(alice): CoreError.deviceLocked")
        expectEntry(.info, "Loaded 0 saved items")
        expectEntry(.error, "Couldn't save \(id) for \(alice): CoreError.deviceLocked")
        expectEntry(.error, "Couldn't remove the saved items: CoreError.deviceLocked")
        expectEntry(.notice, "Removed every item")
        expectNothingPersonal()
    }

    @Test func savedItemsTheOutboxCantTakeInAreLogged() async throws {
        let store = InMemoryFileStore()
        try store.save(Data([0x01, 0x05]), to: "\(outboxDirectory)/damaged")
        try store.save(Data([0x02, 0xAA, 0xBB]), to: "\(outboxDirectory)/newer")
        let earlier = makeOutbox([FakeTransport()], store: store)
        await earlier.add(Self.message)
        await earlier.add(item("other-alice", to: "alice"))
        let relaunched = makeOutbox([FakeTransport()], store: store)
        await relaunched.add(Self.message)
        try await relaunched.start()

        expectEntry(.debug, "\(id) for \(alice) goes on from where an earlier run left it, queued")
        expectEntry(.warning, "Removed a saved item that can't be read:")
        expectEntry(.notice, "Kept a saved item of version 2, newer than this outbox reads")
        expectEntry(.info, "Loaded 1 saved items")
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitSync")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /sync(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// Expects an entry at `level` under "sync" whose message holds `fragment`.
    func expectEntry(_ level: LogLevel, _ fragment: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == "sync" && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under "sync", and no message to show an ID, a destination
    /// or a payload.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "sync", "\(entry.category)", sourceLocation: sourceLocation)
            #expect(entry.message.contains("alice") == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Outbox": "sync"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "DeliveryState": "A value: an item's state, which the outbox logs by its name as it changes.",
        "DuplicateFilter": "A value: the code that receives items logs the copies it drops."
    ]
}
