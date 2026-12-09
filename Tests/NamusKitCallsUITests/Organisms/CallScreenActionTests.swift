import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The call screen: starting, answering and ending", .timeLimit(.minutes(1)))
struct CallScreenCallActionTests {
    @Test("Starting a call keeps the person's name off the system's screen, unless the policy takes it there")
    func startCallNames() async {
        let quiet = await Harness()
        await quiet.model.startCall(to: sam)
        #expect(quiet.center.calls.first?.displayName == nil)
        #expect(quiet.center.calls.first?.hasVideo == false)
        #expect(await eventually { quiet.model.presentation == .fullScreen })
        #expect(await eventually { quiet.model.participants.first?.name == "Zebra Sam" })

        let named = await Harness(presentationPolicy: CallPresentationPolicy(showsNamesOnSystemScreen: true))
        await named.model.startCall(to: sam)
        #expect(named.center.calls.first?.displayName == "Zebra Sam")
    }

    @Test("A video call turns the camera on as it starts")
    func startVideo() async throws {
        let app = await Harness()
        await app.model.startCall(to: sam, hasVideo: true)
        let call = try #require(app.center.calls.first)
        #expect(call.hasVideo)
        #expect(app.media.requests == [.camera(true, call.id)])
        #expect(app.model.isCameraOn)
        #expect(await eventually { app.model.controls.map(\.control) == [.speaker, .camera, .flipCamera, .mute, .end] })
        #expect(app.model.controls.first { $0.control == .camera }?.isOn == true)
    }

    @Test("A video call in an app without video is refused before it starts")
    func startVideoRefused() async {
        let app = await Harness(controlPolicy: CallControlPolicy(allowsVideo: false))
        await app.model.startCall(to: sam, hasVideo: true)
        #expect(app.center.calls.isEmpty)
        #expect(app.model.failure?.operation == .startCall)
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.camera))
    }

    @Test("A call the center won't start leaves a failure that says why, until it's dismissed")
    func startBusy() async throws {
        let app = await Harness()
        try await app.connectedCall()
        await app.model.startCall(to: ana)
        #expect(app.model.failure?.operation == .startCall)
        #expect(app.model.failure?.error as? CallError == .busy)
        app.model.dismissFailure()
        #expect(app.model.failure == nil)
    }

    @Test("A camera that won't turn on leaves the call ringing, and a failure")
    func startVideoCameraFails() async {
        let app = await Harness()
        app.media.fail(camera: true)
        await app.model.startCall(to: sam, hasVideo: true)
        #expect(app.center.calls.count == 1)
        #expect(app.model.isCameraOn == false)
        #expect(app.model.failure?.operation == .camera)
        #expect(app.model.failure?.error is ScriptedMediaService.Failure)
    }

    @Test("Starting a call brings a minimized screen back")
    func startRestores() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        app.model.minimize()
        await app.model.startCall(to: ana)
        #expect(app.model.isMinimized == false)
        #expect(await eventually { app.model.call?.handle == ana && app.model.presentation == .fullScreen })
    }

    @Test("Answering connects the call ringing here, with the camera for a video call")
    func answer() async throws {
        let app = await Harness()
        let call = try await app.ring(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        await app.model.answer()
        #expect(app.center.call(call.id)?.state == .connecting)
        #expect(app.media.requests == [.camera(true, call.id)])
        #expect(app.model.isCameraOn)
        #expect(await app.waitUntilShown(call.id, .connecting))
    }

    @Test("A video call can be answered with the camera off")
    func answerWithoutCamera() async throws {
        let app = await Harness()
        let call = try await app.ring(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        await app.model.answer(withCamera: false)
        #expect(app.center.call(call.id)?.state == .connecting)
        #expect(app.center.call(call.id)?.hasVideo == true)
        #expect(app.media.requests.isEmpty)
        #expect(app.model.isCameraOn == false)
        #expect(await app.waitUntilShown(call.id, .connecting))
        await app.model.setCameraOn(true)
        #expect(app.model.isCameraOn)
    }

    @Test("Answering a voice call leaves the camera off")
    func answerVoice() async throws {
        let app = await Harness()
        let call = try await app.ring()
        await app.model.answer()
        #expect(app.center.call(call.id)?.state == .connecting)
        #expect(app.media.requests.isEmpty)
        #expect(app.model.isCameraOn == false)
    }

    @Test("Answering or declining with nothing ringing does nothing, and isn't a failure")
    func nothingRinging() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        await app.model.answer()
        app.model.decline()
        #expect(app.model.failure == nil)
        #expect(app.center.call(call.id)?.state == .connected)
    }

    @Test("An action too late for its call isn't a failure; any other is")
    func lateActions() async {
        let app = await Harness()
        app.model.fail(.answer, CallError.callNotFound, call: UUID())
        app.model.fail(.end, CallError.callEnded)
        app.model.fail(.mute, CallError.invalidTransition(from: .connected, event: .answered))
        #expect(app.model.failure == nil)
        app.model.fail(.swapCalls, CallError.systemRefused(code: 9))
        #expect(app.model.failure?.operation == .swapCalls)
    }

    @Test("Declining ends the call ringing here as declined, and its end goes by itself")
    func decline() async throws {
        let app = await Harness()
        let call = try await app.ring()
        app.model.decline()
        #expect(app.center.call(call.id) == nil)
        #expect(await eventually { app.model.status == .ended(CallEnding(reason: .declined, direction: .incoming)) })
        #expect(app.model.controls.isEmpty)
        app.clock.advance(by: .seconds(1))
        #expect(await eventually { app.model.presentation == .hidden })
    }

    @Test("Ending a call still ringing out cancels it")
    func cancel() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.end()
        #expect(await eventually { app.model.status == .ended(CallEnding(reason: .hungUp, direction: .outgoing)) })
        #expect(app.model.controls.isEmpty)
    }

    @Test("Ending with no call does nothing")
    func endNothing() async {
        let app = await Harness()
        app.model.end()
        #expect(app.model.failure == nil)
        #expect(app.model.presentation == .hidden)
    }
}

