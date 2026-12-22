import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitTesting
import Testing
@testable import NamusKitCalls

/// Every operation in this kit that changes a call, asks or answers the system's call screen, starts or stops media,
/// times out, or takes a VoIP push writes to the log it's given: at the level docs/KITS.md sets, under its type's
/// category, and never with a handle, a name, a push token or a call's identifier in the clear.
///
/// The tests call people "zebra" and check that no message shows that word or a run of hex digits as long as part of
/// an identifier or a token. They drive ``CallCenter`` with the fake system and media engine, ``InAppCallSystem`` and
/// ``VoIPPushReceiver``, so they sit with the organisms. ``CallKitSystem``'s lines are checked over a fake system call
/// service. ``PushKitSource`` talks to PushKit, which runs only on an iOS device: its lines are checked there, and here
/// only that its source sets the category ``LogCoverage`` gives it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = ManualClock(startDate: testStartDate)
    let system = FakeCallSystem()
    let media = FakeMediaEngine()
    let handle = CallHandle("zebra-handle")

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func makeCenter(policy: CallCenter.Policy = .standard, system: (any CallSystem)? = nil) -> CallCenter {
        let clock = clock
        return CallCenter(
            system: system ?? self.system,
            media: media,
            policy: policy,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    func incoming(hasVideo: Bool = false) -> IncomingCall {
        IncomingCall(id: UUID(), handle: handle, displayName: "Zebra Caller", hasVideo: hasVideo)
    }
}

// MARK: - What the person does

extension LogCoverageTests {
    @Test func anOutgoingCallLogsEachActionAndStep() async throws {
        let center = makeCenter()
        let id = UUID()
        _ = try await center.startCall(id: id, to: handle, displayName: "Zebra Caller", hasVideo: true)
        center.reportAnswered(id)
        center.reportConnected(id)
        try center.setMuted(true, for: id)
        try center.setMuted(true, for: id)
        try center.setHeld(true, for: id)
        try center.setHeld(true, for: id)
        try center.setHeld(false, for: id)
        try center.setVideo(false, for: id)
        try center.setVideo(false, for: id)
        try center.setDisplayName("Zebra Renamed", for: id)
        center.reportConnectionLost(id)
        try center.end(id)
        #expect(throws: CallError.callEnded) { try center.end(id) }
        center.reportAnswered(id)
        center.reportEnded(id, reason: .remoteHungUp)
        await center.waitUntilIdle()

        let call = token(id)
        let category = "calls"
        expectEntry(.info, category, "Starting call \(call), video true")
        expectEntry(.debug, category, "Call \(call): idle to outgoingRinging on dialed")
        expectEntry(.debug, category, "Call \(call) has 60.0 seconds while outgoingRinging")
        expectEntry(.debug, category, "Asking the system to start call \(call)")
        expectEntry(.debug, category, "The system did start call \(call)")
        expectEntry(.debug, category, "Starting the media of call \(call)")
        expectEntry(.info, category, "The other side answered call \(call)")
        expectEntry(.info, category, "The media of call \(call) is through: connected")
        expectEntry(.info, category, "Muted call \(call)")
        expectEntry(.debug, category, "Call \(call) is muted already")
        expectEntry(.info, category, "Put call \(call) on hold")
        expectEntry(.debug, category, "The media of call \(call) held: true")
        expectEntry(.debug, category, "Call \(call) is held already: hold does nothing")
        expectEntry(.info, category, "Took call \(call) off hold")
        expectEntry(.info, category, "Call \(call) is a voice call")
        expectEntry(.debug, category, "Call \(call) shows that already: nothing changed")
        expectEntry(.info, category, "Changed the name call \(call) shows")
        expectEntry(.warning, category, "Call \(call) lost its media: reconnecting")
        expectEntry(.info, category, "Ending call \(call)")
        expectEntry(.info, category, "Call \(call) ended: hungUp")
        expectEntry(.debug, category, "Stopping the media of call \(call)")
        expectEntry(.warning, category, "Couldn't end call \(call): CallError.callEnded")
        expectEntry(.debug, category, "Call \(call) isn't live: remoteAnswered ignored")
        expectEntry(.debug, category, "Call \(call) isn't live: its end elsewhere, remoteHungUp, changes nothing")
        expectNothingPersonal()
    }

    @Test func anIncomingCallLogsItsArrivalAnswerAndLateCopies() async throws {
        let center = makeCenter()
        let incoming = incoming()
        _ = try await center.reportIncomingCall(incoming)
        _ = try await center.reportIncomingCall(incoming)
        try center.answer(incoming.id)
        #expect(throws: CallError.invalidTransition(from: .connecting, event: .answered)) {
            try center.answer(incoming.id)
        }
        center.reportEnded(incoming.id, reason: .remoteHungUp)
        await #expect(throws: CallError.callEnded) { try await center.reportIncomingCall(incoming) }

        let call = token(incoming.id)
        let category = "calls"
        expectEntry(.info, category, "Call \(call) came in, video false")
        expectEntry(.debug, category, "Call \(call): idle to incomingRinging on received")
        expectEntry(.debug, category, "Preparing the media of call \(call)")
        expectEntry(.debug, category, "Call \(call) came in again: it's here already, as it is")
        expectEntry(.info, category, "Answered call \(call)")
        expectEntry(.debug, category, "Call \(call) is connecting: answered ignored")
        expectEntry(
            .warning,
            category,
            "Couldn't answer call \(call): CallError.invalidTransition connecting answered"
        )
        expectEntry(.info, category, "Call \(call) ended elsewhere: remoteHungUp")
        expectEntry(.info, category, "Call \(call) ended: remoteHungUp")
        expectEntry(.debug, category, "A late copy of call \(call), which ended: CallError.callEnded")
        expectNothingPersonal()
    }

    @Test func aStreamAndAPolicyChangeAreLogged() async {
        let center = makeCenter()
        _ = center.updates()
        #expect(await eventually { sink.entries.contains { $0.message == "A stream of call updates ended: 0 open" } })
        center.policy = CallCenter.Policy(callWaiting: .holdActiveCall)
        center.policy = CallCenter.Policy(callWaiting: .holdActiveCall)

        expectEntry(.debug, "calls", "Started a stream of call updates: 1 open")
        expectEntry(.notice, "calls", """
            The call policy changed: rings 60.0 seconds out and 45.0 seconds in, connects in 45.0 seconds, \
            reconnects in 30.0 seconds, call waiting holdActiveCall
            """)
        #expect(sink.entries.filter { $0.level == .notice }.count == 1)
        expectNothingPersonal()
    }
}

