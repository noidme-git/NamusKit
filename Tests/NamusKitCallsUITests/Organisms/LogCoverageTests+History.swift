import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

// MARK: - The calls list

extension LogCoverageTests {
    @Test("The calls list writes what the person removes at info, and what it follows and shows at debug or warning")
    func historyWork() async throws {
        let app = HistoryHarness(log: log)
        await app.history.start()
        try await app.miss()
        #expect(await eventually { app.history.entries.count == 1 })
        app.history.directory = TestDirectory()
        app.history.remove("nothing")
        let entry = try #require(app.history.entries.first)
        app.history.remove(entry.id)
        try await app.history.removeAll()
        app.history.stop()

        expectEntry(.debug, history, "Following the history")
        expectEntry(.debug, history, "The people's names and pictures changed")
        expectEntry(.warning, history, "No entry shows to remove")
        expectEntry(.info, history, "Removing an entry of 1 calls")
        expectEntry(.info, history, "Clearing the calls list")
        expectEntry(.debug, history, "Stopped following the history")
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
        "CallEnding": "A value: the model logs each call's end as it shows, and NamusKitCalls' history each it records.",
        "CallControl": "A value naming a button: the model logs each action the button leads to.",
        "CallControlItem": "A value: what a button shows, worked out by the control policy for the model.",
        "CallPresentation": "A value: the model logs each change of how the call shows, at notice.",
        "ConnectionQuality": "A value: the model logs each quality that settles, and a weak connection at warning.",
        "ParticipantSummary": "A value the app's directory makes; it holds a name, which no log may carry.",
        "CallParticipant": "A value: the model logs what the app reports about each person, by redacted handle.",
        "WaitingCall": "A value: the model logs each call that starts waiting beside the one shown.",
        "CallScreenError": "An error: the model logs each refusal it makes, with the error's case.",
        "CallScreenFailure": "A value: the model logs the failure it keeps as it happens, at error.",
        "CallControlPolicy": "Pure decisions: the model logs the actions it allows and refuses.",
        "CallPresentationPolicy": "Pure decisions: the model logs how the call shows and when its end goes.",
        "ConnectionQualityPolicy": "Pure maths: the model logs the quality it settles on.",
        "ParticipantDirectory": "A seam the app implements over its own data: a snapshot read for each person shown.",
        "ContactParticipantDirectory": """
            A snapshot of the app's contacts, read for each person shown: a lookup that changes nothing, over names no \
            log may carry. NamusKitContacts' store logs the contacts' changes under "contacts".
            """
    ]

    /// The other kits' types this kit extends, and why the extensions don't log.
    static let silentExtensions: [String: String] = [
        "CallSummary": "Builds an entry from a run of records: pure value code, logged by the calls list that runs it.",
        "CallSummary.Direction": "Maps a call's direction to the list's: pure value code.",
        "CallSummary.Outcome": "Maps how a call ended to the list's outcome: pure value code.",
        "CallState": "Names a state for the kit's own logs: it writes nothing itself.",
        "CallEndReason": "Names a reason for the kit's own logs: it writes nothing itself.",
        "CallRecord": "Says how a recorded call ended, in a calls list's words: pure value code.",
        "AudioOutput": "Names an output for the kit's own logs: it writes nothing itself.",
        "CameraPosition": "Names a camera for the kit's own logs: it writes nothing itself."
    ]
}
