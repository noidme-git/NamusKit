import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitCallsUI

/// A call center with no system screen and no media, a history over it kept in memory, and the clock both run on.
@MainActor
struct HistoryHarness {
    static let path = "call-history.json"

    let clock: ManualClock
    let center: CallCenter
    /// Where the history's file is kept, read directly by the tests.
    let base: InMemoryFileStore
    /// The store the history uses, which fails as a test says.
    let files: FaultInjectingFileStore
    let history: CallHistoryModel

    init(limit: Int = 500, log: Log = .disabled) {
        let clock = ManualClock()
        self.clock = clock
        center = CallCenter(system: InAppCallSystem(), media: SilentMediaEngine(), clock: clock, now: { clock.date })
        let base = InMemoryFileStore()
        self.base = base
        files = FaultInjectingFileStore(base)
        history = CallHistoryModel(
            center: center,
            directory: TestDirectory(),
            files: files,
            limit: limit,
            calendar: utc,
            now: { clock.date },
            log: log
        )
    }

    /// Writes `records` as the history's file, as an earlier run would have.
    func seed(_ records: [CallRecord]) throws {
        try base.save(CallHistoryArchive.encode(records), to: Self.path)
    }

    /// The records in the history's file; nil when there's no file.
    func saved() throws -> [CallRecord]? {
        try base.load(Self.path).map { try CallHistoryArchive.decode($0) }
    }

    /// Waits until every save the history began has finished.
    func waitForSaves() async {
        await history.lastSave?.value
    }

    /// A call from this device that the other side answers, through for `seconds`, then hung up here.
    @discardableResult
    func talk(to handle: CallHandle = sam, for seconds: Int64) async throws -> Call {
        let call = try await center.startCall(to: handle)
        _ = await eventually { history.startDates[call.id] != nil }
        center.reportAnswered(call.id)
        center.reportConnected(call.id)
        clock.advance(by: .seconds(seconds))
        try center.end(call.id)
        return call
    }

    /// A call to this device that nobody answers: the caller gives up.
    @discardableResult
    func miss(from handle: CallHandle = ana) async throws -> Call {
        let call = try await center.reportIncomingCall(IncomingCall(id: UUID(), handle: handle))
        center.reportEnded(call.id, reason: .remoteHungUp)
        return call
    }
}