// MARK: - Several calls

extension LogCoverageTests {
    @Test func aCallTurnedDownWhileBusyIsLogged() async throws {
        let center = makeCenter()
        let first = try await center.startCall(to: handle)
        let second = incoming()
        await #expect(throws: CallError.busy) { try await center.reportIncomingCall(second) }
        let third = UUID()
        await #expect(throws: CallError.busy) { try await center.startCall(id: third, to: handle) }
        await #expect(throws: CallError.callAlreadyExists) { try await center.startCall(id: first.id, to: handle) }

        let category = "calls"
        expectEntry(.notice, category, "Call \(token(second.id)) turned away: busy in another")
        expectEntry(.warning, category, "Didn't start call \(token(third)): busy in another")
        expectEntry(
            .warning,
            category,
            "Didn't start call \(token(first.id)): one with its identifier exists already"
        )
        expectNothingPersonal()
    }

    @Test func callWaitingLogsWhatItHoldsAndEnds() async throws {
        let holding = makeCenter(policy: CallCenter.Policy(callWaiting: .holdActiveCall))
        let first = incoming()
        _ = try await holding.reportIncomingCall(first)
        try holding.answer(first.id)
        holding.reportConnected(first.id)
        let second = try await holding.startCall(to: handle)
        try holding.setHeld(false, for: first.id)

        let ending = makeCenter(policy: CallCenter.Policy(callWaiting: .endActiveCall))
        let active = try await ending.startCall(to: handle)
        ending.reportAnswered(active.id)
        ending.reportConnected(active.id)
        let waiting = incoming()
        _ = try await ending.reportIncomingCall(waiting)
        try ending.answer(waiting.id)

        let category = "calls"
        expectEntry(.info, category, "Put call \(token(first.id)) on hold for call \(token(second.id))")
        expectEntry(
            .notice,
            category,
            "Call \(token(second.id)) can't be held yet: ended for call \(token(first.id))"
        )
        expectEntry(.info, category, "Ending call \(token(active.id)) for call \(token(waiting.id))")
        expectNothingPersonal()
    }
}

