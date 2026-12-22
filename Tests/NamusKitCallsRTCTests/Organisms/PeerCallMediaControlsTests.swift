import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsRTC
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct PeerCallMediaControlsTests {
    let engine = InMemoryPeerConnectionEngine()

    @Test("Where the sound plays is reported as a call screen offers it: now, then after each move")
    func reportsOutputs() async throws {
        let session = InMemoryCallAudioSession(inputs: [.builtInMicrophone, .bluetoothHandsFree, .usb])
        let media = makeMedia(engine, audio: CallAudio(session: session, activation: .byApp))
        var outputs = await media.audioOutputs().makeAsyncIterator()
        let available: [AudioOutput] = [.receiver, .speaker, .bluetooth, .headphones]
        #expect(await outputs.next() == AudioOutputs(current: .receiver, available: available))

        try await media.selectAudioOutput(.bluetooth)
        #expect(session.preferredInputs == [.bluetoothHandsFree])
        #expect(await outputs.next() == AudioOutputs(current: .bluetooth, available: available))
        try await media.selectAudioOutput(.speaker)
        #expect(await outputs.next() == AudioOutputs(current: .speaker, available: available))
    }

    @Test("A move the system makes is reported; a route on a device a call screen doesn't offer isn't")
    func followsTheSystem() async throws {
        let session = InMemoryCallAudioSession(route: AudioRoute(outputs: [.airPlay], inputs: [.builtInMicrophone]))
        let audio = CallAudio(session: session, activation: .byApp)
        let media = makeMedia(engine, audio: audio)
        var outputs = await media.audioOutputs().makeAsyncIterator()
        session.setInputs([.builtInMicrophone, .car])
        let car = AudioRoute(outputs: [.car], inputs: [.car])
        session.setRoute(car)
        await audio.handle(.routeChanged(.newDeviceAvailable, car))
        #expect(await outputs.next() == AudioOutputs(current: .car, available: [.receiver, .speaker, .car]))
    }

    @Test("A device that isn't there is refused, and the sound stays where it was")
    func refusesAMissingDevice() async {
        let session = InMemoryCallAudioSession()
        let media = makeMedia(engine, audio: CallAudio(session: session, activation: .byApp))
        await #expect(throws: RTCError.audioPortUnavailable) { try await media.selectAudioOutput(.car) }
        #expect(session.preferredInputs.isEmpty)
        #expect(session.speakerChanges.isEmpty)
    }

    @Test("Media with no call audio reports nothing, and moves no sound")
    func noCallAudio() async {
        let media = makeMedia(engine)
        var outputs = await media.audioOutputs().makeAsyncIterator()
        #expect(await outputs.next() == nil)
        await #expect(throws: RTCError.audioPortUnavailable) { try await media.selectAudioOutput(.speaker) }
    }

    @Test("The camera turns on and off as the call's video track; choosing a camera is the app's")
    func camera() async throws {
        let outgoing = call(UUID(), .outgoing)
        let media = makeMedia(engine)
        try await media.start(outgoing)
        let connection = try #require(engine.connections.first)
        try await media.setCameraOn(true, for: outgoing)
        #expect(connection.tracks == [.audio, .video])
        try await media.setCameraOn(false, for: outgoing)
        #expect(connection.tracks == [.audio])
        await #expect(throws: CallError.unsupported) { try await media.selectCamera(.back) }
        let unknown = call(UUID(), .outgoing)
        await #expect(throws: RTCError.sessionNotFound) { try await media.setCameraOn(true, for: unknown) }
    }
}
