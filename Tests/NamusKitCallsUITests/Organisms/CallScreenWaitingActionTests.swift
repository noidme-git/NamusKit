import Foundation
import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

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
