import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The call screen: what shows", .timeLimit(.minutes(1)))
struct CallScreenShowingTests {
    @Test("With no call, nothing shows")
    func nothing() async {
        let app = await Harness()
        #expect(app.model.presentation == .hidden)
        #expect(app.model.call == nil)
        #expect(app.model.status == nil)
        #expect(app.model.controls.isEmpty)
        #expect(app.model.participants.isEmpty)
        #expect(app.model.waitingCall == nil)
        #expect(app.model.connectionQuality == nil)
    }

    @Test("A call this device makes shows full screen, calling, then ringing once the other side says so")
    func outgoing() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        #expect(app.model.presentation == .fullScreen)
        #expect(app.model.status == .calling)
        #expect(app.model.participants.map(\.name) == ["Zebra Sam"])
        #expect(app.model.participants.first?.colorSeed == "seed-zebra-sam")
        #expect(app.model.participants.first?.isJoined == false)
        #expect(app.model.controls.map(\.control) == [.speaker, .camera, .mute, .end])
        #expect(app.model.controls.first { $0.control == .camera }?.isEnabled == false)
        app.model.reportRinging(call.id)
        #expect(app.model.status == .ringing)
    }

    @Test("Ringing reported for a call that isn't ringing out changes nothing")
    func ringingIgnored() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportRinging(call.id)
        app.model.reportRinging(UUID())
        #expect(app.model.status == .connected(since: at(0)))
    }

    @Test("Answered and through, the call shows its running time and the person as joined")
    func connects() async throws {
        let app = await Harness()
        let call = try await app.dial()
        app.center.reportAnswered(call.id)
        #expect(await app.waitUntilShown(call.id, .connecting))
        #expect(app.model.status == .connecting)
        app.clock.advance(by: .seconds(2))
        app.center.reportConnected(call.id)
        #expect(await app.waitUntilShown(call.id, .connected))
        #expect(app.model.status == .connected(since: at(2)))
        #expect(app.model.status?.connectedDate == at(2))
        #expect(app.model.participants.first?.isJoined == true)
        #expect(app.model.controls.first { $0.control == .camera }?.isEnabled == true)
    }

    @Test("A call connecting longer than the policy's wait says it's still connecting")
    func stillConnecting() async throws {
        let app = await Harness()
        let call = try await app.dial()
        app.center.reportAnswered(call.id)
        #expect(await app.waitUntilShown(call.id, .connecting))
        app.clock.advance(by: .seconds(7))
        await settle()
        #expect(app.model.status == .connecting)
        app.clock.advance(by: .seconds(1))
        #expect(await eventually { app.model.status == .stillConnecting })
        app.center.reportConnected(call.id)
        #expect(await eventually { app.model.status == .connected(since: at(8)) })
    }

    @Test("A call ringing here takes the screen, with decline and answer")
    func incoming() async throws {
        let app = await Harness()
        let call = try await app.ring(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        #expect(app.model.presentation == .fullScreen)
        #expect(app.model.status == .incoming(hasVideo: true))
        #expect(app.model.controls.map(\.control) == [.decline, .answer])
        #expect(app.model.participants.map(\.name) == ["Zebra Ana"])
    }

    @Test("A call ringing on the system's screen shows in the app only once it's answered")
    func ringsOnSystemScreen() async throws {
        let app = await Harness(presentationPolicy: CallPresentationPolicy(ringsOnSystemScreen: true))
        let call = try await app.ring()
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        #expect(app.model.presentation == .hidden)
        try app.center.answer(call.id)
        #expect(await app.waitUntilShown(call.id, .connecting))
        #expect(app.model.presentation == .fullScreen)
    }

    @Test("Someone the directory doesn't know shows as unknown, with the name their call carries apart, cleaned")
    func claimedName() async throws {
        let app = await Harness()
        let call = try await app.ring(stranger, displayName: "Zebra \u{202E}Claims")
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        let shown = try #require(app.model.participants.first)
        #expect(shown.name == Words.unknownName)
        #expect(shown.isKnown == false)
        #expect(shown.claimedName == "Zebra Claims")
        #expect(shown.colorSeed == stranger.value)
    }

    @Test("A stranger calling as a contact's name doesn't pass for the contact, on the screen or waiting beside it")
    func impostor() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall(sam)
        #expect(await app.waitUntilShown(first.id, .connected))
        #expect(app.model.participants.first?.isKnown == true)
        let impostor = try await app.ring(stranger, displayName: "Zebra Sam")
        let waiting = await eventually { app.model.waitingCall?.id == impostor.id }
        #expect(waiting)
        let participant = try #require(app.model.waitingCall?.participant)
        #expect(participant.isKnown == false)
        #expect(participant.name != "Zebra Sam")
        #expect(participant.claimedName == "Zebra Sam")
    }

    @Test("Someone unknown who gave no name shows as Unknown")
    func unknownName() async throws {
        let app = await Harness()
        let call = try await app.ring(stranger)
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        #expect(app.model.participants.first?.name == Words.unknownName)
    }

    @Test("A new directory renames the people at once")
    func directoryChange() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.directory = TestDirectory(names: [sam: "Zebra Samuel"])
        #expect(app.model.participants.first?.name == "Zebra Samuel")
    }

    @Test("A call that loses its connection is reconnecting; one on hold says so, and its camera waits")
    func reconnectingAndHeld() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.center.reportConnectionLost(call.id)
        #expect(await eventually { app.model.status == .reconnecting })
        app.center.reportConnected(call.id)
        try app.center.setHeld(true, for: call.id)
        #expect(await eventually { app.model.status == .onHold })
        #expect(app.model.controls.first { $0.control == .camera }?.isEnabled == false)
        #expect(app.model.presentation == .fullScreen)
    }

    @Test("A model started during a call shows it at once; starting it again changes nothing")
    func startsDuringACall() async throws {
        let app = await Harness(startsModel: false)
        let call = try await app.connectedCall()
        #expect(app.model.presentation == .hidden)
        await app.model.start()
        #expect(app.model.call?.id == call.id)
        #expect(app.model.status == .connected(since: at(0)))
        #expect(app.model.presentation == .fullScreen)
        await app.model.start()
        #expect(app.model.call?.id == call.id)
    }

    @Test("A stopped model follows no more changes, until it starts again")
    func stopAndStart() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.stop()
        app.center.reportAnswered(call.id)
        await settle()
        #expect(app.model.call?.state == .outgoingRinging)
        await app.model.start()
        #expect(app.model.call?.state == .connecting)
        #expect(app.model.status == .connecting)
    }

    @Test("A change already on its way as the model stops doesn't show")
    func changeOnItsWayAsItStops() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.stop()
        // Starting again makes a new follow, which gets no turn until the test awaits: the answer waits in its
        // stream as the model stops, and only then would the follow see it.
        await app.model.start()
        app.center.reportAnswered(call.id)
        app.model.stop()
        await settle()
        #expect(app.model.call?.state == .outgoingRinging)
        #expect(app.model.status == .calling)
    }
}