@MainActor
@Suite("The calls list", .timeLimit(.minutes(1)))
struct CallHistoryModelTests {
    @Test("With no file, the history starts empty and ready, and writes nothing")
    func startsEmpty() async throws {
        let app = HistoryHarness()
        #expect(app.history.phase == .idle)
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.isEmpty)
        await app.waitForSaves()
        #expect(try app.saved() == nil)
    }

    @Test("A call that ends is recorded, dated when it began, with its length, and saved")
    func recordsACall() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.clock.advance(by: .seconds(5))
        let call = try await app.talk(for: 60)
        #expect(await eventually { app.history.entries.count == 1 })
        let entry = try #require(app.history.entries.first)
        #expect(entry.id == call.id.uuidString)
        #expect(entry.name == "Zebra Sam")
        #expect(entry.direction == .outgoing)
        #expect(entry.outcome == .answered)
        #expect(entry.date == at(5))
        #expect(entry.duration == .seconds(60))
        #expect(entry.callCount == 1)
        let records = app.history.records(in: entry.id)
        #expect(records.map(\.id) == [call.id])
        #expect(records.first?.endReason == .hungUp)
        #expect(records.first?.endedDate == at(65))
        await app.waitForSaves()
        #expect(try app.saved() == records)
    }

    @Test("Missed calls in a row with one person fold into one entry, which keeps its identifier")
    func foldsMissedCalls() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let first = try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        app.clock.advance(by: .seconds(30))
        let second = try await app.miss()
        #expect(await eventually { app.history.entries.first?.callCount == 2 })
        let entry = try #require(app.history.entries.first)
        #expect(app.history.entries.count == 1)
        #expect(entry.id == first.id.uuidString)
        #expect(entry.outcome == .missed)
        #expect(entry.name == "Zebra Ana")
        #expect(entry.date == at(30))
        #expect(app.history.records(in: entry.id).map(\.id) == [second.id, first.id])
    }

    @Test("A call turned away as busy is in the history, as missed")
    func busyIsMissed() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let active = try await app.center.startCall(to: sam)
        await #expect(throws: CallError.busy) {
            try await app.center.reportIncomingCall(IncomingCall(id: UUID(), handle: ana))
        }
        #expect(await eventually { app.history.entries.count == 1 })
        #expect(app.history.entries.first?.outcome == .missed)
        #expect(app.history.entries.first?.name == "Zebra Ana")
        #expect(app.center.call(active.id) != nil)
    }

    @Test("Someone the directory doesn't know shows by the name their call carried")
    func carriedName() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let incoming = IncomingCall(id: UUID(), handle: stranger, displayName: "Zebra Guest")
        let call = try await app.center.reportIncomingCall(incoming)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        #expect(await eventually { app.history.entries.first?.name == "Zebra Guest" })
    }

    @Test("The history's file is read as it starts, newest first")
    func readsTheFile() async throws {
        let app = HistoryHarness()
        let older = makeRecord(.unanswered, handle: ana, startAt: -7_200)
        let newer = makeRecord(
            .remoteHungUp,
            direction: .outgoing,
            startAt: -3_600,
            connectedAt: -3_590,
            endedAt: -3_500
        )
        try app.seed([older, newer])
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.map(\.id) == [newer.id.uuidString, older.id.uuidString])
        #expect(app.history.records(in: older.id.uuidString) == [older])
        #expect(app.history.records(in: "nothing").isEmpty)
    }

    @Test("Starting twice reads the file once")
    func startsOnce() async throws {
        let app = HistoryHarness()
        await app.history.start()
        await app.history.start()
        #expect(app.files.callCount(of: .load) == 1)
    }

    @Test("Calls that end while the file can't be read are kept, then saved with it once it's read")
    func keepsCallsWhileLocked() async throws {
        let app = HistoryHarness()
        let earlier = makeRecord(.unanswered, handle: lee, startAt: -600)
        try app.seed([earlier])
        app.files.fail([.load], with: CoreError.deviceLocked)
        await app.history.start()
        #expect(app.history.phase == .failed)
        #expect(app.history.failure?.operation == .load)
        #expect(app.history.failure?.error as? CoreError == .deviceLocked)

        let missed = try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(app.files.callCount(of: .save) == 0)
        #expect(try app.saved() == [earlier])

        app.files.stopFailing()
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.map(\.id) == [missed.id.uuidString, earlier.id.uuidString])
        await app.waitForSaves()
        #expect(try app.saved()?.map(\.id) == [missed.id, earlier.id])
    }

    @Test("A damaged file is never written over, until the history is cleared")
    func damagedFile() async throws {
        let app = HistoryHarness()
        let damaged = Data("not a history".utf8)
        try app.base.save(damaged, to: HistoryHarness.path)
        await app.history.start()
        #expect(app.history.phase == .failed)
        #expect(app.history.failure?.error as? CallHistoryError == .malformedFile)
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(try app.base.load(HistoryHarness.path) == damaged)

        app.history.removeAll()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.isEmpty)
        await app.waitForSaves()
        #expect(try app.saved() == [])
    }

    @Test("A file a newer version wrote is refused")
    func newerFile() async throws {
        let app = HistoryHarness()
        try app.base.save(Data(#"{"version":9,"records":[]}"#.utf8), to: HistoryHarness.path)
        await app.history.start()
        #expect(app.history.phase == .failed)
        #expect(app.history.failure?.error as? CallHistoryError == .unsupportedVersion)
        app.history.dismissFailure()
        #expect(app.history.failure == nil)
    }

    @Test("A save that fails leaves a failure")
    func saveFails() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.files.fail([.save], with: CoreError.outOfSpace)
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(app.history.failure?.operation == .save)
        #expect(app.history.failure?.error as? CoreError == .outOfSpace)
    }

    @Test("Removing an entry removes its calls, from the file too; an entry that doesn't show changes nothing")
    func removeEntry() async throws {
        let app = HistoryHarness()
        try app.seed([
            makeRecord(.unanswered, handle: ana, startAt: -300),
            makeRecord(.unanswered, handle: ana, startAt: -200),
            makeRecord(.unanswered, handle: lee, startAt: -100)
        ])
        await app.history.start()
        #expect(app.history.entries.map(\.callCount) == [1, 2])
        let anaEntry = app.history.entries[1]
        app.history.remove("nothing")
        #expect(app.history.entries.count == 2)
        app.history.remove(anaEntry.id)
        #expect(app.history.entries.map(\.name) == ["Zebra Lee"])
        await app.waitForSaves()
        #expect(try app.saved()?.map(\.handle) == [lee])
    }

    @Test("The history keeps its newest calls, up to its limit")
    func limit() async throws {
        let app = HistoryHarness(limit: 2)
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -100)])
        await app.history.start()
        try await app.talk(for: 10)
        app.clock.advance(by: .seconds(5))
        try await app.miss()
        #expect(await eventually { app.history.entries.map(\.name) == ["Zebra Ana", "Zebra Sam"] })
        await app.waitForSaves()
        #expect(try app.saved()?.map(\.handle) == [ana, sam])
    }

    @Test("A new directory renames the entries at once")
    func directoryChange() async throws {
        let app = HistoryHarness()
        try app.seed([makeRecord(.unanswered, startAt: -100)])
        await app.history.start()
        #expect(app.history.entries.first?.name == "Zebra Sam")
        app.history.directory = TestDirectory(names: [sam: "Zebra Samuel"])
        #expect(app.history.entries.first?.name == "Zebra Samuel")
    }

    @Test("A stopped history records no more calls")
    func stop() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.history.stop()
        try await app.miss()
        await settle()
        #expect(app.history.entries.isEmpty)
    }
}
