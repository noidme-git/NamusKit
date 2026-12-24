import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The call screen: people and minimizing", .timeLimit(.minutes(1)))
struct CallScreenPeopleActionTests {
    @Test("Adding someone shows them asked at once, joined once the app says so, up to the policy's limit")
    func addParticipant() async throws {
        let app = await Harness(controlPolicy: CallControlPolicy(maximumOtherParticipants: 2))
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        #expect(app.model.controls.first { $0.control == .addParticipant }?.isEnabled == true)
        await app.model.addParticipant(ana)
        #expect(app.media.requests == [.addParticipant(ana, call.id)])
        #expect(app.model.participants.map(\.name) == ["Zebra Sam", "Zebra Ana"])
        #expect(app.model.participants.last?.isJoined == false)
        #expect(app.model.controls.first { $0.control == .addParticipant }?.isEnabled == false)
        app.model.reportParticipant(.joined, for: ana, in: call.id)
        #expect(app.model.participants.last?.isJoined == true)
        await app.model.addParticipant(lee)
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.addParticipant))
        #expect(app.model.participants.count == 2)
    }

    @Test("Someone on the call already isn't added again; someone the app couldn't ask goes again")
    func addParticipantEdges() async throws {
        let app = await Harness(controlPolicy: CallControlPolicy(maximumOtherParticipants: 3))
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        await app.model.addParticipant(sam)
        #expect(app.media.requests.isEmpty)
        #expect(app.model.failure == nil)
        app.media.fail(adding: true)
        await app.model.addParticipant(ana)
        #expect(app.model.participants.map(\.id) == [sam])
        #expect(app.model.failure?.operation == .addParticipant)
    }

    @Test("Adding someone before the call is through is refused")
    func addBeforeConnected() async throws {
        let app = await Harness(controlPolicy: CallControlPolicy(maximumOtherParticipants: 3))
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        await app.model.addParticipant(ana)
        #expect(app.media.requests.isEmpty)
        #expect(app.model.failure?.error as? CallScreenError == .notAllowed(.addParticipant))
    }

    @Test("People added to a call go with it: the next call has only its own person")
    func forgottenWithCall() async throws {
        let app = await Harness(controlPolicy: CallControlPolicy(maximumOtherParticipants: 3))
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        await app.model.addParticipant(ana)
        app.model.end()
        #expect(await app.waitUntilEndShows())
        app.clock.advance(by: .seconds(1))
        #expect(await eventually { app.model.presentation == .hidden })
        let second = try await app.connectedCall()
        #expect(await app.waitUntilShown(second.id, .connected))
        #expect(app.model.participants.map(\.id) == [sam])
    }

    @Test("Minimizing shows a bar, or a tile for a video call that's through; restoring brings the screen back")
    func minimize() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.minimize()
        #expect(app.model.presentation == .bar)
        #expect(app.model.isMinimized)
        app.model.restore()
        #expect(app.model.presentation == .fullScreen)
        #expect(app.model.isMinimized == false)
        try app.center.setVideo(true, for: call.id)
        #expect(await eventually { app.model.call?.hasVideo == true })
        app.model.minimize()
        #expect(app.model.presentation == .tile)
    }

    @Test("A call ringing here, or no call, can't be minimized")
    func cantMinimize() async throws {
        let app = await Harness()
        app.model.minimize()
        #expect(app.model.isMinimized == false)
        let call = try await app.ring()
        #expect(await app.waitUntilShown(call.id, .incomingRinging))
        app.model.minimize()
        #expect(app.model.presentation == .fullScreen)
        #expect(app.model.isMinimized == false)
        app.model.restore()
        #expect(app.model.presentation == .fullScreen)
    }
}