@MainActor
@Suite("The call screen: microphone, sound and camera", .timeLimit(.minutes(1)))
struct CallScreenMediaActionTests {
    @Test("Mute goes to the center, and shows on its control; doing what's done does nothing")
    func mute() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.setMuted(true)
        #expect(app.center.call(call.id)?.isMuted == true)
        #expect(await eventually { app.model.controls.first { $0.control == .mute }?.isOn == true })
        app.model.setMuted(true)
        #expect(app.center.call(call.id)?.isMuted == true)
        app.model.setMuted(false)
        #expect(app.center.call(call.id)?.isMuted == false)
        #expect(app.model.failure == nil)
    }

    @Test("A call ringing here can't be muted from the screen")
    func muteRefusedWhileRinging() async throws {
        let app = await Harness()
        let call = try await app.ring()
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        app.model.setMuted(true)
        #expect(app.center.call(call.id)?.isMuted == false)
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.mute))
    }

    @Test("The speaker takes the sound, and off it the sound goes back where it was")
    func speaker() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        await app.model.setSpeakerOn(true)
        #expect(app.model.audioRoute == .speaker)
        #expect(app.model.controls.first { $0.control == .speaker }?.isOn == true)
        await app.model.setSpeakerOn(false)
        #expect(app.model.audioRoute == .receiver)
        app.model.reportAudioRoute(.headphones, available: [.receiver, .speaker, .headphones, .bluetooth])
        await app.model.setSpeakerOn(true)
        await app.model.setSpeakerOn(false)
        #expect(app.model.audioRoute == .headphones)
        #expect(app.media.requests == [.route(.speaker), .route(.receiver), .route(.speaker), .route(.headphones)])
    }

    @Test("Off the speaker, a route that went meanwhile gives way to a connected device, then the earpiece")
    func speakerAfterRouteWent() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportAudioRoute(.headphones, available: [.receiver, .speaker, .headphones])
        await app.model.setSpeakerOn(true)
        app.model.reportAudioRoute(.speaker, available: [.receiver, .speaker, .bluetooth])
        await app.model.setSpeakerOn(false)
        #expect(app.model.audioRoute == .bluetooth)
        app.model.reportAudioRoute(.speaker, available: [.receiver, .speaker])
        await app.model.setSpeakerOn(false)
        #expect(app.model.audioRoute == .receiver)
    }

    @Test("Taking the sound off the speaker while it isn't on it does nothing")
    func speakerOffWhenNotOn() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportAudioRoute(.headphones, available: [.receiver, .speaker, .headphones, .bluetooth])
        await app.model.setSpeakerOn(false)
        #expect(app.model.audioRoute == .headphones)
        #expect(app.media.requests.isEmpty)
        #expect(app.model.failure == nil)
    }

    @Test("Off the speaker with nowhere else to go is refused")
    func speakerOnly() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportAudioRoute(.speaker, available: [.speaker])
        await app.model.setSpeakerOn(false)
        #expect(app.model.audioRoute == .speaker)
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.speaker))
    }

    @Test("A route that isn't there is refused; one that fails leaves the sound as it was; the one in use is a no-op")
    func routeFailures() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        await app.model.selectAudioRoute(.car)
        #expect(app.model.failure?.operation == .audioRoute)
        #expect(app.model.failure?.error as? CallScreenError == .routeUnavailable(.car))
        #expect(app.media.requests.isEmpty)
        app.media.fail(route: true)
        await app.model.selectAudioRoute(.speaker)
        #expect(app.model.audioRoute == .receiver)
        #expect(app.model.failure?.error is ScriptedMediaService.Failure)
        await app.model.selectAudioRoute(.receiver)
        #expect(app.media.requests == [.route(.speaker)])
    }

    @Test("The sound's route can't be chosen with no call")
    func routeWithoutCall() async {
        let app = await Harness()
        await app.model.selectAudioRoute(.speaker)
        #expect(app.media.requests.isEmpty)
        #expect(app.model.audioRoute == .receiver)
    }

    @Test("Turning the camera on in a voice call waits until it's through, then makes it a video call")
    func cameraInVoiceCall() async throws {
        let app = await Harness()
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        await app.model.setCameraOn(true)
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.camera))
        #expect(app.media.requests.isEmpty)
        app.model.dismissFailure()
        app.center.reportAnswered(call.id)
        app.center.reportConnected(call.id)
        #expect(await app.waitUntilShown(call.id, .connected))
        await app.model.setCameraOn(true)
        #expect(app.model.isCameraOn)
        #expect(app.center.call(call.id)?.hasVideo == true)
        await app.model.setCameraOn(true)
        await app.model.setCameraOn(false)
        #expect(app.model.isCameraOn == false)
        #expect(app.center.call(call.id)?.hasVideo == true)
        #expect(app.media.requests == [.camera(true, call.id), .camera(false, call.id)])
        #expect(app.model.failure == nil)
    }

    @Test("A camera that fails stays as it was, with a failure")
    func cameraFails() async throws {
        let app = await Harness()
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.media.fail(camera: true)
        await app.model.setCameraOn(true)
        #expect(app.model.isCameraOn == false)
        #expect(app.model.failure?.operation == .camera)
    }

    @Test("Flipping switches cameras once the camera is on, and stays put when it fails")
    func flip() async throws {
        let app = await Harness()
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        await app.model.flipCamera()
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.flipCamera))
        await app.model.setCameraOn(true)
        await app.model.flipCamera()
        #expect(app.model.cameraPosition == .back)
        await app.model.flipCamera()
        #expect(app.model.cameraPosition == .front)
        app.media.fail(selectCamera: true)
        await app.model.flipCamera()
        #expect(app.model.cameraPosition == .front)
        #expect(app.model.failure?.operation == .flipCamera)
        #expect(app.media.requests.filter { if case .selectCamera = $0 { true } else { false } }
            == [.selectCamera(.back), .selectCamera(.front), .selectCamera(.back)])
    }

    @Test("Media controls with only a route say the camera and adding people aren't allowed")
    func defaultControls() async throws {
        let clock = ManualClock()
        let center = CallCenter(
            system: InAppCallSystem(),
            media: SilentMediaEngine(),
            clock: clock,
            now: { clock.date }
        )
        let model = CallScreenModel(
            center: center,
            directory: TestDirectory(),
            service: RouteOnlyService(),
            controlPolicy: CallControlPolicy(allowsVideo: true, maximumOtherParticipants: 2),
            clock: clock,
            now: { clock.date }
        )
        await model.start()
        let call = try await center.startCall(to: sam)
        center.reportAnswered(call.id)
        center.reportConnected(call.id)
        #expect(await eventually { model.call?.state == .connected })
        await model.setCameraOn(true)
        #expect(model.failure?.error as? CallScreenError == .notAllowed(.camera))
        #expect(model.isCameraOn == false)
        await model.addParticipant(ana)
        #expect(model.failure?.error as? CallScreenError == .notAllowed(.addParticipant))
        #expect(model.participants.map(\.id) == [sam])
        await model.setSpeakerOn(true)
        #expect(model.audioRoute == .speaker)
    }
}

