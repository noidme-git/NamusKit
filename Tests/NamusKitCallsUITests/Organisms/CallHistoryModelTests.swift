import Foundation
import NamusKitCalls
import NamusKitContacts
import NamusKitCore
import NamusKitTesting
import NamusKitUI
import Synchronization
import Testing
@testable import NamusKitCallsUI

/// A file store whose next call to one operation waits until the test lets it go on, as a slow disk would: for tests of
/// what happens while the history reads or writes its file. Every other call goes straight to the store underneath.
final class HeldFileStore: FileStore {
    /// The operations a store can hold.
    enum Operation: Sendable, Hashable {
        case load
        case save
    }

    private let base: any FileStore
    private let held = Mutex<Operation?>(nil)
    private let gate = DispatchSemaphore(value: 0)
    private let arrivals: AsyncStream<Void>
    private let arrival: AsyncStream<Void>.Continuation

    init(_ base: any FileStore) {
        self.base = base
        (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
    }

    /// Makes the next call to `operation` wait until ``release()``.
    func hold(_ operation: Operation) {
        held.withLock { $0 = operation }
    }

    /// Waits until the held call has come in, and waits.
    func waitUntilHeld() async {
        for await _ in arrivals {
            return
        }
    }

    /// Lets the held call go on.
    func release() {
        gate.signal()
    }

    func load(_ path: String) throws -> Data? {
        wait(for: .load)
        return try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        wait(for: .save)
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        try base.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        try base.removeAll()
    }

    /// Waits for ``release()`` if `operation` is the one held, once.
    private func wait(for operation: Operation) {
        let holds = held.withLock { held in
            guard held == operation else { return false }
            held = nil
            return true
        }
        guard holds else { return }
        arrival.yield()
        gate.wait()
    }
}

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
    /// The same store, holding a call to it when a test says.
    let held: HeldFileStore
    let history: CallHistoryModel

