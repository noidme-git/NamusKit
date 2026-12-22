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
        let first = Task { await app.model.selectAudioOutput(.speaker) }
        await service.waitForRequests(1)
        await app.model.selectAudioOutput(.speaker)
        service.finishAll()
        await first.value
        #expect(service.requests == [.output(.speaker)])
        #expect(app.model.audioOutput == .speaker)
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
        #expect(app.model.audioOutput == .receiver)
    }

    @Test("A route and a flip that fail as their call ends aren't failures")
    func mediaFailsAfterEnd() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportCameraOn(true, for: call.id)
        let moving = Task { await app.model.setSpeakerOn(true) }
        await service.waitForRequests(1)
        let flipping = Task { await app.model.flipCamera() }
        await service.waitForRequests(2)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        service.failAll()
        await moving.value
        await flipping.value
        #expect(app.model.failure == nil)
        #expect(app.model.audioOutput == .receiver)
        #expect(app.model.cameraPosition == .front)
    }

    @Test("A camera still starting in a call that ended doesn't hold back the next call's camera")
    func cameraAcrossCalls() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(service: service)
        let starting = Task { await app.model.startCall(to: sam, hasVideo: true) }
        await service.waitForRequests(1)
        let first = try #require(app.center.calls.first)
        try app.center.end(first.id)
        #expect(await app.waitUntilEndShows())
        let next = try await app.ring(hasVideo: true)
        #expect(await app.waitUntilShown(next.id, .incomingRinging))
        let answering = Task { await app.model.answer() }
        await service.waitForRequests(2)
        #expect(service.requests == [.camera(true, first.id), .camera(true, next.id)])
        service.finishAll()
        await starting.value
        await answering.value
        #expect(app.model.cameraCallID == next.id)
        #expect(app.model.isCameraOn)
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
