import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCalls

@MainActor
@Suite("The call history", .timeLimit(.minutes(1)))
struct CallHistoryStoreTests {
    @Test("With no file, the history starts empty and ready, and writes nothing")
    func startsEmpty() async throws {
        let app = HistoryHarness()
        #expect(app.history.phase == .idle)
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.records.isEmpty)
        await app.waitForSaves()
        #expect(try app.saved() == nil)
    }

    @Test("A call that ends is recorded, dated when it began, with its length, and saved")
    func recordsACall() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.clock.advance(by: .seconds(5))
        let call = try await app.talk(for: 60)
        #expect(await eventually { app.history.records.count == 1 })
        let record = try #require(app.history.records.first)
        #expect(record.id == call.id)
        #expect(record.handle == sam)
        #expect(record.direction == .outgoing)
        #expect(record.endReason == .hungUp)
        #expect(record.startDate == at(5))
        #expect(record.endedDate == at(65))
        #expect(record.duration == .seconds(60))
        await app.waitForSaves()
        #expect(try app.saved() == app.history.records)
    }

    @Test("A call missed while nothing shows the history is recorded, newest first")
    func recordsWithoutAScreen() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let first = try await app.miss()
        #expect(await eventually { app.history.records.count == 1 })
        app.clock.advance(by: .seconds(30))
        let second = try await app.miss(from: lee)
        #expect(await eventually { app.history.records.count == 2 })
        #expect(app.history.records.map(\.id) == [second.id, first.id])
        #expect(app.history.records.map(\.endReason) == [.remoteHungUp, .remoteHungUp])
    }

    @Test("A call turned away as busy is in the history")
    func busyIsRecorded() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let active = try await app.center.startCall(to: sam)
        await #expect(throws: CallError.busy) {
            try await app.center.reportIncomingCall(IncomingCall(id: UUID(), handle: ana))
        }
        #expect(await eventually { app.history.records.count == 1 })
        #expect(app.history.records.first?.endReason == .busy)
        #expect(app.history.records.first?.handle == ana)
        #expect(app.center.call(active.id) != nil)
    }

    @Test("The name an incoming call carried is kept as the caller's claim, cleaned as a contact's name is")
    func claimedName() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let longName = "Zebra \u{202E}" + String(repeating: "x", count: 500)
        let incoming = IncomingCall(id: UUID(), handle: ana, displayName: longName)
        let call = try await app.center.reportIncomingCall(incoming)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        #expect(await eventually { app.history.records.count == 1 })
        let claimed = try #require(app.history.records.first?.claimedName)
        #expect(claimed.hasPrefix("Zebra x"))
        #expect(claimed.count <= Profile.maximumNameLength)
        #expect(claimed.unicodeScalars.contains("\u{202E}") == false)
    }

    @Test("An outgoing call keeps no claimed name: the app named the person")
    func outgoingHasNoClaim() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let call = try await app.center.startCall(to: sam, displayName: "Zebra Guest")
        try app.center.end(call.id)
        #expect(await eventually { app.history.records.count == 1 })
        #expect(app.history.records.first?.claimedName == nil)
    }

    @Test("The history's file is read as it starts, newest first")
    func readsTheFile() async throws {
        let app = HistoryHarness()
        let older = makeRecord(.unanswered, handle: ana, startAt: -7_200)
        let newer = makeRecord(.remoteHungUp, direction: .outgoing, startAt: -3_600, connectedAt: -3_590, endedAt: -3_500)
        try app.seed([older, newer])
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.records == [newer, older])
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
        #expect(await eventually { app.history.records.count == 1 })
        // The call that ended reads the file again, which the locked device refuses again.
        #expect(await eventually { app.files.callCount(of: .load) == 2 && app.history.phase == .failed })
        await app.waitForSaves()
        #expect(app.files.callCount(of: .save) == 0)
        #expect(try app.saved() == [earlier])

        app.files.stopFailing()
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.records.map(\.id) == [missed.id, earlier.id])
        await app.waitForSaves()
        #expect(try app.saved()?.map(\.id) == [missed.id, earlier.id])
    }

    @Test("A damaged file is never written over, until the history is cleared")
    func damagedFile() async throws {
        let app = HistoryHarness()
        let damaged = Data([1]) + Data("not a history".utf8)
        try app.base.save(damaged, to: HistoryHarness.path)
        await app.history.start()
        #expect(app.history.phase == .failed)
        #expect(app.history.failure?.error as? CallHistoryError == .malformedStoredData)
        try await app.miss()
        #expect(await eventually { app.history.records.count == 1 })
        await app.waitForSaves()
        #expect(try app.base.load(HistoryHarness.path) == damaged)
        // A damaged file isn't read again by a call that ends: only a locked device's refusal passes.
        #expect(app.files.callCount(of: .load) == 1)

        try await app.history.removeAll()
        #expect(app.history.phase == .ready)
        #expect(app.history.records.isEmpty)
        #expect(try app.base.load(HistoryHarness.path) == nil)
        try await app.miss()
        #expect(await eventually { app.history.records.count == 1 })
        await app.waitForSaves()
        #expect(try app.saved()?.count == 1)
    }

    @Test("A file a newer version wrote is refused, and its failure can be dismissed")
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
        #expect(await eventually { app.history.records.count == 1 })
        await app.waitForSaves()
        #expect(app.history.failure?.operation == .save)
        #expect(app.history.failure?.error as? CoreError == .outOfSpace)
    }

    @Test("Removing calls removes them from the file too; calls the history doesn't hold change nothing")
    func removeCalls() async throws {
        let app = HistoryHarness()
        let first = makeRecord(.unanswered, handle: ana, startAt: -300)
        let second = makeRecord(.unanswered, handle: ana, startAt: -200)
        let kept = makeRecord(.unanswered, handle: lee, startAt: -100)
        try app.seed([first, second, kept])
        await app.history.start()
        app.history.remove([UUID()])
        #expect(app.history.records.count == 3)
        app.history.remove([first.id, second.id])
        #expect(app.history.records == [kept])
        await app.waitForSaves()
        #expect(try app.saved() == [kept])
    }

    @Test("The history keeps its newest calls, up to its limit")
    func limit() async throws {
        let app = HistoryHarness(limit: 2)
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -100)])
        await app.history.start()
        try await app.talk(for: 10)
        app.clock.advance(by: .seconds(5))
        try await app.miss()
        #expect(await eventually { app.history.records.map(\.handle) == [ana, sam] })
        await app.waitForSaves()
        #expect(try app.saved()?.map(\.handle) == [ana, sam])
    }

    @Test("A stopped history records no more calls")
    func stop() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.history.stop()
        try await app.miss()
        await settle()
        #expect(app.history.records.isEmpty)
    }

    @Test("A call whose end is already on its way as the history stops isn't recorded")
    func endOnItsWayAsItStops() async throws {
        let app = HistoryHarness()
        await app.history.start()
        let call = try await app.center.reportIncomingCall(IncomingCall(id: UUID(), handle: ana))
        app.history.stop()
        // The file is read already, so starting again doesn't wait: the new follow gets no turn until the test
        // awaits, and the call's end waits in its stream as the history stops.
        await app.history.start()
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        app.history.stop()
        await settle()
        #expect(app.history.records.isEmpty)
    }
}
