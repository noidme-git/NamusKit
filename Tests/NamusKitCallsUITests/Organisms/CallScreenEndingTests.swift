import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The call screen: a call's end", .timeLimit(.minutes(1)))
struct CallScreenEndingTests {
    @Test("A hang-up shows its end with the call's length, then goes after the policy's second")
    func hangUp() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.clock.advance(by: .seconds(272))
        app.model.end()
        let ending = CallEnding(reason: .hungUp, direction: .outgoing, duration: .seconds(272))
        #expect(await eventually { app.model.status == .ended(ending) })
        #expect(app.model.presentation == .fullScreen)
        #expect(app.model.controls.isEmpty)
        #expect(app.model.call?.id == call.id)
        app.clock.advance(by: .seconds(1))
        #expect(await eventually { app.model.presentation == .hidden })
        #expect(app.model.call == nil)
        #expect(app.model.status == nil)
        #expect(app.model.participants.isEmpty)
    }

    @Test("An end that says why stays until it's closed, offering to close or call again")
    func reasonStays() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.center.reportEnded(call.id, reason: .remoteDeclined)
        let declined = CallEnding(reason: .remoteDeclined, direction: .outgoing)
        #expect(await eventually { app.model.status == .ended(declined) })
        #expect(app.model.controls.map(\.control) == [.close, .callAgain])
        app.clock.advance(by: .seconds(600))
        await settle()
        #expect(app.model.presentation == .fullScreen)
        app.model.close()
        #expect(app.model.presentation == .hidden)
        #expect(app.model.call == nil)
    }

    @Test("Ending from an end that shows closes it")
    func endCloses() async throws {
        let app = await Harness()
        let call = try await app.dial()
        app.center.reportEnded(call.id, reason: .remoteBusy)
        #expect(await eventually { app.model.controls.map(\.control) == [.close, .callAgain] })
        app.model.end()
        #expect(app.model.presentation == .hidden)
    }

    @Test("Calling again from an end calls the same person, as the same kind of call")
    func callAgain() async throws {
        let app = await Harness()
        let call = try await app.dial(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.center.reportEnded(call.id, reason: .remoteBusy)
        #expect(await eventually { app.model.controls.map(\.control) == [.close, .callAgain] })
        await app.model.callAgain()
        let again = try #require(app.center.calls.first)
        #expect(again.id != call.id)
        #expect(again.handle == sam)
        #expect(again.hasVideo)
        #expect(app.model.isCameraOn)
        #expect(await app.waitUntilShown(again.id, .outgoingRinging))
    }

    @Test("Calling again with no end showing does nothing")
    func callAgainWithoutEnd() async {
        let app = await Harness()
        await app.model.callAgain()
        #expect(app.center.calls.isEmpty)
    }

    @Test("A minimized call's end that says why goes from its bar after the policy's time")
    func minimizedReason() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.minimize()
        #expect(app.model.presentation == .bar)
        app.clock.advance(by: .seconds(60))
        #expect(await eventually { app.model.status == .ended(CallEnding(reason: .unanswered, direction: .outgoing)) })
        #expect(app.model.presentation == .bar)
        app.clock.advance(by: .seconds(1))
        await settle()
        #expect(app.model.presentation == .bar)
        app.clock.advance(by: .seconds(1))
        #expect(await eventually { app.model.presentation == .hidden })
        #expect(app.model.isMinimized == false)
    }

    @Test("Restoring a minimized end that says why keeps it until it's closed")
    func restoredReasonStays() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.minimize()
        app.center.reportEnded(call.id, reason: .remoteDeclined)
        #expect(await eventually { app.model.controls.map(\.control) == [.close, .callAgain] })
        app.model.restore()
        #expect(app.model.presentation == .fullScreen)
        app.clock.advance(by: .seconds(10))
        await settle()
        #expect(app.model.presentation == .fullScreen)
    }

    @Test("A call that rang only on the system's screen leaves no end on the app's")
    func systemRingingEnds() async throws {
        let app = await Harness(presentationPolicy: CallPresentationPolicy(ringsOnSystemScreen: true))
        let call = try await app.ring()
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        #expect(await eventually { app.model.call == nil })
        #expect(app.model.presentation == .hidden)
    }

    @Test("A call under way replaces an end that shows")
    func newCallReplacesEnd() async throws {
        let app = await Harness()
        let call = try await app.dial()
        app.center.reportEnded(call.id, reason: .remoteDeclined)
        #expect(await eventually { app.model.controls.map(\.control) == [.close, .callAgain] })
        let incoming = try await app.ring()
        #expect(await app.waitUntilShown(incoming.id, .incomingRinging))
        #expect(app.model.status == .incoming(hasVideo: false))
        #expect(app.model.controls.map(\.control) == [.decline, .answer])
    }

    @Test("When the call shown ends with another on hold, the held one shows, with no end between")
    func endWithHeld() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        let second = try await app.ring()
        #expect(await eventually { app.model.waitingCall?.id == second.id })
        await app.model.answer()
        #expect(await eventually { app.model.call?.id == second.id })
        app.model.end()
        #expect(await eventually { app.model.call?.id == first.id })
        #expect(app.model.status == .onHold)
        #expect(app.model.waitingCall == nil)
        #expect(app.model.presentation == .fullScreen)
    }

    @Test("The camera goes off when the last call ends")
    func cameraOff() async throws {
        let app = await Harness()
        await app.model.startCall(to: sam, hasVideo: true)
        #expect(app.model.isCameraOn)
        let call = try #require(app.center.calls.first)
        app.center.reportEnded(call.id, reason: .remoteDeclined)
        #expect(await eventually { app.model.cameraCallID == nil })
        #expect(app.model.isCameraOn == false)
    }

    @Test("A video call that ends while a voice call waits on hold leaves the camera off in the voice call")
    func cameraBelongsToItsCall() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let voice = try await app.connectedCall(ana)
        #expect(await app.waitUntilShown(voice.id, .connected))
        await app.model.startCall(to: sam, hasVideo: true)
        let video = try #require(app.center.calls.first { $0.handle == sam })
        #expect(await app.waitUntilShown(video.id, .outgoingRinging))
        #expect(app.model.isCameraOn)
        app.center.reportEnded(video.id, reason: .remoteDeclined)
        #expect(await eventually { app.model.cameraCallID == nil })
        try app.center.setHeld(false, for: voice.id)
        #expect(await app.waitUntilShown(voice.id, .connected))
        #expect(app.model.isCameraOn == false)
        #expect(app.model.controls.first { $0.control == .camera }?.isOn == false)
    }

    @Test("Stopping the model closes an end that shows")
    func stopCloses() async throws {
        let app = await Harness()
        let call = try await app.dial()
        app.center.reportEnded(call.id, reason: .remoteDeclined)
        #expect(await eventually { app.model.controls.map(\.control) == [.close, .callAgain] })
        app.model.stop()
        #expect(app.model.presentation == .hidden)
        #expect(app.model.call == nil)
    }
}
