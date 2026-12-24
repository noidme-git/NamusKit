import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCalls

extension LogCoverageTests {
    @Test("CallKitSystem logs a call that rings, its held Accept and its reports, under calls.callkit")
    func callKitSystemLogsACallThatRings() async {
        let service = FakeCallScreenService()
        let system = makeCallKitSystem(service)
        let incoming = Call(IncomingCall(id: UUID(), handle: handle, displayName: "Zebra"), state: .incomingRinging)
        system.reportIncomingCall(incoming) { _ in }
        system.performAnswer(incoming.id, answer: FakeCallScreenAction(timeoutDate: testStartDate + 30))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(25))
        _ = await eventually { sink.entries.contains { $0.message.contains("didn't connect before") } }
        system.reportConnected(incoming.id, at: testStartDate)
        system.reportUpdated(incoming)
        service.observedCalls = [.init(id: incoming.id, hasEnded: false, isOnHold: false)]
        system.reportUpdated(incoming)
        system.actionTimedOut("CXAnswerCallAction", answerOf: incoming.id)
        system.reportEnded(incoming.id, reason: .remoteHungUp, at: testStartDate)

        let category = "calls.callkit"
        let call = token(incoming.id)
        expectEntry(.debug, category, "Reporting call \(call) to CallKit, new: true")
        expectEntry(.debug, category, "CallKit rings call \(call)")
        expectEntry(.debug, category, "Holding the Accept of call \(call) until it connects")
        expectEntry(.notice, category, "Call \(call) didn't connect before CallKit's limit")
        expectEntry(.debug, category, "CallKit doesn't have call \(call): its update isn't reported")
        expectEntry(.debug, category, "Reporting how call \(call) shows to CallKit")
        expectEntry(.warning, category, "CallKit's CXAnswerCallAction timed out")
        expectEntry(.debug, category, "Reporting call \(call) ended to CallKit")
        expectNothingPersonal()
    }

    @Test("CallKitSystem logs the app's requests and what the system performs, under calls.callkit")
    func callKitSystemLogsRequestsAndActions() {
        let service = FakeCallScreenService()
        let system = makeCallKitSystem(service)
        let outgoing = Call(direction: .outgoing, handle: handle, displayName: "Zebra")
        system.request(.start(outgoing)) { _ in }
        system.performStart(outgoing.id, action: FakeCallScreenAction())
        system.performStart(UUID(), action: FakeCallScreenAction())
        system.reportConnecting(outgoing.id)
        system.reportConnected(outgoing.id, at: testStartDate)
        system.reportDiscardedCall {}
        service.requestError = NSError(domain: FakeCallScreenService.requestDomain, code: 4)
        system.request(.end(outgoing.id)) { _ in }
        system.performEnd(outgoing.id, action: FakeCallScreenAction())
        system.systemDidReset()

        let category = "calls.callkit"
        let call = token(outgoing.id)
        expectEntry(.debug, category, "Asking CallKit to start call \(call)")
        expectEntry(.debug, category, "CallKit started call \(call)")
        expectEntry(.warning, category, "which the app isn't making: failed")
        expectEntry(.debug, category, "Call \(call) shows connecting")
        expectEntry(.debug, category, "Call \(call) shows connected")
        expectEntry(.debug, category, "to end it at once")
        expectEntry(.debug, category, "The system's recent calls keep calls: false")
        expectEntry(.debug, category, "CallKit refused a transaction")
        expectEntry(.debug, category, "CallKit ends call \(call)")
        expectEntry(.debug, category, "The system's call service reset")
        expectNothingPersonal()
    }

    /// CallKit's rules over `service`, on the test's clock and log, doing whatever the system performs.
    private func makeCallKitSystem(_ service: FakeCallScreenService) -> CallKitSystem {
        let clock = clock
        let system = CallKitSystem(
            service: service,
            placeholderCallerName: "Zebra",
            clock: clock,
            now: { clock.date },
            log: log
        )
        system.actionHandler = { _ in true }
        return system
    }
}
