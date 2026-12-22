import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCalls

/// CallKitSystem's rules over a fake system call service, on the test clock: what CallKit's delegate hands it on a
/// device, it answers here the same.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CallKitSystemTests {
    let clock = ManualClock(startDate: testStartDate)
    let service = FakeCallScreenService()
    let system: CallKitSystem
    /// What the system performed, as the center was handed it.
    let performed = Performed()

    init() {
        let clock = clock
        system = CallKitSystem(
            service: service,
            placeholderCallerName: "Placeholder",
            clock: clock,
            now: { clock.date },
            log: .disabled
        )
        let performed = performed
        system.actionHandler = { action in
            performed.actions.append(action)
            return !performed.refused.contains(action)
        }
    }

    /// Rings a call that came in, as the center reports it.
    func ring() -> UUID {
        let call = Call(IncomingCall(id: UUID(), handle: CallHandle("handle")), state: .incomingRinging)
        system.reportIncomingCall(call) { _ in }
        return call.id
    }

    // MARK: Ring

    @Test("A call rings under its handle; an update shows its name and video, and leaves the handle as it is")
    func onlyTheRingCarriesTheHandle() {
        let incoming = IncomingCall(id: UUID(), handle: CallHandle("handle"), displayName: "Name", hasVideo: true)
        let call = Call(incoming, state: .incomingRinging)
        let screen = CallScreen(displayName: "Name", hasVideo: true)
        system.reportIncomingCall(call) { _ in }
        #expect(service.records == [.reportedIncoming(call.id, CallHandle("handle"), screen)])

        service.observedCalls = [.init(id: call.id, hasEnded: false, isOnHold: false)]
        system.reportUpdated(call)
        #expect(service.records.last == .reportedUpdated(call.id, screen))
    }

    // MARK: Answer

    @Test("The system's Accept is held until the call connects, then let go with the date it connected")
    func acceptHeldUntilConnected() {
        let id = ring()
        let answer = FakeCallScreenAction(timeoutDate: testStartDate + 30)

        system.performAnswer(id, answer: answer)
        #expect(performed.actions == [.answer(id)])
        #expect(answer.answers.isEmpty)

        let connected = testStartDate + 3
        system.reportConnected(id, at: connected)
        #expect(answer.answers == [.fulfilledConnected(connected)])
    }

    @Test("An Accept whose call doesn't connect is let go on the clock, shortly before CallKit's limit")
    func acceptLetGoBeforeTheLimit() async {
        let id = ring()
        let answer = FakeCallScreenAction(timeoutDate: testStartDate + 30)

        system.performAnswer(id, answer: answer)
        await clock.waitForSleepers(count: 1)
        let wait = HeldAnswers<HeldAnswer>.wait(until: answer.timeoutDate, now: testStartDate)
        #expect(clock.nextDeadline == clock.now.advanced(by: wait))

        clock.advance(by: wait)
        #expect(await eventually { answer.answers == [.fulfilledConnected(testStartDate + 25)] })
        system.reportConnected(id, at: testStartDate + 26)
        #expect(answer.answers.count == 1)
    }

    @Test("An Accept for a call that connected already is let go at once, with the date it connected")
    func acceptAfterConnecting() {
        let id = ring()
        let connected = testStartDate + 2
        system.reportConnected(id, at: connected)
        let answer = FakeCallScreenAction(timeoutDate: testStartDate + 30)

        system.performAnswer(id, answer: answer)
        #expect(answer.answers == [.fulfilledConnected(connected)])
        #expect(clock.sleeperCount == 0)
    }

    @Test("An Accept the app refuses fails; a call that ends fails its held Accept")
    func acceptRefusedOrEnded() {
        let refused = ring()
        performed.refused = [.answer(refused)]
        let refusedAnswer = FakeCallScreenAction()
        system.performAnswer(refused, answer: refusedAnswer)
        #expect(refusedAnswer.answers == [.failed])

        let ended = ring()
        let answer = FakeCallScreenAction()
        system.performAnswer(ended, answer: answer)
        system.reportEnded(ended, reason: .remoteHungUp, at: testStartDate)
        #expect(answer.answers == [.failed])
        #expect(service.records.last == .reportedEnded(ended, testStartDate, .remoteEnded))
    }

    @Test("A timed-out Accept is dropped, neither fulfilled nor failed")
    func acceptTimedOut() {
        let id = ring()
        let answer = FakeCallScreenAction()
        system.performAnswer(id, answer: answer)

        system.actionTimedOut("CXAnswerCallAction", answerOf: id)
        system.reportConnected(id, at: testStartDate)
        #expect(answer.answers.isEmpty)
    }

    // MARK: Start

    @Test("The system's start of the app's call is fulfilled, and names the call as the app does")
    func start() {
        let call = Call(direction: .outgoing, handle: CallHandle("handle"), displayName: "Name", hasVideo: true)
        system.request(.start(call)) { _ in }
        let action = FakeCallScreenAction()

        system.performStart(call.id, action: action)
        #expect(performed.actions == [.start(call.id)])
        #expect(action.answers == [.fulfilled])
        #expect(service.records.last == .reportedUpdated(call.id, CallScreen(displayName: "Name", hasVideo: true)))
        system.reportConnecting(call.id)
        #expect(service.records.last == .reportedConnecting(call.id))
    }

    @Test("A start the app refuses, or of a call it isn't making, fails and is forgotten")
    func startRefused() {
        let call = Call(direction: .outgoing, handle: CallHandle("handle"))
        system.request(.start(call)) { _ in }
        performed.refused = [.start(call.id)]
        let refused = FakeCallScreenAction()
        system.performStart(call.id, action: refused)
        #expect(refused.answers == [.failed])
        system.reportConnecting(call.id)
        #expect(!service.records.contains(.reportedConnecting(call.id)))

        let unknown = FakeCallScreenAction()
        system.performStart(UUID(), action: unknown)
        #expect(unknown.answers == [.failed])
    }

    @Test("A refused transaction is read by the system's domain")
    func refusedTransaction() {
        service.requestError = NSError(domain: FakeCallScreenService.requestDomain, code: 7)
        let result = Answered()
        system.request(.end(UUID())) { result.value = $0 }
        #expect(result.failure == .busy)
    }

    @Test("A call the system won't ring for a Focus fails as filtered, and is forgotten")
    func ringFiltered() {
        service.incomingError = NSError(domain: FakeCallScreenService.incomingDomain, code: 3)
        let result = Answered()
        let call = Call(IncomingCall(id: UUID(), handle: CallHandle("handle")), state: .incomingRinging)
        system.reportIncomingCall(call) { result.value = $0 }
        #expect(result.failure == .filteredByFocus)
        #expect(system.appCalls.isEmpty)
    }

    // MARK: Hold

    @Test("A call the system held for a phone call comes off hold on the clock, once the phone call ends")
    func heldForAPhoneCall() async {
        let id = ring()
        let phoneCall = UUID()
        service.observedCalls = [
            .init(id: id, hasEnded: false, isOnHold: false),
            .init(id: phoneCall, hasEnded: false, isOnHold: false)
        ]
        let hold = FakeCallScreenAction()
        system.performSetHeld(id, isOnHold: true, action: hold)
        #expect(hold.answers == [.fulfilled])
        #expect(system.systemHeldCalls == [id])

        service.observedCalls = [
            .init(id: id, hasEnded: false, isOnHold: true),
            .init(id: phoneCall, hasEnded: true, isOnHold: false)
        ]
        system.observedCallChanged(phoneCall, hasEnded: true)
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline == clock.now.advanced(by: CallKitSystem.resumeDelay))
        clock.advance(by: CallKitSystem.resumeDelay)
        #expect(await eventually { service.records.contains(.requested(.setHeld(id, isOnHold: false))) })
    }

    @Test("A hold for the app's own other call stays, and a hold the app refuses fails")
    func heldForTheAppsCall() {
        let first = ring()
        let second = ring()
        service.observedCalls = [
            .init(id: first, hasEnded: false, isOnHold: false),
            .init(id: second, hasEnded: false, isOnHold: false)
        ]
        system.performSetHeld(first, isOnHold: true, action: FakeCallScreenAction())
        #expect(system.systemHeldCalls.isEmpty)

        performed.refused = [.setMuted(first, isMuted: true), .setHeld(second, isOnHold: true)]
        let refusedHold = FakeCallScreenAction()
        system.performSetHeld(second, isOnHold: true, action: refusedHold)
        #expect(refusedHold.answers == [.failed])
        let refusedMute = FakeCallScreenAction()
        system.performSetMuted(first, isMuted: true, action: refusedMute)
        #expect(refusedMute.answers == [.failed])
    }

    // MARK: Recents and reset

    @Test("A call reported only to end is kept out of the recent calls while it's up")
    func discardedCall() {
        let result = Answered()
        system.reportDiscardedCall { result.value = .success(()) }

        #expect(result.value != nil)
        guard case .reportedIncoming(let id, let handle, let screen) = service.records.dropFirst().first else {
            Issue.record("No call rang after the recent calls were turned off: \(service.records)")
            return
        }
        #expect(handle == CallHandle(id.uuidString))
        #expect(screen == CallScreen(displayName: "Placeholder"))
        #expect(service.records == [
            .setRecents(false),
            .reportedIncoming(id, handle, screen),
            .reportedEnded(id, nil, .failed),
            .setRecents(true)
        ])
    }

    @Test("A reset drops every held Accept unanswered, forgets every call, and is handed on")
    func reset() {
        let id = ring()
        let answer = FakeCallScreenAction()
        system.performAnswer(id, answer: answer)

        system.systemDidReset()
        #expect(performed.actions.last == .reset)
        #expect(system.appCalls.isEmpty)
        system.reportConnected(id, at: testStartDate)
        #expect(answer.answers.isEmpty)
    }

    @Test("Ending a call forgets it and hands the end on")
    func end() {
        let id = ring()
        let action = FakeCallScreenAction()
        system.performEnd(id, action: action)
        #expect(action.answers == [.fulfilled])
        #expect(performed.actions == [.end(id)])
        #expect(system.appCalls.isEmpty)
    }
}

/// What the system performed, and which actions the app refuses.
@MainActor
final class Performed {
    var actions: [CallSystemAction] = []
    var refused: Set<CallSystemAction> = []
}

/// What a report or request answered, once it did.
@MainActor
final class Answered {
    var value: Result<Void, CallError>?

    /// Why it failed, or nil.
    var failure: CallError? {
        if case .failure(let error)? = value { error } else { nil }
    }
}