// MARK: - The system and the media

extension LogCoverageTests {
    @Test func whatTheSystemAndTheMediaRefuseIsLoggedAtItsLevel() async throws {
        let center = makeCenter()
        let refused = UUID()
        system.startError = .systemRefused(code: 9)
        await #expect(throws: CallError.systemRefused(code: 9)) { try await center.startCall(id: refused, to: handle) }
        system.startError = nil
        let silenced = incoming()
        system.incomingResult = .failure(.filteredByFocus)
        await #expect(throws: CallError.filteredByFocus) { try await center.reportIncomingCall(silenced) }
        let unshown = incoming()
        system.incomingResult = .failure(.systemRefused(code: 3))
        await #expect(throws: CallError.systemRefused(code: 3)) { try await center.reportIncomingCall(unshown) }
        system.incomingResult = .success(())
        media.failsStart = true
        let failing = try await center.startCall(to: handle)
        await center.waitUntilIdle()

        let category = "calls"
        expectEntry(.error, category, "The system didn't start call \(token(refused)): CallError.systemRefused 9")
        // The start's own failure is the warning or error; the request it went through notes the refusal only.
        expectEntry(.debug, category, "The system refused to start call \(token(refused)): CallError.systemRefused 9")
        #expect(sink.entries.filter { $0.level >= .warning && $0.message.contains(token(refused)) }.count == 1)
        expectEntry(.debug, category, "The system didn't ring call \(token(silenced.id)): CallError.filteredByFocus")
        expectEntry(.info, category, "Call \(token(silenced.id)) ended: silenced")
        expectEntry(.error, category, "The system didn't ring call \(token(unshown.id)): CallError.systemRefused 3")
        expectEntry(.error, category, "The media of call \(token(failing.id)) didn't start")
        expectNothingPersonal()
    }

    @Test func timeLimitsThatRunOutAreLoggedByWhatTheyMean() async throws {
        let center = makeCenter()
        let unanswered = try await center.startCall(to: handle)
        var updates = center.updates()
        clock.advance(by: .seconds(60))
        _ = await firstUpdate(in: updates) { $0.id == unanswered.id && !$0.state.isLive }

        let connecting = incoming()
        _ = try await center.reportIncomingCall(connecting)
        try center.answer(connecting.id)
        updates = center.updates()
        clock.advance(by: .seconds(45))
        _ = await firstUpdate(in: updates) { $0.id == connecting.id && !$0.state.isLive }

        let category = "calls"
        expectEntry(.debug, category, "Call \(token(unanswered.id)) ran out of time: unanswered")
        expectEntry(.info, category, "Call \(token(unanswered.id)) ended: unanswered")
        expectEntry(.error, category, "Call \(token(connecting.id)) ran out of time: couldNotConnect")
        expectNothingPersonal()
    }

    @Test func whatTheSystemPerformsIsLogged() async throws {
        let center = makeCenter()
        let ringing = incoming()
        _ = try await center.reportIncomingCall(ringing)
        let id = ringing.id
        _ = system.perform(.answer(id))
        _ = system.perform(.answer(id))
        _ = system.perform(.setMuted(id, isMuted: true))
        center.reportConnected(id)
        _ = system.perform(.setHeld(id, isOnHold: true))
        _ = system.perform(.setHeld(id, isOnHold: true))
        _ = system.perform(.activateAudio)
        _ = system.perform(.end(id))
        _ = system.perform(.end(id))
        let stranger = UUID()
        _ = system.perform(.start(stranger))
        let other = try await center.startCall(to: handle)
        _ = system.perform(.reset)
        await center.waitUntilIdle()

        let call = token(id)
        let category = "calls"
        expectEntry(.debug, category, "The system performs answer for call \(call)")
        expectEntry(.info, category, "The person answered call \(call) on the system's screen")
        expectEntry(.debug, category, "Call \(call) is answered already: the system follows")
        expectEntry(.info, category, "Muted call \(call) on the system's screen")
        expectEntry(.info, category, "The system held call \(call)")
        expectEntry(.debug, category, "Call \(call) is held already: the system follows")
        expectEntry(.debug, category, "The system performs activateAudio")
        expectEntry(.debug, category, "Call audio starts, as the system's audio session says")
        expectEntry(.info, category, "The person ended call \(call) on the system's screen")
        expectEntry(.debug, category, "Call \(call) ended already: the system follows")
        expectEntry(.warning, category, "Refused the system's start of call \(token(stranger))")
        expectEntry(.warning, category, "The system's call service reset: every call ends")
        expectEntry(.info, category, "Call \(token(other.id)) ended: failed")
        expectNothingPersonal()
    }

