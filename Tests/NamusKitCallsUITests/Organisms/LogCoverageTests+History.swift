import Foundation
import NamusKitCalls
import NamusKitCore
import Testing
@testable import NamusKitCallsUI

// MARK: - The calls list

extension LogCoverageTests {
    @Test("The history writes what it reads, records and saves at debug or info, and what the person removes at info")
    func historyWork() async throws {
        let app = HistoryHarness(log: log)
        try app.seed([makeRecord(.unanswered, handle: lee, startAt: -100)])
        await app.history.start()
        await app.history.start()
        let missed = try await app.miss()
        #expect(await eventually { app.history.entries.count == 2 })
        await app.waitForSaves()
        app.history.directory = TestDirectory()
        app.history.remove("nothing")
        let entry = try #require(app.history.entries.first)
        app.history.remove(entry.id)
        try await app.history.removeAll()
        await app.waitForSaves()
        app.history.dismissFailure()
        app.history.stop()

        expectEntry(.debug, history, "Following the calls")
        expectEntry(.debug, history, "Reading the history")
        expectEntry(.info, history, "Read the history: 1 calls, and 0 since")
        expectEntry(.debug, history, "The history is read already")
        expectEntry(.debug, history, "Recorded call \(token(missed.id)): incoming, remoteHungUp")
        expectEntry(.debug, history, "Saved the history: 2 calls")
        expectEntry(.debug, history, "The people's names and pictures changed")
        expectEntry(.warning, history, "No entry shows to remove")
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
        #expect(await eventually { app.history.entries.count == 1 })
        #expect(await eventually { app.files.callCount(of: .load) == 2 && app.history.phase == .failed })
        app.files.stopFailing()
        app.files.fail([.save], with: CoreError.outOfSpace)
        await app.history.start()
        await app.waitForSaves()

        expectEntry(.error, history, "Couldn't read the history: CoreError.deviceLocked")
        expectEntry(.warning, history, "Kept the history in memory")
        expectEntry(.notice, history, "Reading the history again: the last read failed while the device was locked")
        expectEntry(.debug, history, "The history is read: the failure to read it goes")
        expectEntry(.info, history, "Read the history: 0 calls, and 1 since")
        expectEntry(.error, history, "Couldn't save the history: CoreError.outOfSpace")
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
        #expect(await eventually { app.history.entries.first?.date == at(5) })
        await app.waitForSaves()

        expectEntry(.error, history, "Couldn't read the history: CallHistoryError.malformedStoredData")
        expectEntry(.info, history, "Removing all 0 calls from the history")
        expectEntry(.debug, history, "The history keeps 1 calls: the oldest 1 go")
        expectNothingPersonal()
    }
}

extension LogCoverageTests {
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
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        let entry = try #require(app.history.entries.first)
        app.history.remove(entry.id)
        await app.waitForSaves()

        expectEntry(.warning, history, "Left out 1 calls in words this version doesn't know")
        expectEntry(.debug, history, "Forgot when 1 calls began: they ended while the history was stopped")
        expectEntry(.error, history, "Couldn't remove the history's file: CoreError.permissionDenied")
        expectEntry(.error, history, "Couldn't remove from the history: CoreError.outOfSpace")
        expectNothingPersonal()
    }
}

extension LogCoverageTests {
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

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type, and every other kit's type this one extends, logs or is listed as silent with its reason")
    func everyTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitCallsUI")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        let othersExtended = try PublicTypes.extended(inKit: "NamusKitCallsUI").filter { name in
            !declared.contains(String(name.split(separator: ".")[0]))
        }
        #expect(othersExtended == Set(LogCoverage.silentExtensions.keys))
        for (type, reason) in LogCoverage.silentTypes.merging(LogCoverage.silentExtensions, uniquingKeysWith: +) {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /calls-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Reading what a model shows writes nothing")
    func readingIsSilent() async throws {
        let app = await Harness(log: log)
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        let written = sink.entries.count
        _ = app.model.status?.text
        _ = app.model.controls
        _ = app.model.participants
        _ = app.model.presentation
        _ = app.model.connectionQuality
        _ = app.model.waitingCall
        #expect(sink.entries.count == written)
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "CallScreenModel": "calls-ui.screen",
        "CallHistoryModel": "calls-ui.history"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "CallStatus": "A value: the model that works it out logs each status the screen shows.",
        "CallEnding": "A value: the model logs each call's end as it shows, and the history as it records it.",
        "CallControl": "A value naming a button: the model logs each action the button leads to.",
        "CallControlItem": "A value: what a button shows, worked out by the control policy for the model.",
        "CallPresentation": "A value: the model logs each change of how the call shows, at notice.",
        "AudioRoute": "A value: the model logs each route chosen or reported.",
        "CameraPosition": "A value: the model logs each switch of cameras.",
        "ConnectionQuality": "A value: the model logs each quality that settles, and a weak connection at warning.",
        "ParticipantSummary": "A value the app's directory makes; it holds a name, which no log may carry.",
        "CallParticipant": "A value: the model logs what the app reports about each person, by redacted handle.",
        "WaitingCall": "A value: the model logs each call that starts waiting beside the one shown.",
        "CallRecord": "A value: the history logs each call it records, by redacted identifier.",
        "CallScreenError": "An error: the model logs each refusal it makes, with the error's case.",
        "CallScreenFailure": "A value: the model logs the failure it keeps as it happens, at error.",
        "CallHistoryError": "An error: the history logs each file it can't read, with the error's case.",
        "CallHistoryFailure": "A value: the history logs the failure it keeps as it happens, at error.",
        "CallControlPolicy": "Pure decisions: the model logs the actions it allows and refuses.",
        "CallPresentationPolicy": "Pure decisions: the model logs how the call shows and when its end goes.",
        "ConnectionQualityPolicy": "Pure maths: the model logs the quality it settles on.",
        "ParticipantDirectory": "A seam the app implements over its own data: a snapshot read for each person shown.",
        "CallMediaService": "A seam the app implements over its media: the model logs each request and its outcome.",
        "ContactParticipantDirectory": """
            A snapshot of the app's contacts, read for each person shown: a lookup that changes nothing, over names no \
            log may carry. NamusKitContacts' store logs the contacts' changes under "contacts".
            """
    ]

    /// The other kits' types this kit extends, and why the extensions don't log.
    static let silentExtensions: [String: String] = [
        "CallSummary": "Builds an entry from a run of records: pure value code, logged by the history that runs it.",
        "CallSummary.Direction": "Maps a call's direction to the list's: pure value code.",
        "CallSummary.Outcome": "Maps how a call ended to the list's outcome: pure value code.",
        "CallState": "Names a state for the kit's own logs: it writes nothing itself.",
        "CallEndReason": "Names a reason for the kit's own logs: it writes nothing itself.",
        "Call.Direction": "Names a direction for the kit's own logs: it writes nothing itself."
    ]
}
