import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

@MainActor
@Suite("The call screen: what the app hears", .timeLimit(.minutes(1)))
struct CallScreenReportTests {
    @Test("Where the media service says the sound plays shows, from the model's start until it stops")
    func audioOutput() async {
        let app = await Harness()
        #expect(app.model.audioOutput == .receiver)
        #expect(app.model.availableAudioOutputs == [.receiver, .speaker])
        #expect(await app.report(.bluetooth, available: [.receiver, .speaker]))
        #expect(app.model.availableAudioOutputs == [.receiver, .speaker, .bluetooth])
        #expect(await app.report(.headphones, available: [.headphones, .speaker]))

        app.model.stop()
        app.media.report(.car, available: [.car, .speaker])
        await settle()
        #expect(app.model.audioOutput == .headphones)
        await app.model.start()
        #expect(await app.report(.speaker, available: [.receiver, .speaker]))
    }

    @Test("A media service that says where the sound plays as the model starts is heard at once")
    func audioOutputAtStart() async {
        let app = await Harness(service: OutputOnlyService(), startsModel: false)
        await app.model.start()
        #expect(await eventually { app.model.availableAudioOutputs == [.receiver, .speaker] })
        #expect(app.model.audioOutput == .receiver)
    }

    @Test("The camera the app turns on or off shows, and flipping follows it")
    func camera() async throws {
        let app = await Harness()
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportCameraOn(true, for: call.id)
        #expect(app.model.isCameraOn)
        #expect(app.model.controls.first { $0.control == .flipCamera }?.isEnabled == true)
        app.model.reportCameraOn(false, for: call.id)
        #expect(app.model.isCameraOn == false)
        #expect(app.model.controls.first { $0.control == .flipCamera }?.isEnabled == false)
        app.model.reportCameraOn(true, for: UUID())
        #expect(app.model.cameraCallID == nil)
    }

    @Test("The connection's quality shows at once, then changes only once a change lasts")
    func quality() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        #expect(app.model.connectionQuality == nil)
        app.model.reportConnectionQuality(.good, for: call.id)
        #expect(app.model.connectionQuality == .good)
        app.model.reportConnection(roundTrip: .milliseconds(900), packetLoss: 0, for: call.id)
        app.model.reportConnection(roundTrip: .milliseconds(900), packetLoss: 0, for: call.id)
        #expect(app.model.connectionQuality == .good)
        app.model.reportConnection(roundTrip: .milliseconds(900), packetLoss: 0, for: call.id)
        #expect(app.model.connectionQuality == .poor)
        #expect(app.model.connectionQuality?.isWeak == true)
        app.model.reportConnection(roundTrip: nil, packetLoss: nil, for: call.id)
        #expect(app.model.connectionQuality == .poor)
    }

    @Test("With one reading to settle, the quality follows every reading")
    func qualityWithoutSettling() async throws {
        let app = await Harness(qualityPolicy: ConnectionQualityPolicy(readingsToSettle: 1))
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportConnectionQuality(.good, for: call.id)
        app.model.reportConnectionQuality(.fair, for: call.id)
        #expect(app.model.connectionQuality == .fair)
    }

    @Test("A reading about a call that isn't live changes nothing, and each call keeps its own quality")
    func qualityPerCall() async throws {
        let app = await Harness(callWaiting: .holdActiveCall)
        let first = try await app.connectedCall()
        #expect(await app.waitUntilShown(first.id, .connected))
        app.model.reportConnectionQuality(.poor, for: UUID())
        #expect(app.model.connectionQuality == nil)
        app.model.reportConnectionQuality(.poor, for: first.id)
        #expect(app.model.connectionQuality == .poor)
        let second = try await app.ring()
        #expect(await eventually { app.model.waitingCall?.id == second.id })
        await app.model.answer()
        #expect(await eventually { app.model.call?.id == second.id })
        #expect(app.model.connectionQuality == nil)
        // The first call's hold comes after the second's answer, in a later update.
        #expect(await eventually { app.model.waitingCall?.id == first.id && app.model.waitingCall?.status == .onHold })
        app.model.swapCalls()
        #expect(await eventually { app.model.call?.id == first.id })
        #expect(app.model.connectionQuality == .poor)
    }

    @Test("What the person a call is with does with their media shows on them")
    func participantMedia() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportParticipant(.muted(true), for: sam, in: call.id)
        app.model.reportParticipant(.video(.paused), for: sam, in: call.id)
        app.model.reportParticipant(.speaking(true), for: sam, in: call.id)
        let person = try #require(app.model.participants.first)
        #expect(person.isMuted)
        #expect(person.video == .paused)
        #expect(person.isSpeaking)
        #expect(person.isJoined)
    }

    @Test("Reports about someone not on the call, about a call that isn't live, or of the person leaving do nothing")
    func ignoredParticipantReports() async throws {
        let app = await Harness()
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        let before = app.model.participants
        app.model.reportParticipant(.muted(true), for: ana, in: call.id)
        app.model.reportParticipant(.left, for: ana, in: call.id)
        app.model.reportParticipant(.left, for: sam, in: call.id)
        app.model.reportParticipant(.muted(true), for: sam, in: UUID())
        #expect(app.model.participants == before)
    }

    @Test("Someone joining without being added here joins the list, and leaves it again")
    func joinAndLeave() async throws {
        let app = await Harness(controlPolicy: CallControlPolicy(maximumOtherParticipants: 4))
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportParticipant(.joined, for: lee, in: call.id)
        #expect(app.model.participants.map(\.id) == [sam, lee])
        #expect(app.model.participants.last?.isJoined == true)
        #expect(app.model.participants.last?.name == "Zebra Lee")
        app.model.reportParticipant(.video(.live), for: lee, in: call.id)
        #expect(app.model.participants.last?.video == .live)
        app.model.reportParticipant(.left, for: lee, in: call.id)
        #expect(app.model.participants.map(\.id) == [sam])
        app.model.reportParticipant(.joined, for: lee, in: call.id)
        #expect(app.model.participants.last?.video == .off)
    }
}
