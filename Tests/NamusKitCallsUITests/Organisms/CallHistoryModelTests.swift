import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The calls list", .timeLimit(.minutes(1)))
struct CallHistoryModelTests {
    @Test("A call missed before the calls list was ever made shows in it")
    func missedBeforeTheList() async throws {
        let app = HistoryHarness()
        await app.store.start()
        let missed = try await app.miss()
        let list = CallHistoryModel(history: app.store, directory: TestDirectory(), calendar: utc)
        await list.start()
        #expect(list.entries.map(\.id) == [missed.id.uuidString])
        #expect(list.entries.first?.outcome == .missed)
    }

    @Test("With no calls, the list starts empty, once the history is read")
    func startsEmpty() async {
        let app = HistoryHarness()
        #expect(app.history.phase == .idle)
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.isEmpty)
    }

    @Test("A call that ends shows, dated when it began, with its length, and gives its record back")
    func showsACall() async throws {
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
        #expect(app.history.records(in: entry.id) == app.store.records)
        #expect(app.history.records(in: "nothing").isEmpty)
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

    @Test("A call turned away as busy shows as missed")
    func busyIsMissed() async throws {
        let app = HistoryHarness()
        await app.history.start()
        _ = try await app.center.startCall(to: sam)
        await #expect(throws: CallError.busy) {
            try await app.center.reportIncomingCall(IncomingCall(id: UUID(), handle: ana))
        }
        #expect(await eventually { app.history.entries.count == 1 })
        #expect(app.history.entries.first?.outcome == .missed)
        #expect(app.history.entries.first?.name == "Zebra Ana")
    }

    @Test("Someone the directory doesn't know shows as unknown; the name their call carried is kept apart")
    func claimedName() async throws {
        let app = HistoryHarness()
        await app.history.start()
        try await app.miss(from: stranger, displayName: "Zebra Mallory")
        #expect(await eventually { app.history.entries.count == 1 })
        let entry = try #require(app.history.entries.first)
        #expect(entry.name == Words.unknownName)
        #expect(app.history.records(in: entry.id).first?.claimedName == "Zebra Mallory")
    }

    @Test("A stranger who calls as a contact's name is listed apart from the contact")
    func impostorInTheList() async throws {
        let app = HistoryHarness()
        await app.history.start()
        try await app.miss(from: sam)
        app.clock.advance(by: .seconds(100))
        try await app.miss(from: stranger, displayName: "Zebra Sam")
        #expect(await eventually { app.history.entries.count == 2 })
        #expect(app.history.entries.map(\.name) == [Words.unknownName, "Zebra Sam"])
    }

    @Test("The calls the history held before the list started show at once, newest first")
    func showsTheHistoryAtStart() async throws {
        let app = HistoryHarness()
        await app.store.start()
        let older = try await app.miss(from: ana)
        app.clock.advance(by: .seconds(100))
        let newer = try await app.miss(from: lee)
        await app.history.start()
        #expect(app.history.phase == .ready)
        #expect(app.history.entries.map(\.id) == [newer.id.uuidString, older.id.uuidString])
    }

    @Test("Removing an entry removes its calls from the history; an entry that doesn't show changes nothing")
    func removeEntry() async throws {
        let app = HistoryHarness()
        await app.history.start()
        try await app.miss(from: ana)
        app.clock.advance(by: .seconds(100))
        try await app.miss(from: ana)
        app.clock.advance(by: .seconds(100))
        try await app.miss(from: lee)
        #expect(await eventually { app.history.entries.map(\.callCount) == [1, 2] })
        let anaEntry = app.history.entries[1]
        app.history.remove("nothing")
        #expect(app.history.entries.count == 2)
        app.history.remove(anaEntry.id)
        #expect(app.history.entries.map(\.name) == ["Zebra Lee"])
        #expect(app.store.records.map(\.handle) == [lee])
    }

    @Test("Clearing the list clears the history")
    func removeAll() async throws {
        let app = HistoryHarness()
        await app.history.start()
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        try await app.history.removeAll()
        #expect(app.history.entries.isEmpty)
        #expect(app.store.records.isEmpty)
    }

    @Test("A new directory renames the entries at once")
    func directoryChange() async throws {
        let app = HistoryHarness()
        await app.history.start()
        try await app.miss(from: sam)
        #expect(await eventually { app.history.entries.first?.name == "Zebra Sam" })
        app.history.directory = TestDirectory(names: [sam: "Zebra Samuel"])
        #expect(app.history.entries.first?.name == "Zebra Samuel")
    }

    @Test("A stopped list shows no more calls, though the history goes on recording them")
    func stop() async throws {
        let app = HistoryHarness()
        await app.history.start()
        app.history.stop()
        let missed = try await app.miss()
        await settle()
        #expect(app.history.entries.isEmpty)
        #expect(app.store.records.map(\.id) == [missed.id])
        await app.history.start()
        #expect(app.history.entries.map(\.id) == [missed.id.uuidString])
    }

    @Test("The list says where the history is in reading its file, and what it couldn't do, until dismissed")
    func failure() async {
        let app = HistoryHarness()
        app.files.fail([.load], with: CoreError.deviceLocked)
        await app.history.start()
        #expect(app.history.phase == .failed)
        #expect(app.history.failure?.operation == .load)
        #expect(app.history.failure?.error as? CoreError == .deviceLocked)
        app.history.dismissFailure()
        #expect(app.history.failure == nil)
        #expect(app.store.failure == nil)
    }
}