    @Test func theInAppSystemLogsWhatItIsToldAndTheAudio() async throws {
        let inApp = InAppCallSystem(log: log)
        let center = makeCenter(system: inApp)
        let call = try await center.startCall(to: handle)
        try center.end(call.id)
        let ringing = incoming()
        _ = try await center.reportIncomingCall(ringing)
        center.reportEnded(ringing.id, reason: .remoteHungUp)
        await center.waitUntilIdle()
        await withCheckedContinuation { continuation in
            center.receivePushedEnd(of: UUID(), reason: .remoteHungUp) { continuation.resume() }
        }

        let category = "calls.in-app"
        expectEntry(.debug, category, "Did start call \(token(call.id)) at once")
        expectEntry(.debug, category, "Audio on, for call \(token(call.id)), the first under way")
        expectEntry(.debug, category, "Did end call \(token(call.id)) at once")
        expectEntry(.debug, category, "Audio off: call \(token(call.id)) was the last under way")
        expectEntry(.debug, category, "Call \(token(ringing.id)) rings in the app's own screens")
        expectEntry(.debug, category, "Call \(token(ringing.id)) ended elsewhere: remoteHungUp")
        expectEntry(.debug, category, "A call that ends at once: without a call screen, there's nothing to report")
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitCalls")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /calls(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every type that logs sets, in its sources, the category the table gives it")
    func everyCategoryIsTheOneItsSourcesSet() throws {
        for (type, category) in LogCoverage.categories {
            let source = try #require(try PublicTypes.sourceText(declaring: type, inKit: "NamusKitCalls"), "\(type)")
            #expect(source.contains("log.category = \"\(category)\""), "\(type) doesn't write under \(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "CallCenter": "calls",
        "CallHistoryStore": "calls.history",
        "CallKitSystem": "calls.callkit",
        "InAppCallSystem": "calls.in-app",
        "PushKitSource": "calls.pushkit",
        "VoIPPushReceiver": "calls.voip-push"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Call": "A value whose handle and name are personal: the center logs a call by its identifier, redacted.",
        "CallHandle": "A value that is personal: never logged.",
        "IncomingCall": "A value: the center logs a call that came in by its identifier, redacted, and its video.",
        "CallState": "A value: the center logs each state by its name.",
        "CallEvent": "A value: the center logs each event by its name.",
        "CallEndReason": "A value: the center logs it by its name.",
        "CallError": "A value: the error this kit throws, which the center logs by its case at its own level.",
        "CallStateMachine": "Pure state rules, which throw a transition they refuse for the center to log.",
        "CallSystemAction": "A value: the center logs each action the system performs by its name.",
        "CallSystemRequest": "A value: the center logs each request it makes by its name.",
        "VoIPPush": "A value: the receiver logs what a push asks for.",
        "CallSystem": "A protocol: the seam the center logs its reports and requests through.",
        "CallMediaEngine": "A protocol: the seam the center logs its media commands through.",
        "CallMediaService": "A protocol: the seam a call screen logs the person's media actions through.",
        "AudioOutput": "A value: a call screen logs each output chosen or reported by its kind.",
        "AudioOutputs": "A value: a call screen logs each report of where the sound plays.",
        "CameraPosition": "A value: a call screen logs each switch of cameras.",
        "VoIPPushSource": "A protocol: the seam the receiver logs pushes and tokens through.",
        "CallRecord": "A value: the history logs each call it records, by redacted identifier.",
        "CallHistoryError": "An error: the history logs each file it can't read, with the error's case.",
        "CallHistoryFailure": "A value: the history logs the failure it keeps as it happens, at error."
    ]
}
