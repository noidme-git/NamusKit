import Testing
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct CallAudioTests {
    let session = InMemoryCallAudioSession()

    @Test("Started by the app, the session is set up and turned on; stopped, turned off")
    func appActivates() async {
        let audio = CallAudio(session: session, activation: .byApp)
        await audio.start(isVideo: false)
        #expect(session.configurations == [AudioSessionConfiguration()])
        #expect(session.activations == [true])
        #expect(await audio.isActive)
        await audio.stop()
        #expect(session.activations == [true, false])
        #expect(await !audio.isActive)
        await audio.stop()
        #expect(session.activations == [true, false])
    }

    @Test("With the system activating, the session is set up but never turned on or off here")
    func systemActivates() async {
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.start(isVideo: false)
        await audio.stop()
        #expect(session.configurations.count == 1)
        #expect(session.activations.isEmpty)
    }

    @Test("A video call at the receiver goes to the speaker; a voice call stays")
    func videoUsesTheSpeaker() async {
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.start(isVideo: false)
        #expect(session.speakerChanges.isEmpty)
        await audio.setVideo(true)
        #expect(session.speakerChanges == [true])
        #expect(await audio.isSpeakerOn)
    }

    @Test("A video call on a headset stays on it")
    func headsetKeepsVideo() async {
        session.setRoute(AudioRoute(outputs: [.bluetoothHandsFree]))
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.start(isVideo: true)
        #expect(session.speakerChanges.isEmpty)
    }

    @Test("The speaker turns on and off, once each")
    func speaker() async {
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.setSpeaker(true)
        await audio.setSpeaker(true)
        await audio.setSpeaker(false)
        #expect(session.speakerChanges == [true, false])
    }

    @Test("A speaker the session refuses stays off")
    func refusedSpeaker() async {
        session.failNext(.setSpeaker, with: .audioSessionFailed(code: 561_017_449))
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.setSpeaker(true)
        #expect(await !audio.isSpeakerOn)
    }

    @Test("After an interruption, the app's session comes back only when the system says to resume")
    func interruptions() async {
        let audio = CallAudio(session: session, activation: .byApp)
        await audio.start(isVideo: false)
        await audio.handle(.interruptionBegan)
        #expect(await !audio.isActive)
        await audio.handle(.interruptionEnded(shouldResume: false))
        #expect(session.activations == [true])
        await audio.handle(.interruptionEnded(shouldResume: true))
        #expect(session.activations == [true, true])
        #expect(await audio.isActive)
    }

    @Test("The system's session isn't turned back on here after an interruption")
    func systemInterruptions() async {
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.start(isVideo: false)
        await audio.handle(.interruptionEnded(shouldResume: true))
        #expect(session.activations.isEmpty)
    }

    @Test("A video call whose headset goes away moves to the speaker")
    func lostHeadset() async {
        let audio = CallAudio(session: session, activation: .bySystem)
        await audio.start(isVideo: true)
        await audio.handle(.routeChanged(.oldDeviceUnavailable, AudioRoute(outputs: [.receiver])))
        #expect(session.speakerChanges.last == true)
        await audio.handle(.routeChanged(.newDeviceAvailable, AudioRoute(outputs: [.wiredHeadset])))
        #expect(await !audio.isSpeakerOn)
    }

    @Test("After a media services reset, the session is set up and turned on again, the speaker kept")
    func mediaServicesReset() async {
        let audio = CallAudio(session: session, activation: .byApp)
        await audio.start(isVideo: false)
        await audio.setSpeaker(true)
        await audio.handle(.mediaServicesReset)
        #expect(session.configurations.count == 2)
        #expect(session.activations == [true, true])
        #expect(session.speakerChanges == [true, true])
        #expect(await audio.isSpeakerOn)
    }

    @Test("Events with no call audio on change nothing")
    func eventsWhileIdle() async {
        let audio = CallAudio(session: session, activation: .byApp)
        await audio.handle(.interruptionEnded(shouldResume: true))
        await audio.handle(.mediaServicesReset)
        #expect(session.activations.isEmpty)
        #expect(session.configurations.isEmpty)
    }

    @Test("It follows the session's events until they stop")
    func runs() async {
        let audio = CallAudio(session: session, activation: .byApp)
        await audio.start(isVideo: false)
        session.emit(.interruptionBegan)
        session.emit(.interruptionEnded(shouldResume: true))
        session.finish()
        await audio.run()
        #expect(session.activations == [true, true])
    }

    @Test("A session that can't be set up or turned on leaves the call's audio off")
    func failures() async {
        session.failNext(.configure, with: .audioSessionFailed(code: 1))
        session.failNext(.setActive, with: .audioSessionFailed(code: 2))
        let audio = CallAudio(session: session, activation: .byApp)
        await audio.start(isVideo: false)
        #expect(await !audio.isActive)
        #expect(await audio.isStarted)
    }
}