@MainActor
@Suite("The call screen: actions that wait on the app's media", .timeLimit(.minutes(1)))
struct CallScreenWaitingActionTests {
    @Test("A camera that finishes starting after its call ended stays off, on this call and the next")
    func cameraAfterEnd() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let starting = Task { await app.model.startCall(to: sam, hasVideo: true) }
        await service.waitForRequests(1)
        let call = try #require(app.center.calls.first)
        try app.center.end(call.id)
        #expect(await app.waitUntilEndShows())
        service.finishAll()
        await starting.value
        #expect(app.model.cameraCallID == nil)
        #expect(app.model.isCameraOn == false)

        let next = try await app.connectedCall(ana)
        #expect(await app.waitUntilShown(next.id, .connected))
        #expect(app.model.isCameraOn == false)
        #expect(app.model.controls.first { $0.control == .camera }?.isOn == false)
    }

    @Test("A video call answered and declined at once keeps the camera off")
    func answerThenEnd() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let call = try await app.ring(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        let answering = Task { await app.model.answer() }
        await service.waitForRequests(1)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        service.finishAll()
        await answering.value
        #expect(app.model.cameraCallID == nil)
        #expect(app.model.failure == nil)
    }

    @Test("Two quick flips switch cameras once")
    func doubleFlip() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportCameraOn(true, for: call.id)
        let first = Task { await app.model.flipCamera() }
        await service.waitForRequests(1)
        await app.model.flipCamera()
        service.finishAll()
        await first.value
        #expect(service.requests == [.selectCamera(.back)])
        #expect(app.model.cameraPosition == .back)
    }

    @Test("A second route chosen while the sound is still moving is ignored")
    func doubleRoute() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        let first = Task { await app.model.selectAudioRoute(.speaker) }
        await service.waitForRequests(1)
        await app.model.selectAudioRoute(.speaker)
        service.finishAll()
        await first.value
        #expect(service.requests == [.route(.speaker)])
        #expect(app.model.audioRoute == .speaker)
    }

    @Test("A route that finishes moving after its call ended is dropped")
    func routeAfterEnd() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        let moving = Task { await app.model.setSpeakerOn(true) }
        await service.waitForRequests(1)
        try app.center.end(call.id)
        service.finishAll()
        await moving.value
        #expect(app.model.audioRoute == .receiver)
    }

    @Test("Someone added to a call that ends meanwhile isn't a failure")
    func addAfterEnd() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(controlPolicy: CallControlPolicy(maximumOtherParticipants: 3), service: service)
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        let adding = Task { await app.model.addParticipant(ana) }
        await service.waitForRequests(1)
        try app.center.end(call.id)
        service.finishAll()
        await adding.value
        #expect(app.model.failure == nil)
        #expect(app.model.addedParticipants[call.id] == nil)
    }
}
