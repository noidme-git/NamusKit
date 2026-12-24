import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCalls

// MARK: - The call history

extension LogCoverageTests {
    /// The history's category.
    var history: String { "calls.history" }

    @Test("The history writes what it reads, records and saves at debug or info, and what's removed at info")
    func historyWork() async throws {
        let app = HistoryHarness(log: log)
        let seeded = makeRecord(.unanswered, handle: lee, startAt: -100)
        try app.seed([seeded])
        await app.history.start()
        await app.history.start()
        let missed = try await app.miss()
        #expect(await eventually { app.history.records.count == 2 })
        await app.waitForSaves()
        app.history.remove([UUID()])
        app.history.remove([seeded.id])
        try await app.history.removeAll()
        await app.waitForSaves()
        app.history.stop()

        expectEntry(.debug, history, "Following the calls")
        expectEntry(.debug, history, "Reading the history")
        expectEntry(.info, history, "Read the history: 1 calls, and 0 since")
        expectEntry(.debug, history, "The history is read already")
        expectEntry(.debug, history, "Recorded call \(token(missed.id)): incoming, remoteHungUp")
        expectEntry(.debug, history, "Saved the history: 2 calls")
        expectEntry(.warning, history, "None of the 1 calls to remove is in the history")
        expectEntry(.info, history, "Removed 1 calls from the history")
        expectEntry(.info, history, "Removing all 1 calls from the history")
        expectEntry(.info, history, "Removed the history's file")
        expectEntry(.debug, history, "Stopped following the calls")
        expectNothingPersonal()
    }

    @Test("The history's failures write at error, and calls kept in memory at warning")
    func historyFailures() async throws {
        let app = HistoryHarness(log: log)
        app.files.fail([.load], with: CoreError.deviceLocked)
        await app.history.start()
        try await app.miss()
        #expect(await eventually { app.history.records.count == 1 })
        #expect(await eventually { app.files.callCount(of: .load) == 2 && app.history.phase == .failed })
        app.files.stopFailing()
        app.files.fail([.save], with: CoreError.outOfSpace)
        await app.history.start()
        await app.waitForSaves()
        app.history.dismissFailure()

        expectEntry(.error, history, "Couldn't read the history: CoreError.deviceLocked")
        expectEntry(.warning, history, "Kept the history in memory")
        expectEntry(.notice, history, "Reading the history again: the last read failed while the device was locked")
        expectEntry(.debug, history, "The history is read: the failure to read it goes")
        expectEntry(.info, history, "Read the history: 0 calls, and 1 since")
        expectEntry(.error, history, "Couldn't save the history: CoreError.outOfSpace")
        expectEntry(.debug, history, "The failure was dismissed")
        expectNothingPersonal()
    }

    @Test("A damaged history's file writes at error, and the limit's cut at debug")
    func historyDamagedAndFull() async throws {
        let app = HistoryHarness(limit: 1, log: log)
        try app.base.save(Data([1]) + Data("damaged".utf8), to: HistoryHarness.path)
        await app.history.start()
        try await app.history.removeAll()
        try await app.miss()
        app.clock.advance(by: .seconds(5))
        try await app.miss()
        #expect(await eventually { app.history.records.first?.startDate == at(5) })
        await app.waitForSaves()

        expectEntry(.error, history, "Couldn't read the history: CallHistoryError.malformedStoredData")
        expectEntry(.info, history, "Removing all 0 calls from the history")
        expectEntry(.debug, history, "The history keeps 1 calls: the oldest 1 go")
        expectNothingPersonal()
    }

    @Test("Calls left out of the file write at warning; a removal that fails at error; calls forgotten at debug")
    func historyEdges() async throws {
        let app = HistoryHarness(log: log)
        let data = try CallHistoryArchive.encode([makeRecord(.hungUp, startAt: -300)])
        let text = try #require(String(data: data.dropFirst(), encoding: .utf8))
        let changed = Data([1]) + Data(text.replacingOccurrences(of: "\"hungUp\"", with: "\"vanished\"").utf8)
        try app.base.save(changed, to: HistoryHarness.path)
        await app.history.start()
        let call = try await app.center.startCall(to: sam)
        #expect(await eventually { app.history.startDates[call.id] != nil })
        app.history.stop()
        try app.center.end(call.id)
        await app.history.start()
        app.files.fail([.remove], with: CoreError.permissionDenied)
        await #expect(throws: CoreError.permissionDenied) { try await app.history.removeAll() }
        app.files.stopFailing()
        app.files.fail([.save], with: CoreError.outOfSpace)
        let missed = try await app.miss()
        #expect(await eventually { app.history.records.count == 1 })
        app.history.remove([missed.id])
        await app.waitForSaves()

        expectEntry(.warning, history, "Left out 1 calls in words this version doesn't know")
        expectEntry(.debug, history, "Forgot when 1 calls began: they ended while the history was stopped")
        expectEntry(.error, history, "Couldn't remove the history's file: CoreError.permissionDenied")
        expectEntry(.error, history, "Couldn't remove from the history: CoreError.outOfSpace")
        expectNothingPersonal()
    }

    @Test("A call's end on its way as the history stops following is dropped, at debug")
    func historyDropsAfterStop() async throws {
        let app = HistoryHarness(log: log)
        await app.history.start()
        let call = try await app.center.reportIncomingCall(IncomingCall(id: UUID(), handle: ana))
        app.history.stop()
        await app.history.start()
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        app.history.stop()
        await settle()

        expectEntry(.debug, history, "An update came after following stopped: it's dropped")
        expectNothingPersonal()
    }
}