@MainActor
@Suite("The call screen: a second call", .timeLimit(.minutes(1)))
struct CallScreenWaitingTests {
    @Test("A call ringing during another waits beside it; answering it holds the other, which waits; swapping switches")
    func answerAndSwap() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        let second = try await app.ring()
        #expect(await eventually { app.model.waitingCall?.id == second.id })
        #expect(app.model.call?.id == first.id)
        #expect(app.model.waitingCall?.isRinging == true)
        #expect(app.model.waitingCall?.status == .incoming(hasVideo: false))
        #expect(app.model.waitingCall?.participant.name == "Zebra Ana")

        await app.model.answer()
        #expect(await eventually { app.model.call?.id == second.id && app.model.waitingCall?.id == first.id })
        #expect(app.model.waitingCall?.status == .onHold)
        #expect(app.model.waitingCall?.isRinging == false)

        app.model.swapCalls()
        #expect(await eventually { app.model.call?.id == first.id && app.model.waitingCall?.id == second.id })
        #expect(app.model.status == .connected(since: at(0)))
        #expect(app.model.waitingCall?.status == .onHold)
    }

    @Test("Declining a call waiting beside another ends only it, with no end shown")
    func declineWaiting() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        let second = try await app.ring()
        #expect(await eventually { app.model.waitingCall?.id == second.id })
        app.model.decline()
        #expect(await eventually { app.model.waitingCall == nil })
        #expect(app.model.call?.id == first.id)
        #expect(app.model.status == .connected(since: at(0)))
        #expect(app.center.calls.map(\.id) == [first.id])
    }

    @Test("Swapping with no call on hold does nothing")
    func swapWithoutHeld() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        app.model.swapCalls()
        #expect(app.center.call(first.id)?.state == .connected)
        #expect(app.model.failure == nil)
    }

    @Test("A call that starts ringing here takes the screen back from a minimized call")
    func ringingRestores() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        app.model.minimize()
        #expect(app.model.presentation == .bar)
        let second = try await app.ring()
        #expect(await eventually { app.model.waitingCall?.id == second.id })
        #expect(app.model.presentation == .fullScreen)
        #expect(app.model.isMinimized == false)
    }

    @Test("On the system's screen, a call ringing beside a minimized call leaves it minimized")
    func systemRingingKeepsMinimized() async throws {
        let app = await Harness(
            callWaiting: .holdActiveCall,
            presentationPolicy: CallPresentationPolicy(ringsOnSystemScreen: true)
        )
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        app.model.minimize()
        let second = try await app.ring()
        #expect(await eventually { app.model.waitingCall?.id == second.id })
        #expect(app.model.presentation == .bar)
    }
}