    init(limit: Int = 500, log: Log = .disabled) {
        let clock = ManualClock()
        self.clock = clock
        center = CallCenter(system: InAppCallSystem(), media: SilentMediaEngine(), clock: clock, now: { clock.date })
        let base = InMemoryFileStore()
        self.base = base
        files = FaultInjectingFileStore(base)
        held = HeldFileStore(files)
        history = CallHistoryModel(
            center: center,
            directory: TestDirectory(),
            files: held,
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
        try base.load(Self.path).map { try CallHistoryArchive.decode($0).records }
    }

    /// Waits until every write to the file the history began has finished.
    func waitForSaves() async {
        await history.lastWrite?.value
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

    @Test("Someone the directory doesn't know shows as unknown; the name their call carried is kept apart, cleaned")
    func claimedName() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let longName = "Zebra \u{202E}" + String(repeating: "x", count: 500)
        let incoming = IncomingCall(id: UUID(), handle: stranger, displayName: longName)
        let call = try await app.center.reportIncomingCall(incoming)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        #expect(await eventually { app.history.entries.count == 1 })
        let entry = try #require(app.history.entries.first)
        #expect(entry.name == Words.unknownName)
        let record = try #require(app.history.records(in: entry.id).first)
        let claimed = try #require(record.claimedName)
        #expect(claimed.hasPrefix("Zebra x"))
        #expect(claimed.count <= Profile.maximumNameLength)
        #expect(claimed.unicodeScalars.contains("\u{202E}") == false)
    }

    @Test("A stranger who calls as a contact's name is listed apart from the contact")
    func impostorInTheList() async throws {
        let app = HistoryHarness()
        try app.seed([makeRecord(.unanswered, handle: sam, startAt: -100)])
        await app.history.start()
        let incoming = IncomingCall(id: UUID(), handle: stranger, displayName: "Zebra Sam")
        let call = try await app.center.reportIncomingCall(incoming)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        #expect(await eventually { app.history.entries.count == 2 })
        #expect(app.history.entries.map(\.name) == [Words.unknownName, "Zebra Sam"])
    }

    @Test("An outgoing call keeps no claimed name: the app named the person")
    func outgoingHasNoClaim() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let call = try await app.center.startCall(to: stranger, displayName: "Zebra Guest")
        try app.center.end(call.id)
        #expect(await eventually { app.history.entries.count == 1 })
        #expect(app.history.records(in: call.id.uuidString).first?.claimedName == nil)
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
        // The call that ended reads the file again, which the locked device refuses again.
        #expect(await eventually { app.files.callCount(of: .load) == 2 && app.history.phase == .failed })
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
        #expect(app.history.failure?.error as? CallHistoryError == .malformedStoredData)
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(try app.base.load(HistoryHarness.path) == damaged)
        // A damaged file isn't read again by a call that ends: only a locked device's refusal passes.
        #expect(app.files.callCount(of: .load) == 1)

        try await app.history.removeAll()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.isEmpty)
        #expect(try app.base.load(HistoryHarness.path) == nil)
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(try app.saved()?.count == 1)
    }

    @Test("A file a newer version wrote is refused")
    func newerFile() async throws {
        let app = HistoryHarness()
        try app.base.save(Data([9]) + Data(#"{"records":[]}"#.utf8), to: HistoryHarness.path)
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

    // MARK: Reading again, wiping and writing in order

    @Test("A call that ends after a read the locked device refused reads the file again, and saves both")
    func readsAgainAfterLock() async throws {
        let app = HistoryHarness()
        let earlier = makeRecord(.unanswered, handle: lee, startAt: -600)
        try app.seed([earlier])
        app.files.fail([.load], with: CoreError.deviceLocked)
        await app.history.start()
        #expect(app.history.phase == .failed)
        app.files.stopFailing()
        let missed = try await app.miss()
        #expect(await eventually { app.history.phase == .ready })
        #expect(app.files.callCount(of: .load) == 2)
        #expect(app.history.failure == nil)
        #expect(app.history.entries.map(\.id) == [missed.id.uuidString, earlier.id.uuidString])
        await app.waitForSaves()
        #expect(try app.saved()?.map(\.id) == [missed.id, earlier.id])
    }

    @Test("Clearing the history while its file is read drops what it held, and removes the file")
    func clearWhileReading() async throws {
        let app = HistoryHarness()
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -600)])
        app.held.hold(.load)
        let starting = Task { await app.history.start() }
        await app.held.waitUntilHeld()
        #expect(app.history.phase == .loading)
        let clearing = Task { try await app.history.removeAll() }
        #expect(await eventually { app.history.clearCount == 1 })
        app.held.release()
        await starting.value
        try await clearing.value
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.isEmpty)
        await app.waitForSaves()
        #expect(try app.base.load(HistoryHarness.path) == nil)
    }

    @Test("A start while the file is read waits for that read")
    func startWaitsForRead() async throws {
        let app = HistoryHarness()
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -600)])
        app.held.hold(.load)
        let first = Task { await app.history.start() }
        await app.held.waitUntilHeld()
        let second = Task { await app.history.start() }
        app.held.release()
        await second.value
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.count == 1)
        await first.value
        #expect(app.files.callCount(of: .load) == 1)
    }

    @Test("Saves that overlap reach the file in order, so it ends with the last")
    func savesInOrder() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.held.hold(.save)
        let first = try await app.miss()
        await app.held.waitUntilHeld()
        app.clock.advance(by: .seconds(5))
        let second = try await app.miss(from: lee)
        #expect(await eventually { app.history.entries.count == 2 })
        app.held.release()
        await app.waitForSaves()
        #expect(app.files.callCount(of: .save) == 2)
        #expect(try app.saved()?.map(\.id) == [second.id, first.id])
    }

    @Test("The wipe step removes the history and its file")
    func wipeStep() async throws {
        let app = HistoryHarness()
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -600)])
        await app.history.start()
        #expect(app.history.entries.count == 1)
        var registry = Registry()
        app.history.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        #expect(steps.map(\.id) == ["calls-ui.history:\(HistoryHarness.path)"])
        let wipe = DataWipe(steps: steps, journal: InMemoryKeyValueStore(), clock: app.clock)
        let report = await wipe.run()
        #expect(report.isComplete)
        #expect(app.history.entries.isEmpty)
        #expect(try app.base.load(HistoryHarness.path) == nil)
    }

    @Test("A removal that fails throws, leaves a failure to remove, and never writes over an unread file")
    func removalFails() async throws {
        let app = HistoryHarness()
        try app.base.save(Data("damaged".utf8), to: HistoryHarness.path)
        await app.history.start()
        app.files.fail([.remove], with: CoreError.permissionDenied)
        await #expect(throws: CoreError.permissionDenied) { try await app.history.removeAll() }
        #expect(app.history.failure?.operation == .remove)
        #expect(app.history.phase == .failed)
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(app.files.callCount(of: .save) == 0)
        app.files.stopFailing()
        try await app.history.removeAll()
        #expect(app.history.phase == .ready)
        #expect(try app.base.load(HistoryHarness.path) == nil)
    }

    @Test("Removing an entry from a file that can't be written fails as a removal")
    func removeEntryFails() async throws {
        let app = HistoryHarness()
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -600)])
        await app.history.start()
        app.files.fail([.save], with: CoreError.outOfSpace)
        let entry = try #require(app.history.entries.first)
        app.history.remove(entry.id)
        await app.waitForSaves()
        #expect(app.history.failure?.operation == .remove)
        #expect(app.history.failure?.error as? CoreError == .outOfSpace)
    }

    @Test("A file with a call in words this version doesn't know keeps the others")
    func unknownRecordSkipped() async throws {
        let app = HistoryHarness()
        let kept = makeRecord(.unanswered, handle: lee, startAt: -600)
        let data = try CallHistoryArchive.encode([kept, makeRecord(.hungUp, startAt: -300)])
        let text = try #require(String(data: data.dropFirst(), encoding: .utf8))
        let changed = Data([1]) + Data(text.replacingOccurrences(of: "\"hungUp\"", with: "\"vanished\"").utf8)
        try app.base.save(changed, to: HistoryHarness.path)
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.map(\.id) == [kept.id.uuidString])
    }

    @Test("A history started again forgets when calls that ended meanwhile began")
    func forgetsStartsWhileStopped() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let call = try await app.center.startCall(to: sam)
        #expect(await eventually { app.history.startDates[call.id] != nil })
        app.history.stop()
        try app.center.end(call.id)
        await app.history.start()
        #expect(app.history.startDates.isEmpty)
    }
}
