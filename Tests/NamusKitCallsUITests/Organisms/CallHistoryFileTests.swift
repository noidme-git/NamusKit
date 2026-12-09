import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The calls list's file: reading again, wiping and writing in order", .timeLimit(.minutes(1)))
struct CallHistoryFileTests {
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
        try app.base.save(Data([1]) + Data("damaged".utf8), to: HistoryHarness.path)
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
        #expect(app.history.failure == nil)
        #expect(try app.base.load(HistoryHarness.path) == nil)
    }

    @Test("Clearing a history whose file couldn't be read takes the failure to read it away")
    func removalClearsLoadFailure() async throws {
        let app = HistoryHarness()
        try app.base.save(Data([1]) + Data("damaged".utf8), to: HistoryHarness.path)
        await app.history.start()
        #expect(app.history.failure?.operation == .load)
        try await app.history.removeAll()
        #expect(app.history.phase == .ready)
        #expect(app.history.failure == nil)
        #expect(try app.base.load(HistoryHarness.path) == nil)
    }

    @Test("Clearing the history leaves a failure to save in place")
    func removalKeepsSaveFailure() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.files.fail([.save], with: CoreError.outOfSpace)
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        await app.waitForSaves()
        #expect(app.history.failure?.operation == .save)
        app.files.stopFailing()
        try await app.history.removeAll()
        #expect(app.history.failure?.operation == .save)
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
